import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/auth_provider.dart';
import '../../shop/data/shop_functions.dart';
import '../../shop/models/shop_order.dart' show ShippingAddress;
import '../book_spec.dart';
import '../providers/diary_book_switch.dart';
import 'book_order.dart';
import 'book_pricing.dart';

/// 서버 금액 미리 계산 결과(quoteBookOrder).
class BookQuote {
  final BookAmounts amounts;
  final bool couponApplied;

  /// 쿠폰을 쓸 수 없는 이유(coupon-used 등) — 적용 안 됐으면.
  final String? couponReason;
  final BookCouponTerms? coupon;

  const BookQuote({required this.amounts, this.couponApplied = false, this.couponReason, this.coupon});

  factory BookQuote.fromMap(Map<String, dynamic> m) {
    final c = m['coupon'] as Map<String, dynamic>?;
    return BookQuote(
      amounts: BookAmounts.fromMap((m['amounts'] as Map).cast<String, dynamic>()),
      couponApplied: m['couponApplied'] == true,
      couponReason: m['couponReason'] as String?,
      coupon: c == null
          ? null
          : BookCouponTerms(
              binding: c['binding'] as String? ?? 'any',
              maxPages: (c['maxPages'] as num?)?.toInt(),
              includesShipping: c['includesShipping'] == true,
            ),
    );
  }
}

/// 서버가 만든 책 주문(createBookOrder).
class CreatedBookOrder {
  final String orderId;
  final BookAmounts amounts;
  final String orderName;
  final String uploadPath;
  final bool needsCover;

  const CreatedBookOrder({
    required this.orderId,
    required this.amounts,
    required this.orderName,
    required this.uploadPath,
    required this.needsCover,
  });

  int get total => amounts.total;
}

/// 업로드 확인 결과 — `pendingPayment`(결제로) 또는 `paid`(0원 쿠폰 주문).
class BookUploadResult {
  final String status;
  final int amount;

  const BookUploadResult({required this.status, required this.amount});

  bool get isPaid => status == 'paid';
}

/// 그림일기 책 서버 함수(9차, asia-northeast3).
abstract class BookOrderFunctions {
  Future<BookQuote> quote({
    required BookBinding binding,
    required int pageCount,
    int copies = 1,
    String? zip,
    String? address1,
    String? couponCode,
  });

  Future<CreatedBookOrder> create({
    required String petId,
    required String petName,
    required BookBinding binding,
    required int pageCount,
    required int copies,
    required ShippingAddress shipping,
    String? couponCode,
    required DateTime from,
    required DateTime to,
    required String contentHash,
    required int rendererVersion,
  });

  Future<BookUploadResult> markUploaded(String orderId);

  Future<PaymentConfirmation> confirmPayment({required String paymentKey, required String orderId, required int amount});

  Future<void> cancel({required String orderId, required String reason});
}

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class HttpBookOrderFunctions implements BookOrderFunctions {
  const HttpBookOrderFunctions();

  @override
  Future<BookQuote> quote({
    required BookBinding binding,
    required int pageCount,
    int copies = 1,
    String? zip,
    String? address1,
    String? couponCode,
  }) async =>
      BookQuote.fromMap(await callPetcliFunction('quoteBookOrder', {
        'binding': binding.name,
        'pageCount': pageCount,
        'copies': copies,
        'zip': ?zip,
        'address1': ?address1,
        'couponCode': ?couponCode,
      }));

  @override
  Future<CreatedBookOrder> create({
    required String petId,
    required String petName,
    required BookBinding binding,
    required int pageCount,
    required int copies,
    required ShippingAddress shipping,
    String? couponCode,
    required DateTime from,
    required DateTime to,
    required String contentHash,
    required int rendererVersion,
  }) async {
    final r = await callPetcliFunction('createBookOrder', {
      'petId': petId,
      'petName': petName,
      'binding': binding.name,
      'pageCount': pageCount,
      'copies': copies,
      'shipping': shipping.toFirestore(),
      'couponCode': ?couponCode,
      'diaryRange': {'from': _day(from), 'to': _day(to)},
      'contentHash': contentHash,
      'rendererVersion': rendererVersion,
    });
    return CreatedBookOrder(
      orderId: r['orderId'] as String,
      amounts: BookAmounts.fromMap((r['amounts'] as Map).cast<String, dynamic>()),
      orderName: r['orderName'] as String? ?? '',
      uploadPath: r['uploadPath'] as String,
      needsCover: r['needsCover'] == true,
    );
  }

  @override
  Future<BookUploadResult> markUploaded(String orderId) async {
    // 서버가 PDF를 내려받아 쪽수를 센다 — 오래 걸릴 수 있어 넉넉히 기다린다.
    final r = await callPetcliFunction('markBookFileUploaded', {'orderId': orderId}, timeout: const Duration(minutes: 5));
    return BookUploadResult(status: r['status'] as String? ?? '', amount: (r['amount'] as num?)?.toInt() ?? 0);
  }

  @override
  Future<PaymentConfirmation> confirmPayment({required String paymentKey, required String orderId, required int amount}) async =>
      PaymentConfirmation.fromMap(
        await callPetcliFunction('confirmBookPayment', {'paymentKey': paymentKey, 'orderId': orderId, 'amount': amount}),
      );

  @override
  Future<void> cancel({required String orderId, required String reason}) =>
      callPetcliFunction('cancelBookOrder', {'orderId': orderId, 'reason': reason});
}

