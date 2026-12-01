import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/shop/models/product.dart';
import 'package:petcliniccheck/shop/models/seller.dart';
import 'package:petcliniccheck/shop/pricing.dart';

/// 공용 가격 픽스처(functions/test/fixtures/pricing_cases.json) — 서버(Cloud Functions
/// createShopOrder의 functions/src/pricing.js)와 앱 계산이 같은 답을 내는지 확인한다.
/// 서버 쪽은 functions/test/pricing.test.js가 같은 파일을 읽는다(8차 T-2).
void main() {
  final fixture = jsonDecode(File('functions/test/fixtures/pricing_cases.json').readAsStringSync()) as Map<String, dynamic>;
  final products = {
    for (final e in (fixture['products'] as Map<String, dynamic>).entries)
      e.key: Product.fromFirestore(e.key, e.value as Map<String, dynamic>),
  };
  final sellers = {
    for (final e in (fixture['sellers'] as Map<String, dynamic>).entries)
      e.key: Seller.fromFirestore(e.key, e.value as Map<String, dynamic>),
  };

  for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('가격 픽스처: ${c['name']}', () {
      final lines = [
        for (final l in (c['lines'] as List).cast<Map<String, dynamic>>())
          () {
            final product = products[l['productId']]!;
            final optionId = l['optionId'] as String?;
            return CartLine(
              product: product,
              option: optionId == null ? null : product.options.firstWhere((o) => o.id == optionId),
              quantity: l['quantity'] as int,
            );
          }(),
      ];
      final summary = summarizeCart(lines, sellersById: sellers, isJeju: c['isJeju'] == true);
      final expected = c['expected'] as Map<String, dynamic>;
      expect(summary.itemsTotal, expected['itemsTotal']);
      expect(summary.shippingTotal, expected['shippingTotal']);
      expect(summary.grandTotal, expected['grandTotal']);
    });
  }
}
