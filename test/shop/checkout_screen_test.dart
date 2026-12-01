import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/shop/data/shop_repository.dart';
import 'package:petcliniccheck/shop/models/cart_item.dart';
import 'package:petcliniccheck/shop/models/product.dart';
import 'package:petcliniccheck/shop/models/seller.dart';
import 'package:petcliniccheck/shop/models/shop_order.dart';
import 'package:petcliniccheck/shop/pricing.dart';
import 'package:petcliniccheck/shop/providers/shop_providers.dart';
import 'package:petcliniccheck/shop/screens/checkout_screen.dart';

/// 결제 게이트웨이가 없으면(클라이언트 키·결제 스위치 없음 — 테스트 기본 상태) 결제 버튼은
/// 배송지·동의를 전부 채워도 비활성 상태다 — 8차부터 앱은 주문을 직접 쓰지 않는다.
class _FakeShopRepository implements ShopRepository {
  final Seller seller;

  _FakeShopRepository(this.seller);

  @override
  Future<Seller?> fetchSeller(String sellerId) async => seller;

  @override
  Future<void> addToCart(String uid, {required String productId, String? optionId, int quantity = 1}) =>
      throw UnimplementedError();

  @override
  Future<void> clearCart(String uid) => throw UnimplementedError();

  @override
  Future<ProductPage> fetchProducts({
    ProductCategory? category,
    PetTypeTag? petType,
    LifeStageTag? lifeStage,
    int limit = 20,
    Object? cursor,
  }) =>
      throw UnimplementedError();

  @override
  Future<Product?> fetchProduct(String productId) => throw UnimplementedError();

  @override
  Future<ShopOrder?> fetchOrder(String orderId) => throw UnimplementedError();

  @override
  Future<void> removeFromCart(String uid, String itemId) => throw UnimplementedError();

  @override
  Stream<List<CartItem>> streamCart(String uid) => throw UnimplementedError();

  @override
  Stream<List<ShopOrder>> streamMyOrders(String uid) => throw UnimplementedError();

  @override
  Future<void> updateCartQuantity(String uid, String itemId, int quantity) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Product sampleProduct() => Product(
        id: 'p1',
        sellerId: 's1',
        name: '강아지 사료 1kg',
        price: 20000,
        status: ProductStatus.active,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

  Seller sampleSeller() => const Seller(
        id: 's1',
        name: '아깽이상점',
        status: SellerStatus.active,
        shipping: ShippingPolicy(baseFee: 3000),
      );

  testWidgets('결제 게이트웨이가 없으면(기본 상태) 배송지·동의를 전부 채워도 결제 버튼은 비활성이고, 주문이 만들어지지 않는다', (tester) async {
    final fakeRepo = _FakeShopRepository(sampleSeller());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [shopRepositoryProvider.overrideWithValue(fakeRepo)],
        child: MaterialApp(
          home: CheckoutScreen(lines: [CartLine(product: sampleProduct(), quantity: 1)]),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 결제 준비 중 안내가 보인다.
    expect(find.text('결제 준비 중이에요'), findsOneWidget);

    // 배송지를 전부 채운다.
    // 3차 업데이트 J-6: 라벨은 칸 위, 칸 안은 예시 글(힌트). 우편번호 검색이
    // 아직 없어 [주소 검색]을 누르면 우편번호·기본 주소를 직접 입력하게 열린다.
    await tester.enterText(find.widgetWithText(TextField, '이름'), '홍길동');
    await tester.enterText(find.widgetWithText(TextField, '010-0000-0000'), '01000000000');
    await tester.tap(find.text('주소 검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '우편번호'), '12345');
    await tester.enterText(find.widgetWithText(TextField, '기본 주소'), '서울시 어딘가');
    await tester.pumpAndSettle();

    // 필수 동의 2개를 모두 체크한다(ListView 아래쪽이라 스크롤부터).
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('주문 내용 확인 및 결제 진행 동의'), 300, scrollable: scrollable);
    await tester.pumpAndSettle();
    final agreements = find.byType(CheckboxListTile);
    expect(agreements, findsNWidgets(2));
    await tester.tap(agreements.at(0));
    await tester.pump();
    await tester.tap(agreements.at(1));
    await tester.pumpAndSettle();

    // 그래도 결제 버튼은 비활성이다(게이트웨이가 없어서).
    final button = tester.widget<FilledButton>(find.byKey(const ValueKey('checkout_pay')));
    expect(find.textContaining('원 결제하기'), findsOneWidget);
    expect(button.onPressed, isNull);

  });
}