final bookOrderFunctionsProvider = Provider<BookOrderFunctions>((ref) => const HttpBookOrderFunctions());

/// 인쇄 파일 업로드 — 일기 사진처럼 지수 백오프로 최대 6번 시도한다(9차). 실패하면 예외 → 화면이
/// "다시 시도".
abstract class BookPrintUploader {
  Future<void> upload(String storagePath, File file, {void Function(double fraction)? onProgress});
}

class FirebaseBookPrintUploader implements BookPrintUploader {
  final FirebaseStorage? storage;
  final Duration baseDelay;

  const FirebaseBookPrintUploader({this.storage, this.baseDelay = const Duration(seconds: 2)});

  static const maxAttempts = 6;

  @override
  Future<void> upload(String storagePath, File file, {void Function(double fraction)? onProgress}) async {
    final ref = (storage ?? FirebaseStorage.instance).ref(storagePath);
    Object? lastError;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final task = ref.putFile(file, SettableMetadata(contentType: 'application/pdf'));
        final sub = task.snapshotEvents.listen((s) {
          if (s.totalBytes > 0) onProgress?.call(s.bytesTransferred / s.totalBytes);
        });
        try {
          await task;
        } finally {
          await sub.cancel();
        }
        return;
      } catch (e) {
        lastError = e;
        debugPrint('[BookPrintUploader] ${attempt + 1}번째 실패: $e');
        if (attempt < maxAttempts - 1) {
          await Future<void>.delayed(baseDelay * math.pow(2, attempt).toInt());
        }
      }
    }
    throw StateError('upload failed: $lastError');
  }
}

final bookPrintUploaderProvider = Provider<BookPrintUploader>((ref) => const FirebaseBookPrintUploader());

/// 내 책 주문(읽기만) — 탈퇴 전 진행 중 주문 확인·주문 내역.
abstract class BookOrderRepository {
  Stream<List<BookOrder>> streamMyBookOrders(String uid);
  Future<BookOrder?> fetch(String orderId);
}

class FirestoreBookOrderRepository implements BookOrderRepository {
  final FirebaseFirestore? firestore;

  const FirestoreBookOrderRepository({this.firestore});

  CollectionReference<Map<String, dynamic>> get _orders => (firestore ?? FirebaseFirestore.instance).collection('book_orders');

  @override
  Stream<List<BookOrder>> streamMyBookOrders(String uid) => _orders
      .where('uid', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => [for (final d in s.docs) BookOrder.fromFirestore(d.id, d.data())]);

  @override
  Future<BookOrder?> fetch(String orderId) async {
    final d = await _orders.doc(orderId).get();
    final data = d.data();
    return data == null ? null : BookOrder.fromFirestore(d.id, data);
  }
}

final bookOrderRepositoryProvider = Provider<BookOrderRepository>((ref) => const FirestoreBookOrderRepository());

final myBookOrdersProvider = StreamProvider.autoDispose<List<BookOrder>>((ref) {
  final uid = ref.watch(authStateProvider).value?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(bookOrderRepositoryProvider).streamMyBookOrders(uid);
});

final bookOrderProvider = FutureProvider.autoDispose.family<BookOrder?, String>(
  (ref, orderId) => ref.watch(bookOrderRepositoryProvider).fetch(orderId),
);

// ── 스위치(fail-closed) ────────────────────────────────────────────────

/// `config/book.orderEnabled`가 정확히 true인지 — 문서·필드 없음·오류·로딩은 닫힘.
final bookOrderEnabledProvider = StreamProvider<bool>((ref) {
  try {
    return ref
        .watch(diaryBookFirestoreProvider)
        .collection('config')
        .doc('book')
        .snapshots()
        .map((d) => d.data()?['orderEnabled'] == true)
        .transform(StreamTransformer<bool, bool>.fromHandlers(handleError: (e, s, sink) => sink.add(false)));
  } catch (_) {
    return Stream.value(false);
  }
});

/// `config/book_pricing` — 형식이 틀리거나 없거나 오류면 null(주문 닫힘).
final bookPricingProvider = StreamProvider<BookPricing?>((ref) {
  try {
    return ref
        .watch(diaryBookFirestoreProvider)
        .collection('config')
        .doc('book_pricing')
        .snapshots()
        .map((d) => BookPricing.parse(d.data()))
        .transform(
          StreamTransformer<BookPricing?, BookPricing?>.fromHandlers(handleError: (e, s, sink) => sink.add(null)),
        );
  } catch (_) {
    return Stream.value(null);
  }
});

/// [책으로 주문하기]를 열지 — config/book.enabled·orderEnabled가 true이고 가격표를 읽었을 때만.
final bookOrderOpenProvider = Provider<bool>(
  (ref) =>
      ref.watch(diaryBookVisibleProvider) &&
      ref.watch(bookOrderEnabledProvider).value == true &&
      ref.watch(bookPricingProvider).value != null,
);
