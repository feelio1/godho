import 'dart:async';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/providers/auth_provider.dart';
import 'package:petcliniccheck/screens/info_screens.dart' show ordersBlockingAccountDeletion;
import 'package:petcliniccheck/shop/data/address_search.dart';
import 'package:petcliniccheck/shop/data/shop_functions.dart';
import 'package:petcliniccheck/shop/data/shop_repository.dart';
import 'package:petcliniccheck/shop/models/cart_item.dart';
import 'package:petcliniccheck/shop/models/product.dart';
import 'package:petcliniccheck/shop/models/seller.dart';
import 'package:petcliniccheck/shop/models/shop_order.dart';
import 'package:petcliniccheck/shop/payment/payment_gateway.dart';
import 'package:petcliniccheck/shop/payment/payment_messages.dart';
import 'package:petcliniccheck/shop/payment/toss_payment_gateway.dart';
import 'package:petcliniccheck/shop/pricing.dart';
import 'package:petcliniccheck/shop/providers/shop_providers.dart';
import 'package:petcliniccheck/shop/screens/checkout_screen.dart';
import 'package:petcliniccheck/shop/screens/order_complete_screen.dart';
import 'package:petcliniccheck/shop/screens/order_history_screen.dart';
import 'package:petcliniccheck/theme/app_colors.dart';

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeShopRepository implements ShopRepository {
  final Seller seller;
  final List<ShopOrder> orders;
  final removed = <String>[];

  _FakeShopRepository(this.seller, {this.orders = const []});

  @override
  Future<Seller?> fetchSeller(String sellerId) async => seller;

  @override
  Future<void> removeFromCart(String uid, String itemId) async => removed.add(itemId);

  @override
  Stream<List<ShopOrder>> streamMyOrders(String uid) => Stream.value(orders);

  @override
  Stream<List<CartItem>> streamCart(String uid) => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _FakeFunctions implements ShopFunctions {
  int serverAmount;
  ShopFunctionsException? createError;
  ShopFunctionsException? confirmError;
  final calls = <String>[];
  List<OrderLineRequest>? sentItems;

  _FakeFunctions({required this.serverAmount});

  @override
  Future<ServerOrder> createShopOrder({required List<OrderLineRequest> items, required ShippingAddress address}) async {
    calls.add('create');
    sentItems = items;
    if (createError != null) throw createError!;
    return ServerOrder(orderId: 'order_1', amount: serverAmount, orderName: '강아지 사료 1kg');
  }

  @override
  Future<PaymentConfirmation> confirmShopPayment({
    required String paymentKey,
    required String orderId,
    required int amount,
  }) async {
    calls.add('confirm:$paymentKey:$orderId:$amount');
    if (confirmError != null) throw confirmError!;
    return PaymentConfirmation(
      orderId: orderId,
      status: 'paid',
      amount: amount,
      method: '카드',
      receiptUrl: 'https://dashboard.tosspayments.com/receipt/x',
    );
  }

  @override
  Future<void> cancelShopOrder({required String orderId, required String reason}) async => calls.add('cancel:$orderId');

  @override
  Future<void> requestOrderCancel({required String orderId, required String reason}) async =>
      calls.add('request:$orderId');
}

class _FakeGateway implements PaymentGateway {
  final PaymentOutcome Function(ServerOrder order) result;
  final paid = <ServerOrder>[];

  _FakeGateway(this.result);

  @override
  bool get isTestMode => true;

  @override
  Future<PaymentOutcome> pay(BuildContext context, ServerOrder order) async {
    paid.add(order);
    return result(order);
  }
}

class _FakeAddressSearch implements AddressSearch {
  @override
  final bool isAvailable;
  final bool fails;

  _FakeAddressSearch({this.isAvailable = true, this.fails = false});

  @override
  Future<List<AddressResult>> search(String query) async {
    if (fails) throw const AddressSearchUnavailable();
    return const [
      AddressResult(roadAddress: '서울 마포구 월드컵로 1 (구름빌딩)', jibunAddress: '서울 마포구 망원동 1', zip: '04001'),
    ];
  }
}

Product _product() => Product(
      id: 'p1',
      sellerId: 's1',
      name: '강아지 사료 1kg',
      price: 20000,
      status: ProductStatus.active,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

const _seller = Seller(id: 's1', name: '아깽이상점', status: SellerStatus.active, csPhone: '02-000-0000', csEmail: 'cs@example.com', shipping: ShippingPolicy(baseFee: 3000));

ShopOrder _order(OrderStatus status, {String id = 'o1', PaymentInfo payment = const PaymentInfo()}) => ShopOrder(
      id: id,
      uid: 'u1',
      status: status,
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
      payment: payment,
      orderName: '강아지 사료 1kg 외 $id',
    );

void main() {
  group('T-3 결제 게이트웨이 열기 조건(fail-closed)', () {
    test('클라이언트 키 · paymentEnabled · Firebase · 릴리스 테스트 키', () {
      const open = ShopPaymentSwitch(paymentEnabled: true);
      bool decide({String key = 'live_gck_x', ShopPaymentSwitch sw = open, bool firebase = true, bool release = false}) =>
          shouldOpenPayment(clientKey: key, paymentSwitch: sw, firebaseReady: firebase, releaseMode: release);
      expect(decide(), isTrue);
      expect(decide(key: ''), isFalse);
      expect(decide(sw: ShopPaymentSwitch.closed), isFalse);
      expect(decide(firebase: false), isFalse);
      expect(decide(key: 'test_gck_x', release: false), isTrue, reason: '디버그·프로필 빌드는 테스트 키로 결제 가능');
      expect(decide(key: 'test_gck_x', release: true), isFalse, reason: '릴리스 + 테스트 키 + allowTestKey 없음 → 닫힘');
      expect(
        decide(key: 'test_gck_x', release: true, sw: const ShopPaymentSwitch(paymentEnabled: true, allowTestKey: true)),
        isTrue,
      );
      expect(decide(key: 'live_gck_x', release: true), isTrue);
    });

    Future<PaymentGateway?> gatewayWith({
      required String key,
      Stream<ShopPaymentSwitch>? sw,
      FakeFirebaseFirestore? firestore,
      bool release = false,
    }) async {
      final container = ProviderContainer(overrides: [
        tossClientKeyProvider.overrideWithValue(key),
        firebaseReadyProvider.overrideWithValue(true),
        releaseModeProvider.overrideWithValue(release),
        authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
        if (sw != null) shopPaymentSwitchProvider.overrideWith((ref) => sw),
        if (firestore != null) shopFirestoreProvider.overrideWithValue(firestore),
      ]);
      addTearDown(container.dispose);
      container.listen(paymentGatewayProvider, (_, _) {});
      await container.read(authStateProvider.future);
      try {
        await container.read(shopPaymentSwitchProvider.future).timeout(const Duration(milliseconds: 200));
      } catch (_) {}
      await Future<void>.delayed(Duration.zero);
      return container.read(paymentGatewayProvider);
    }

    test('키 없음 / paymentEnabled 없음·false·문자열·오류 → null("결제 준비 중이에요"), 둘 다 있으면 토스 구현체', () async {
      final none = FakeFirebaseFirestore();
      expect(await gatewayWith(key: 'live_gck_x', firestore: none), isNull, reason: '문서 없음');
      final falsy = FakeFirebaseFirestore();
      await falsy.collection('config').doc('shop').set({'enabled': true, 'paymentEnabled': false});
      expect(await gatewayWith(key: 'live_gck_x', firestore: falsy), isNull);
      final stringy = FakeFirebaseFirestore();
      await stringy.collection('config').doc('shop').set({'paymentEnabled': 'true'});
      expect(await gatewayWith(key: 'live_gck_x', firestore: stringy), isNull);
      expect(await gatewayWith(key: 'live_gck_x', sw: Stream.error(StateError('offline'))), isNull);
      expect(await gatewayWith(key: 'live_gck_x', sw: const Stream<ShopPaymentSwitch>.empty()), isNull, reason: '로딩 중');

      final on = FakeFirebaseFirestore();
      await on.collection('config').doc('shop').set({'paymentEnabled': true});
      expect(await gatewayWith(key: '', firestore: on), isNull, reason: '클라이언트 키 없음');
      final gateway = await gatewayWith(key: 'live_gck_x', firestore: on);
      expect(gateway, isA<TossPaymentGateway>());
      expect(gateway!.isTestMode, isFalse);
    });

    test('릴리스 + 테스트 키 + allowTestKey 없음 → 닫힘, allowTestKey true면 열림', () async {
      final fs = FakeFirebaseFirestore();
      await fs.collection('config').doc('shop').set({'paymentEnabled': true});
      expect(await gatewayWith(key: 'test_gck_x', firestore: fs, release: true), isNull);
      final fs2 = FakeFirebaseFirestore();
      await fs2.collection('config').doc('shop').set({'paymentEnabled': true, 'allowTestKey': true});
      final g = await gatewayWith(key: 'test_gck_x', firestore: fs2, release: true);
      expect(g, isA<TossPaymentGateway>());
      expect(g!.isTestMode, isTrue);
    });

    test('customerKey는 uid 그대로가 아니고 토스 규칙(2~50자 영문·숫자·-_=.@) 안의 고정값', () {
      final key = tossCustomerKeyFor('someFirebaseUid123');
      expect(key.length, 40);
      expect(RegExp(r'^[A-Za-z0-9\-_=.@]{2,50}$').hasMatch(key), isTrue);
      expect(key.contains('someFirebaseUid123'), isFalse);
      expect(tossCustomerKeyFor('someFirebaseUid123'), key);
    });

    testWidgets('테스트 키면 "테스트 결제" 칩', (tester) async {
      expect(const TossPaymentGateway(clientKey: 'test_gck_abc', customerKey: 'k').isTestMode, isTrue);
      expect(const TossPaymentGateway(clientKey: 'live_gck_abc', customerKey: 'k').isTestMode, isFalse);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: TestPaymentChip())));
      expect(find.text('테스트 결제 · 실제로 청구되지 않아요'), findsOneWidget);
    });
  });

  group('T-3 주문서 결제 흐름', () {
    late _FakeShopRepository repo;
    late _FakeFunctions functions;

    Future<void> pumpCheckout(
      WidgetTester tester, {
      required PaymentGateway? gateway,
      AddressSearch? search,
      int serverAmount = 23000,
    }) async {
      repo = _FakeShopRepository(_seller);
      functions = _FakeFunctions(serverAmount: serverAmount);
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          shopRepositoryProvider.overrideWithValue(repo),
          shopFunctionsProvider.overrideWithValue(functions),
          paymentGatewayProvider.overrideWithValue(gateway),
          addressSearchProvider.overrideWithValue(search ?? _FakeAddressSearch(isAvailable: false)),
          authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => CheckoutScreen(
                        lines: [CartLine(product: _product(), quantity: 1)],
                        cartItemIds: const ['cart_1'],
                      ),
                    ),
                  ),
                  child: const Text('주문서 열기'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('주문서 열기'));
      await tester.pumpAndSettle();
    }

    // 결제 진행 중엔 버튼에 진행 표시가 돌아 pumpAndSettle이 끝나지 않는다 — 정해진 만큼만 흘린다.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> fillAndPay(WidgetTester tester) async {
      await tester.enterText(find.widgetWithText(TextField, '이름'), '김구름');
      await tester.enterText(find.widgetWithText(TextField, '010-0000-0000'), '01012345678');
      await tester.tap(find.text('주소 검색'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '우편번호'), '04001');
      await tester.enterText(find.widgetWithText(TextField, '기본 주소'), '서울 마포구 월드컵로 1');
      // "주소 검색을 쓸 수 없어요" 스낵바가 결제 버튼을 가리지 않게 닫는다.
      tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).hideCurrentSnackBar();
      await tester.pumpAndSettle();
      final agreements = find.byType(CheckboxListTile);
      await tester.tap(agreements.at(0));
      await tester.tap(agreements.at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('checkout_pay')));
      await settle(tester);
    }

    PaymentOutcome success(ServerOrder o) => PaymentSucceeded(paymentKey: 'pk_1', orderId: o.orderId, amount: o.amount);

    testWidgets('게이트웨이가 없으면 "결제 준비 중이에요"', (tester) async {
      await pumpCheckout(tester, gateway: null);
      expect(find.text('결제 준비 중이에요'), findsOneWidget);
    });

    testWidgets('서버 금액이 같으면 바로 결제 화면 → 성공 → confirm → 장바구니에서 빼고 완료 화면', (tester) async {
      final gateway = _FakeGateway(success);
      await pumpCheckout(tester, gateway: gateway);
      await fillAndPay(tester);
      expect(find.textContaining('가격이 바뀌어'), findsNothing);
      expect(functions.sentItems!.single.productId, 'p1');
      expect(gateway.paid.single.amount, 23000);
      expect(functions.calls, ['create', 'confirm:pk_1:order_1:23000']);
      expect(repo.removed, ['cart_1']);
      expect(find.byType(OrderCompleteScreen), findsOneWidget);
      expect(find.text('주문이 완료됐어요'), findsOneWidget);
      expect(find.text('order_1'), findsOneWidget);
      expect(find.text('23,000원'), findsOneWidget);
      expect(find.text('카드'), findsOneWidget);
      expect(find.byKey(const ValueKey('order_receipt')), findsOneWidget);
      expect(find.text('주문 내역 보기'), findsOneWidget);
    });

    testWidgets('서버 금액이 다르면 결제 전에 확인 — [취소]면 결제 안 함, [결제하기]면 서버 금액으로', (tester) async {
      final gateway = _FakeGateway(success);
      await pumpCheckout(tester, gateway: gateway, serverAmount: 24000);
      await fillAndPay(tester);
      expect(find.text('가격이 바뀌어 24,000원이에요. 이 금액으로 결제할까요?'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(gateway.paid, isEmpty);
      expect(find.byType(CheckoutScreen), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('checkout_pay')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('price_changed_pay')));
      await settle(tester);
      expect(gateway.paid.single.amount, 24000);
      expect(functions.calls.last, 'confirm:pk_1:order_1:24000');
    });

    testWidgets('사용자 취소 → "청구된 금액은 없어요", 주문서에 남음(confirm 안 부름)', (tester) async {
      await pumpCheckout(tester, gateway: _FakeGateway((_) => const PaymentCancelledByUser()));
      await fillAndPay(tester);
      expect(find.text(kPaymentCancelledMessage), findsOneWidget);
      expect(functions.calls, ['create']);
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(repo.removed, isEmpty);
    });

    testWidgets('결제창 실패 → 코드별 담담한 문구 + 회색 코드', (tester) async {
      await pumpCheckout(tester, gateway: _FakeGateway((_) => const PaymentFailed('REJECT_CARD_COMPANY')));
      await fillAndPay(tester);
      expect(find.text(paymentFailMessage('REJECT_CARD_COMPANY')), findsOneWidget);
      expect(find.text('REJECT_CARD_COMPANY'), findsOneWidget);
      expect(find.textContaining('청구된 금액은 없어요'), findsOneWidget);
    });

    testWidgets('confirm 실패 → 안내 후 주문서로(완료 화면·장바구니 정리 없음)', (tester) async {
      await pumpCheckout(tester, gateway: _FakeGateway(success));
      functions.confirmError = const ShopFunctionsException('ABORTED', 'REJECT_CARD_COMPANY');
      await fillAndPay(tester);
      expect(find.text(shopServerMessage('REJECT_CARD_COMPANY')), findsOneWidget);
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(find.byType(OrderCompleteScreen), findsNothing);
      expect(repo.removed, isEmpty);
    });

    testWidgets('createShopOrder 거부(품절) → 결제 화면을 열지 않음', (tester) async {
      final gateway = _FakeGateway(success);
      await pumpCheckout(tester, gateway: gateway);
      functions.createError = const ShopFunctionsException('FAILED_PRECONDITION', 'sold-out');
      await fillAndPay(tester);
      expect(find.text(shopServerMessage('sold-out')), findsOneWidget);
      expect(gateway.paid, isEmpty);
    });

    testWidgets('동의 문구는 "처리 위탁 안내 (상품 공급업체·택배사)", [보기]는 받는 곳·항목·목적', (tester) async {
      await pumpCheckout(tester, gateway: null);
      expect(find.text('배송을 위한 개인정보 처리 위탁 안내 (상품 공급업체·택배사)'), findsOneWidget);
      expect(find.textContaining('제3자 제공'), findsNothing);
      await tester.tap(find.text('보기').last);
      await tester.pumpAndSettle();
      // 개인정보처리방침 5항(처리 위탁)의 공급업체·택배사 줄과 같은 내용.
      expect(find.textContaining('받는 곳: 상품 공급업체, 공급업체가 지정한 택배사'), findsOneWidget);
      expect(find.textContaining('전달 항목: 받는 분 이름·연락처·주소·배송 메모·주문 상품 정보'), findsOneWidget);
      expect(find.textContaining('목적: 주문 상품의 포장·발송(위탁배송), 교환·반품 처리, 상품 배송'), findsOneWidget);
    });
  });

  group('T-7 주소 검색', () {
    Future<void> pumpWith(WidgetTester tester, AddressSearch search) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          shopRepositoryProvider.overrideWithValue(_FakeShopRepository(_seller)),
          paymentGatewayProvider.overrideWithValue(_FakeGateway((_) => const PaymentCancelledByUser())),
          addressSearchProvider.overrideWithValue(search),
          authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
        ],
        child: MaterialApp(home: CheckoutScreen(lines: [CartLine(product: _product(), quantity: 1)])),
      ));
      await tester.pumpAndSettle();
    }

    String fieldText(WidgetTester tester, String hint) =>
        tester.widget<TextField>(find.widgetWithText(TextField, hint)).controller!.text;

    testWidgets('결과를 고르면 우편번호·기본 주소가 채워지고 상세 주소 칸에 포커스', (tester) async {
      await pumpWith(tester, _FakeAddressSearch());
      await tester.tap(find.text('주소 검색'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('address_query')), '월드컵로 1');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.text('서울 마포구 망원동 1'), findsOneWidget);
      expect(find.text('04001'), findsOneWidget);
      await tester.tap(find.text('서울 마포구 월드컵로 1 (구름빌딩)'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutScreen), findsOneWidget);
      final zip = tester.widget<TextField>(find.byType(TextField).at(2));
      expect(zip.controller!.text, '04001');
      final a1 = tester.widget<TextField>(find.byType(TextField).at(3));
      expect(a1.controller!.text, '서울 마포구 월드컵로 1 (구름빌딩)');
      final a2 = tester.widget<TextField>(find.widgetWithText(TextField, '상세주소 (동·호수, 선택)'));
      expect(a2.focusNode!.hasFocus, isTrue);
    });

    testWidgets('키 없음 → 바로 직접 입력, 호출 실패 → 직접 입력으로 돌아옴', (tester) async {
      await pumpWith(tester, _FakeAddressSearch(isAvailable: false));
      await tester.tap(find.text('주소 검색'));
      await tester.pumpAndSettle();
      expect(find.text('주소 검색을 쓸 수 없어요. 우편번호와 주소를 직접 입력해 주세요.'), findsOneWidget);
      expect(tester.widget<TextField>(find.widgetWithText(TextField, '우편번호')).readOnly, isFalse);
      await tester.pumpWidget(const SizedBox());

      await pumpWith(tester, _FakeAddressSearch(fails: true));
      await tester.tap(find.text('주소 검색'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('address_query')), '월드컵로');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.byType(CheckoutScreen), findsOneWidget);
      expect(tester.widget<TextField>(find.widgetWithText(TextField, '기본 주소')).readOnly, isFalse);
      expect(fieldText(tester, '우편번호'), '');
    });

    testWidgets('우편번호가 비면 결제 버튼 비활성', (tester) async {
      await pumpWith(tester, _FakeAddressSearch(isAvailable: false));
      await tester.enterText(find.widgetWithText(TextField, '이름'), '김구름');
      await tester.enterText(find.widgetWithText(TextField, '010-0000-0000'), '01012345678');
      await tester.tap(find.text('주소 검색'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '기본 주소'), '서울 마포구 월드컵로 1');
      final agreements = find.byType(CheckboxListTile);
      await tester.tap(agreements.at(0));
      await tester.tap(agreements.at(1));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('checkout_pay'))).onPressed, isNull);
    });

    test('카카오 응답 해석: 우편번호 있는 도로명 주소만', () {
      const body = '{"documents":['
          '{"address":{"address_name":"서울 마포구 망원동 1"},"road_address":{"address_name":"서울 마포구 월드컵로 1","zone_no":"04001","building_name":"구름빌딩"}},'
          '{"address":{"address_name":"서울 마포구 망원동"},"road_address":null}'
          ']}';
      final r = parseKakaoAddressResults(body);
      expect(r, hasLength(1));
      expect(r.single.zip, '04001');
      expect(r.single.roadAddress, '서울 마포구 월드컵로 1 (구름빌딩)');
      expect(r.single.jibunAddress, '서울 마포구 망원동 1');
    });
  });

  group('T-6·T-10 주문 내역·상세', () {
    Future<void> pumpDetail(WidgetTester tester, ShopOrder order, _FakeFunctions functions) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          orderProvider(order.id).overrideWith((ref) async => order),
          shopFunctionsProvider.overrideWithValue(functions),
          sellerProvider('s1').overrideWith((ref) async => _seller),
        ],
        child: MaterialApp(home: OrderDetailScreen(orderId: order.id)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('paid만 [주문 취소] → 확인 → cancelShopOrder → 환불 안내', (tester) async {
      final functions = _FakeFunctions(serverAmount: 0);
      await pumpDetail(tester, _order(OrderStatus.paid), functions);
      expect(find.byKey(const ValueKey('order_cancel')), findsOneWidget);
      expect(find.byKey(const ValueKey('order_inquire')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('order_cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('order_cancel_confirm')));
      await tester.pumpAndSettle();
      expect(functions.calls, ['cancel:o1']);
      expect(find.text('주문을 취소했어요. 카드사에 따라 환불까지 며칠 걸릴 수 있어요.'), findsOneWidget);
    });

    testWidgets('preparing 이후는 [취소·반품 문의] → 판매자 고객센터 + requestOrderCancel', (tester) async {
      for (final status in [OrderStatus.preparing, OrderStatus.shipped, OrderStatus.delivered]) {
        final functions = _FakeFunctions(serverAmount: 0);
        await pumpDetail(tester, _order(status), functions);
        expect(find.byKey(const ValueKey('order_cancel')), findsNothing);
        expect(find.byKey(const ValueKey('order_inquire')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('order_inquire')));
        await tester.pumpAndSettle();
        expect(find.text('전화 02-000-0000'), findsOneWidget);
        expect(find.text('이메일 cs@example.com'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('order_inquiry_send')));
        await tester.pumpAndSettle();
        expect(functions.calls, ['request:o1']);
        await tester.pumpWidget(const SizedBox());
      }
      for (final status in [OrderStatus.cancelled, OrderStatus.refunded, OrderStatus.cancelRequested]) {
        await pumpDetail(tester, _order(status), _FakeFunctions(serverAmount: 0));
        expect(find.byKey(const ValueKey('order_cancel')), findsNothing);
        expect(find.byKey(const ValueKey('order_inquire')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('배송 중: 택배사 + 송장 + [배송 조회], 영수증 주소가 있으면 [영수증 보기]', (tester) async {
      final order = ShopOrder(
        id: 'o9',
        uid: 'u1',
        status: OrderStatus.shipped,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
        items: const [],
        shippingFees: const {'s1': 0},
        itemsTotal: 0,
        shippingTotal: 0,
        grandTotal: 0,
        shippingAddress: const ShippingAddress(name: '김구름', phone: '0', zip: '04001', address1: '서울'),
        payment: const PaymentInfo(receiptUrl: 'https://receipt/x', method: '카드'),
        shipments: const {'s1': ShipmentInfo(carrier: 'CJ대한통운', trackingNo: '1234-5678-9012')},
      );
      await pumpDetail(tester, order, _FakeFunctions(serverAmount: 0));
      expect(find.text('CJ대한통운 1234-5678-9012'), findsOneWidget);
      expect(find.byKey(const ValueKey('order_tracking')), findsOneWidget);
      expect(find.byKey(const ValueKey('order_detail_receipt')), findsOneWidget);
      expect(trackingUri('CJ대한통운', '1234-5678-9012').toString(), contains('wblNo=123456789012'));
      expect(trackingUri('어딘가택배', '1'), isNull);
    });

    testWidgets('목록에서 pendingPayment·expired는 빠진다', (tester) async {
      final orders = [
        _order(OrderStatus.paid, id: 'a'),
        _order(OrderStatus.pendingPayment, id: 'b'),
        _order(OrderStatus.expired, id: 'c'),
        _order(OrderStatus.delivered, id: 'd'),
      ];
      await tester.pumpWidget(ProviderScope(
        overrides: [myOrdersProvider.overrideWith((ref) => Stream.value(orders))],
        child: const MaterialApp(home: OrderHistoryScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('강아지 사료 1kg 외 a'), findsOneWidget);
      expect(find.text('강아지 사료 1kg 외 d'), findsOneWidget);
      expect(find.text('강아지 사료 1kg 외 b'), findsNothing);
      expect(find.text('강아지 사료 1kg 외 c'), findsNothing);
      expect(find.text('결제 완료'), findsOneWidget);
      expect(find.text('배송 완료'), findsOneWidget);
    });

    test('상태 문구와 배지 색 — 빨강·주황 없이 네이비·회색만', () {
      expect(orderStatusLabel(OrderStatus.paid), '결제 완료');
      expect(orderStatusLabel(OrderStatus.preparing), '상품 준비 중');
      expect(orderStatusLabel(OrderStatus.shipped), '배송 중');
      expect(orderStatusLabel(OrderStatus.delivered), '배송 완료');
      expect(orderStatusLabel(OrderStatus.cancelRequested), '취소 요청');
      expect(orderStatusLabel(OrderStatus.cancelled), '취소됨');
      expect(orderStatusLabel(OrderStatus.refunded), '환불됨');
      expect(orderStatusLabel(OrderStatus.pendingPayment), '입금 대기');
      final allowed = [AppColors.primarySoft, AppColors.primaryTextTone, AppColors.closedBg, AppColors.closedText];
      for (final s in OrderStatus.values) {
        final c = orderStatusColors(s);
        expect(allowed, containsAll([c.background, c.foreground]), reason: s.name);
        for (final color in [c.background, c.foreground]) {
          final hsv = HSVColor.fromColor(color);
          final reddish = hsv.saturation > 0.3 && (hsv.hue < 45 || hsv.hue > 330);
          expect(reddish, isFalse, reason: '${s.name} $color');
        }
      }
      expect(OrderStatus.fromFirestore('expired'), OrderStatus.expired);
      expect(OrderStatus.fromFirestore('뭔가새로운값'), OrderStatus.pendingPayment, reason: '알 수 없는 값은 목록에 안 보이는 안전한 기본값');
      expect(OrderStatus.fromFirestore('뭔가새로운값').isVisibleInHistory, isFalse);
    });
  });

  group('T-9 탈퇴 · 서버 함수 응답', () {
    test('진행 중 주문이 있으면 탈퇴 전에 안내, 배송이 끝났으면 통과, 못 읽으면 멈춤', () async {
      expect(
        await ordersBlockingAccountDeletion(_FakeShopRepository(_seller, orders: [_order(OrderStatus.shipped)]), 'u1'),
        '진행 중인 주문이 있어요. 배송이 끝난 뒤 탈퇴할 수 있어요.',
      );
      expect(
        await ordersBlockingAccountDeletion(
          _FakeShopRepository(_seller, orders: [_order(OrderStatus.delivered), _order(OrderStatus.expired), _order(OrderStatus.pendingPayment)]),
          'u1',
        ),
        isNull,
      );
      expect(await ordersBlockingAccountDeletion(_ThrowingRepo(), 'u1'), isNotNull);
    });

    test('callable 응답 해석 — result / error.details.reason', () {
      expect(parseCallableResponse(200, '{"result":{"orderId":"o1","amount":1}}')['orderId'], 'o1');
      expect(
        () => parseCallableResponse(400, '{"error":{"status":"FAILED_PRECONDITION","message":"x","details":{"reason":"min-qty"}}}'),
        throwsA(isA<ShopFunctionsException>().having((e) => e.reason, 'reason', 'min-qty').having((e) => e.code, 'code', 'FAILED_PRECONDITION')),
      );
      expect(() => parseCallableResponse(500, 'oops'), throwsA(isA<ShopFunctionsException>()));
    });
  });

  group('T-1·T-11 설정·비밀값', () {
    test('버전 1.0.0+10 이후, intl 0.20.3 그대로, 토스 SDK 추가', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(int.parse(RegExp(r'\nversion: 1\.0\.0\+(\d+)\n').firstMatch(pubspec)!.group(1)!), greaterThanOrEqualTo(10));
      expect(pubspec, contains('\n  intl: 0.20.3\n'));
      expect(pubspec, contains('tosspayments_widget_sdk_flutter:'));
      expect(File('pubspec.lock').readAsStringSync(), contains('  intl:\n    dependency: "direct main"\n    description:\n      name: intl\n      sha256:'));
    });

    test('앱 코드에 토스 시크릿 키가 없다(클라이언트 키는 dart-define으로만)', () {
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        expect(RegExp(r'(test|live)_(g?sk)_[A-Za-z0-9]').hasMatch(src), isFalse, reason: f.path);
        expect(RegExp(r'(test|live)_g?ck_[A-Za-z0-9]{6,}').hasMatch(src), isFalse, reason: f.path);
      }
      expect(File('lib/config/toss_config.dart').readAsStringSync(), contains("String.fromEnvironment('TOSS_CLIENT_KEY'"));
    });

    test('orders: 클라이언트 create·update·delete 금지, 읽기는 본인만', () {
      final rules = File('firestore.rules').readAsStringSync();
      final orders = rules.substring(rules.indexOf('match /orders/{orderId}'));
      expect(orders, contains('allow read: if request.auth != null && resource.data.uid == request.auth.uid;'));
      expect(orders, contains('allow create, update, delete: if false;'));
    });
  });
}

class _ThrowingRepo implements ShopRepository {
  @override
  Stream<List<ShopOrder>> streamMyOrders(String uid) => Stream.error(StateError('offline'));

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
