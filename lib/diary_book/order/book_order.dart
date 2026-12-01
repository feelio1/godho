import 'package:cloud_firestore/cloud_firestore.dart';

import '../../shop/models/shop_order.dart' show ShippingAddress;
import '../book_spec.dart';
import 'book_pricing.dart';

/// 책 주문 상태(9차) — awaitingFile → pendingPayment → paid → printing → shipped → delivered, 그 밖
/// cancelled · refunded · expired · reprint. 알 수 없는 값은 pendingPayment(목록에서 빠지는 안전한 기본값).
enum BookOrderStatus {
  awaitingFile,
  pendingPayment,
  paid,
  printing,
  shipped,
  delivered,
  reprint,
  cancelled,
  refunded,
  expired;

  static BookOrderStatus fromFirestore(String? value) =>
      BookOrderStatus.values.firstWhere((e) => e.name == value, orElse: () => BookOrderStatus.pendingPayment);

  /// 주문 내역에 보이는지 — 파일 기다림·결제 대기·만료는 숨긴다.
  bool get isVisibleInHistory =>
      this != BookOrderStatus.awaitingFile && this != BookOrderStatus.pendingPayment && this != BookOrderStatus.expired;

  /// 제작·배송이 아직 진행 중 — 있으면 회원 탈퇴를 막는다.
  bool get isInProgress => const {
        BookOrderStatus.paid,
        BookOrderStatus.printing,
        BookOrderStatus.shipped,
        BookOrderStatus.reprint,
      }.contains(this);
}

/// `book_orders/{orderId}` — 서버만 만들고 바꾼다(앱은 읽기만).
class BookOrder {
  final String id;
  final String uid;
  final String petName;
  final BookBinding binding;
  final int pageCount;
  final int copies;
  final String diaryFrom;
  final String diaryTo;
  final String contentHash;
  final BookAmounts amounts;
  final String paidBy;
  final String? paymentMethod;
  final String? receiptUrl;
  final ShippingAddress shipping;
  final BookOrderStatus status;
  final String? carrier;
  final String? trackingNo;
  final DateTime createdAt;

  const BookOrder({
    required this.id,
    required this.uid,
    required this.petName,
    required this.binding,
    required this.pageCount,
    required this.copies,
    required this.diaryFrom,
    required this.diaryTo,
    required this.contentHash,
    required this.amounts,
    required this.paidBy,
    required this.paymentMethod,
    required this.receiptUrl,
    required this.shipping,
    required this.status,
    required this.carrier,
    required this.trackingNo,
    required this.createdAt,
  });

  factory BookOrder.fromFirestore(String id, Map<String, dynamic> d) {
    final payment = d['payment'] as Map<String, dynamic>? ?? const {};
    final range = d['diaryRange'] as Map<String, dynamic>? ?? const {};
    final amounts = d['amounts'] as Map<String, dynamic>?;
    return BookOrder(
      id: id,
      uid: d['uid'] as String? ?? '',
      petName: d['petName'] as String? ?? '',
      binding: BookBinding.fromName(d['binding'] as String?) ?? BookBinding.perfect,
      pageCount: (d['pageCount'] as num?)?.toInt() ?? 0,
      copies: (d['copies'] as num?)?.toInt() ?? 1,
      diaryFrom: range['from'] as String? ?? '',
      diaryTo: range['to'] as String? ?? '',
      contentHash: d['contentHash'] as String? ?? '',
      amounts: amounts == null
          ? const BookAmounts(book: 0, extraCopies: 0, shipping: 0, remote: 0, coupon: 0, total: 0)
          : BookAmounts.fromMap(amounts),
      paidBy: d['paidBy'] as String? ?? '',
      paymentMethod: payment['method'] as String?,
      receiptUrl: payment['receiptUrl'] as String?,
      shipping: ShippingAddress.fromFirestore(d['shipping'] as Map<String, dynamic>? ?? const {}),
      status: BookOrderStatus.fromFirestore(d['status'] as String?),
      carrier: d['carrier'] as String?,
      trackingNo: d['trackingNo'] as String?,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
    );
  }
}
