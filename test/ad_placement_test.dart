// 광고 자리 추가 지시서(1.0.0+11) — A-1 새 자리 5곳은 "목록이 있을 때 맨 끝에
// 하나", A-2 금지 자리에는 하나도 없음을 지킨다.
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:petcliniccheck/ads/app_open_ad_suppression.dart';
import 'package:petcliniccheck/ads/global_banner_ad.dart';
import 'package:petcliniccheck/data/user_repository.dart';
import 'package:petcliniccheck/diary/data/diary_repository.dart';
import 'package:petcliniccheck/diary/models/diary.dart';
import 'package:petcliniccheck/diary/providers/diary_providers.dart';
import 'package:petcliniccheck/diary/screens/diary_detail_screen.dart';
import 'package:petcliniccheck/diary/screens/diary_list_body.dart';
import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/diary_page_image_service.dart';
import 'package:petcliniccheck/diary_book/order/book_order.dart';
import 'package:petcliniccheck/diary_book/order/book_order_service.dart';
import 'package:petcliniccheck/diary_book/order/book_pricing.dart' as bp;
import 'package:petcliniccheck/diary_book/page_templates.dart';
import 'package:petcliniccheck/diary_book/providers/diary_book_switch.dart';
import 'package:petcliniccheck/diary_book/screens/book_order_history_screen.dart';
import 'package:petcliniccheck/diary_book/screens/diary_page_screen.dart';
import 'package:petcliniccheck/models/appointment.dart';
import 'package:petcliniccheck/models/medical_record.dart';
import 'package:petcliniccheck/models/pet.dart';
import 'package:petcliniccheck/providers/auth_provider.dart';
import 'package:petcliniccheck/providers/effective_appointments_provider.dart';
import 'package:petcliniccheck/providers/effective_medical_records_provider.dart';
import 'package:petcliniccheck/providers/effective_pets_provider.dart';
import 'package:petcliniccheck/screens/calendar_screen.dart';
import 'package:petcliniccheck/screens/health_record_screen.dart';
import 'package:petcliniccheck/shop/data/shop_repository.dart';
import 'package:petcliniccheck/shop/models/cart_item.dart';
import 'package:petcliniccheck/shop/models/product.dart';
import 'package:petcliniccheck/shop/models/seller.dart';
import 'package:petcliniccheck/shop/models/shop_order.dart';
import 'package:petcliniccheck/shop/pricing.dart';
import 'package:petcliniccheck/shop/providers/shop_providers.dart';
import 'package:petcliniccheck/shop/screens/checkout_screen.dart';
import 'package:petcliniccheck/shop/screens/order_history_screen.dart';
import 'package:petcliniccheck/shop/screens/product_detail_screen.dart';

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDiaryRepository implements DiaryRepository {
  final List<Diary> diaries;

  _FakeDiaryRepository(this.diaries);

  @override
  Future<int> countDiariesForPet(String uid, String petId) async => diaries.length;

  @override
  Future<Diary?> fetchDiary(String uid, String diaryId) async => diaries.where((d) => d.id == diaryId).firstOrNull;

  @override
  Future<DiaryPage> fetchDiaries(String uid, {int limit = 20, Object? cursor}) async =>
      DiaryPage(diaries: diaries.take(limit).toList());

  @override
  Future<List<Diary>> fetchDiariesForMonth(String uid, DateTime month) async =>
      diaries.where((d) => d.date.year == month.year && d.date.month == month.month).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('${invocation.memberName}');
}

class _FakePageService extends DiaryPageImageService {
  final Directory dir;

  _FakePageService(this.dir);

  @override
  Future<List<File>> generate(
    BookDiaryEntry entry, {
    required bool share,
    BookSpec spec = BookSpec.a5,
    DiaryPageTemplate template = DiaryPageTemplate.notebook,
    String petName = '',
  }) async {
    final f = File('${dir.path}/${entry.id}_${share ? 'share' : 'view'}.png');
    f.writeAsBytesSync(img.encodePng(img.Image(width: 4, height: 6)));
    return [f];
  }
}

class _FakeShopRepository implements ShopRepository {
  final List<Product> products;

  _FakeShopRepository(this.products);

  @override
  Future<Product?> fetchProduct(String productId) async => products.where((p) => p.id == productId).firstOrNull;

  @override
  Future<Seller?> fetchSeller(String sellerId) async => const Seller(
        id: 'aggaeng',
        name: '아깽이상점',
        status: SellerStatus.active,
        shipping: ShippingPolicy(baseFee: 3000, freeOver: 30000),
      );

  @override
  Stream<List<CartItem>> streamCart(String uid) => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('${invocation.memberName}');
}

const _pet = Pet(id: 'account:p1', name: '구름이', species: PetSpecies.dog);

Diary _diary(String id, DateTime date, String text) => Diary(
      id: id,
      date: date,
      petIds: const ['account:p1'],
      weather: DiaryWeather.sunny,
      activities: const [DiaryActivity.walk],
      text: text,
      createdAt: date,
      updatedAt: date,
    );

final _diaries = [
  _diary('d2', DateTime(2026, 11, 20), '두 번째 일기 글'),
  _diary('d1', DateTime(2026, 10, 3), '첫 번째 일기 글'),
];

Product _product(String id) => Product(
      id: id,
      sellerId: 'aggaeng',
      name: '배변봉투',
      category: ProductCategory.living,
      price: 10000,
      status: ProductStatus.active,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

ShopOrder _shopOrder(String id) => ShopOrder(
      id: id,
      uid: 'u1',
      status: OrderStatus.paid,
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
      items: const [
        OrderItem(productId: 'p1', sellerId: 's1', nameSnapshot: '강아지 사료 1kg', unitPrice: 20000, quantity: 1, lineTotal: 20000),
      ],
      shippingFees: const {'s1': 3000},
      itemsTotal: 20000,
      shippingTotal: 3000,
      grandTotal: 23000,
      shippingAddress: const ShippingAddress(name: '김구름', phone: '01012345678', zip: '04001', address1: '서울 마포구'),
      payment: const PaymentInfo(),
      orderName: '주문 $id',
    );

BookOrder _bookOrder(String id) => BookOrder(
      id: id,
      uid: 'u1',
      petName: '구름이',
      binding: BookBinding.saddle,
      pageCount: 40,
      copies: 1,
      diaryFrom: '2026-09-01',
      diaryTo: '2026-11-30',
      contentHash: 'h',
      amounts: const bp.BookAmounts(book: 1, extraCopies: 0, shipping: 0, remote: 0, coupon: 0, total: 1),
      paidBy: 'toss',
      paymentMethod: null,
      receiptUrl: null,
      shipping: const ShippingAddress(name: 'a', phone: 'b', zip: 'c', address1: 'd'),
      status: BookOrderStatus.paid,
      carrier: null,
      trackingNo: null,
      createdAt: DateTime(2026, 12, 1),
    );

MedicalRecord _record(String id) =>
    MedicalRecord(id: id, petId: _pet.id, date: DateTime(2026, 11, 2), hospitalName: '구름동물병원', memo: '접종');

final _banner = find.byType(GlobalBannerAd);

void main() {
  setUpAll(() => initializeDateFormatting('ko'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  List<Override> diaryOverrides(List<Diary> diaries) => [
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
        effectivePetsProvider.overrideWith((ref) async => const [_pet]),
        diaryRepositoryProvider.overrideWithValue(_FakeDiaryRepository(diaries)),
        userRepositoryProvider.overrideWithValue(UserRepository(firestore: FakeFirebaseFirestore())),
        diaryBookEnabledProvider.overrideWith((ref) => Stream.value(true)),
      ];

  group('A-1 새 자리 — 목록이 있을 때 맨 끝에 하나, 비었을 때 없음', () {
    Future<void> pumpDiaryList(WidgetTester tester, List<Diary> diaries) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: diaryOverrides(diaries),
          child: const MaterialApp(
            home: Scaffold(body: DiaryListBody(selectedPet: _pet, allPets: [_pet])),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('우리 아이 > 일기: 마지막 일기 카드 다음에 하나', (tester) async {
      await pumpDiaryList(tester, _diaries);
      final scrollable = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(_banner, 300, scrollable: scrollable);
      expect(_banner, findsOneWidget);
      // 마지막 일기(가장 오래된 첫 번째 일기)보다 아래, 그리고 ListView 안.
      expect(find.descendant(of: find.byType(ListView), matching: _banner), findsOneWidget);
      final lastText = tester.getBottomLeft(find.text('첫 번째 일기 글')).dy;
      expect(tester.getTopLeft(_banner).dy, greaterThan(lastText));
      // 아래 여백 96(떠 있는 [일기 쓰기] 자리)은 배너 아래 그대로.
      final list = tester.widget<ListView>(find.byType(ListView));
      expect((list.padding as EdgeInsets).bottom, 96);
    });

    testWidgets('우리 아이 > 일기: 0편(견본 장)에는 없음', (tester) async {
      await pumpDiaryList(tester, const []);
      expect(find.byKey(const ValueKey('diary_sample_page')), findsOneWidget);
      expect(_banner, findsNothing);
    });

    Future<void> pumpCalendar(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...diaryOverrides(_diaries),
            effectiveRecordsForPetProvider.overrideWith((ref, petId) => Stream.value(const <MedicalRecord>[])),
            effectiveAppointmentsForPetProvider.overrideWith((ref, petId) => Stream.value(const <Appointment>[])),
          ],
          child: const MaterialApp(home: Scaffold(body: PetCalendarBody(pet: _pet))),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('우리 아이 > 캘린더: 바깥 목록 맨 끝에 하나', (tester) async {
      await pumpCalendar(tester);
      await tester.scrollUntilVisible(_banner, 300, scrollable: find.byType(Scrollable).first);
      expect(_banner, findsOneWidget);
      final button = tester.getBottomLeft(find.byType(OutlinedButton)).dy;
      expect(tester.getTopLeft(_banner).dy, greaterThan(button), reason: '추가 버튼과 붙지 않게 그 아래');
    });

    Future<void> pumpHealth(WidgetTester tester, List<MedicalRecord> records) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            ...diaryOverrides(const []),
            effectiveRecordsForPetProvider.overrideWith((ref, petId) => Stream.value(records)),
          ],
          child: MaterialApp(home: Scaffold(body: PetHealthBody(pet: _pet, onPetDeleted: () {}))),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('우리 아이 > 진료기록: 기록이 있으면 하나, 없으면 없음', (tester) async {
      await pumpHealth(tester, [_record('r1'), _record('r2')]);
      await tester.scrollUntilVisible(_banner, 300, scrollable: find.byType(Scrollable).first);
      expect(_banner, findsOneWidget);
      expect(tester.getTopLeft(_banner).dy, greaterThan(tester.getBottomLeft(find.text('구름동물병원').last).dy));

      await pumpHealth(tester, const []);
      expect(find.text('아직 진료기록이 없어요'), findsOneWidget);
      expect(_banner, findsNothing);
    });

    testWidgets('쇼핑 주문 내역: 주문이 있으면 목록 끝에 하나, 없으면 없음', (tester) async {
      Future<void> pump(List<ShopOrder> orders) async {
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [myOrdersProvider.overrideWith((ref) => Stream.value(orders))],
          child: const MaterialApp(home: OrderHistoryScreen()),
        ));
        await tester.pumpAndSettle();
      }

      await pump([_shopOrder('a'), _shopOrder('b')]);
      expect(_banner, findsOneWidget);
      expect(tester.getTopLeft(_banner).dy, greaterThan(tester.getBottomLeft(find.text('주문 b')).dy));

      await pump(const []);
      expect(find.text('아직 주문 내역이 없어요'), findsOneWidget);
      expect(_banner, findsNothing);
    });

    testWidgets('그림일기 책 주문 내역: 주문이 있으면 목록 끝에 하나, 없으면 없음', (tester) async {
      Future<void> pump(List<BookOrder> orders) async {
        await tester.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [myBookOrdersProvider.overrideWith((ref) => Stream.value(orders))],
          child: const MaterialApp(home: BookOrderHistoryScreen()),
        ));
        await tester.pumpAndSettle();
      }

      await pump([_bookOrder('a'), _bookOrder('b')]);
      expect(_banner, findsOneWidget);
      expect(find.descendant(of: find.byType(ListView), matching: _banner), findsOneWidget);

      await pump(const []);
      expect(find.text('아직 책 주문 내역이 없어요'), findsOneWidget);
      expect(_banner, findsNothing);
    });
  });

  test('A-3 app-ads.txt: 구글 한 줄, 게시자 ID 자리가 채워져 있다', () {
    final lines = File('legal_site/public/app-ads.txt')
        .readAsLinesSync()
        .where((l) => l.trim().isNotEmpty)
        .toList();
    expect(lines, hasLength(1));
    expect(lines.single, matches(RegExp(r'^google\.com, pub-\d{16}, DIRECT, f08c47fec0942fa0$')));
  });

  group('A-2 넣지 않는 곳', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('ads'));
    tearDown(() => dir.delete(recursive: true));

    testWidgets('일기 상세', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...diaryOverrides(_diaries),
          diaryPageImageServiceProvider.overrideWithValue(_FakePageService(dir)),
        ],
        child: const MaterialApp(home: DiaryDetailScreen(diaryId: 'd1')),
      ));
      await tester.pumpAndSettle();
      expect(find.text('첫 번째 일기 글'), findsOneWidget);
      expect(_banner, findsNothing);
    });

    testWidgets('그림일기 장 보기·공유 화면', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...diaryOverrides(_diaries),
          diaryPageImageServiceProvider.overrideWithValue(_FakePageService(dir)),
          adSuppressionProvider.overrideWithValue(AppOpenAdSuppression()),
        ],
        child: MaterialApp(home: DiaryPageScreen(diary: _diaries.first)),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryPageScreen), findsOneWidget);
      expect(_banner, findsNothing);
    });

    Widget shopApp(Widget home) => ProviderScope(
          overrides: [
            shopRepositoryProvider.overrideWithValue(_FakeShopRepository([_product('p1')])),
            authStateProvider.overrideWith((ref) => Stream<User?>.value(null)),
          ],
          child: MaterialApp(home: home),
        );

    testWidgets('상품 상세', (tester) async {
      await tester.pumpWidget(shopApp(const ProductDetailScreen(productId: 'p1')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.pets), findsOneWidget, reason: '상품 상세가 그려졌다');
      expect(_banner, findsNothing);
    });

    testWidgets('쇼핑 주문서', (tester) async {
      await tester.pumpWidget(shopApp(CheckoutScreen(lines: [CartLine(product: _product('p1'), quantity: 1)])));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(_banner, findsNothing);
    });

    // 입력·흐름·병원 데이터 화면은 위젯을 띄우려면 지도·위치·결제위젯·실제
    // 병원 번들이 필요해, 화면 파일이 배너를 아예 쓰지 않는지로 지킨다.
    test('입력·흐름·결제·병원 데이터 화면 파일에 GlobalBannerAd가 없다', () {
      const files = [
        // 입력·흐름
        'lib/diary/screens/diary_form_screen.dart',
        'lib/screens/medical_record_form_screen.dart',
        'lib/screens/appointment_form_screen.dart',
        'lib/screens/pet_profile_form_screen.dart',
        'lib/screens/account_pet_form_screen.dart',
        'lib/screens/login_screen.dart',
        'lib/screens/signup_email_screen.dart',
        'lib/screens/signup_age_gender_screen.dart',
        'lib/screens/signup_pet_screen.dart',
        'lib/screens/signup_done_screen.dart',
        'lib/start_focus/start_focus_screen.dart',
        'lib/shop/screens/cart_screen.dart',
        'lib/shop/screens/checkout_screen.dart',
        'lib/shop/screens/address_search_screen.dart',
        'lib/shop/screens/order_complete_screen.dart',
        'lib/shop/payment/toss_payment_gateway.dart',
        'lib/diary_book/screens/book_order_screen.dart',
        'lib/diary_book/screens/book_order_complete_screen.dart',
        'lib/screens/info_screens.dart', // 회원 탈퇴
        // 일기 상세·그림일기 장·책 미리보기
        'lib/diary/screens/diary_detail_screen.dart',
        'lib/diary_book/screens/diary_page_screen.dart',
        'lib/diary_book/screens/diary_book_preview_screen.dart',
        'lib/diary_book/screens/diary_book_setup_screen.dart',
        // 상품 상세
        'lib/shop/screens/product_detail_screen.dart',
        // 병원 데이터(검색결과·병원 상세의 하단 고정 배너는 그대로 — 여기 없음)
        'lib/screens/saved_screen.dart',
        'lib/screens/compare_screen.dart',
        'lib/screens/fee_overview_screen.dart',
        'lib/screens/nearby_map_screen.dart',
      ];
      for (final path in files) {
        final source = File(path).readAsStringSync();
        expect(source.contains('GlobalBannerAd'), isFalse, reason: '$path에는 광고를 넣지 않는다');
      }
    });

    test('상세 화면(쇼핑·책 주문 상세)에는 없음 — 목록 화면에만', () {
      // 주문 상세는 같은 파일 안 다른 클래스라, 배너가 목록 itemBuilder에만 있는지 본다.
      for (final path in [
        'lib/shop/screens/order_history_screen.dart',
        'lib/diary_book/screens/book_order_history_screen.dart',
      ]) {
        final source = File(path).readAsStringSync();
        expect('GlobalBannerAd('.allMatches(source).length, 1, reason: path);
      }
    });
  });
}
