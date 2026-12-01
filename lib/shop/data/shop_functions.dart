import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../models/shop_order.dart';
import '../payment/payment_gateway.dart';

/// 쇼핑 서버 함수 호출이 실패했다 — [reason]은 서버가 준 기계용 이유(토스 오류 코드
/// 포함), [code]는 callable 상태(예: FAILED_PRECONDITION). 화면 문구는
/// `payment_messages.dart`가 [reason]으로 고른다(서버 메시지를 그대로 쓰지 않는다).
class ShopFunctionsException implements Exception {
  final String code;
  final String reason;

  const ShopFunctionsException(this.code, this.reason);

  /// 응답을 못 받아 결과를 모르는 경우(네트워크).
  bool get isNetwork => code == 'NETWORK';

  @override
  String toString() => 'ShopFunctionsException($code, $reason)';
}

/// 서버 승인 결과.
class PaymentConfirmation {
  final String orderId;

  /// `paid` 또는 `waitingForDeposit`(가상계좌 — 승인 처리하지 않음).
  final String status;
  final int amount;
  final String? method;
  final String? receiptUrl;

  const PaymentConfirmation({
    required this.orderId,
    required this.status,
    required this.amount,
    this.method,
    this.receiptUrl,
  });

  bool get isPaid => status == 'paid';

  factory PaymentConfirmation.fromMap(Map<String, dynamic> m) => PaymentConfirmation(
        orderId: m['orderId'] as String? ?? '',
        status: m['status'] as String? ?? '',
        amount: (m['amount'] as num?)?.toInt() ?? 0,
        method: m['method'] as String?,
        receiptUrl: m['receiptUrl'] as String?,
      );
}

/// 주문 줄 — 서버에는 상품·옵션·수량만 보낸다(금액은 보내지 않는다).
class OrderLineRequest {
  final String productId;
  final String? optionId;
  final int quantity;

  const OrderLineRequest({required this.productId, this.optionId, required this.quantity});

  Map<String, dynamic> toJson() => {'productId': productId, 'optionId': optionId, 'quantity': quantity};
}

/// 쇼핑 서버 함수(Cloud Functions, asia-northeast3) — 주문 생성·결제 승인·취소.
abstract class ShopFunctions {
  Future<ServerOrder> createShopOrder({required List<OrderLineRequest> items, required ShippingAddress address});

  Future<PaymentConfirmation> confirmShopPayment({
    required String paymentKey,
    required String orderId,
    required int amount,
  });

  Future<void> cancelShopOrder({required String orderId, required String reason});

  Future<void> requestOrderCancel({required String orderId, required String reason});
}

/// callable 프로토콜을 HTTPS로 직접 부른다(새 패키지 없이 — 이미 쓰는 `http`).
/// `POST https://asia-northeast3-{projectId}.cloudfunctions.net/{name}`,
/// 본문 `{"data": …}`, 인증 `Bearer {Firebase ID 토큰}`, 응답 `{"result": …}` 또는
/// `{"error": {"status", "message", "details": {"reason"}}}`.
class HttpShopFunctions implements ShopFunctions {
  static const region = 'asia-northeast3';

  final http.Client? client;
  const HttpShopFunctions({this.client});

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) =>
      callPetcliFunction(name, data, client: client);

  @override
  Future<ServerOrder> createShopOrder({required List<OrderLineRequest> items, required ShippingAddress address}) async {
    final r = await _call('createShopOrder', {
      'items': [for (final i in items) i.toJson()],
      'shippingAddress': address.toFirestore(),
    });
    return ServerOrder(
      orderId: r['orderId'] as String,
      amount: (r['amount'] as num).toInt(),
      orderName: r['orderName'] as String? ?? '',
    );
  }

  @override
  Future<PaymentConfirmation> confirmShopPayment({
    required String paymentKey,
    required String orderId,
    required int amount,
  }) async =>
      PaymentConfirmation.fromMap(
        await _call('confirmShopPayment', {'paymentKey': paymentKey, 'orderId': orderId, 'amount': amount}),
      );

  @override
  Future<void> cancelShopOrder({required String orderId, required String reason}) =>
      _call('cancelShopOrder', {'orderId': orderId, 'reason': reason});

  @override
  Future<void> requestOrderCancel({required String orderId, required String reason}) =>
      _call('requestOrderCancel', {'orderId': orderId, 'reason': reason});
}

/// 서버 callable 하나를 부른다(쇼핑·그림일기 책 주문이 같이 쓴다, 9차).
Future<Map<String, dynamic>> callPetcliFunction(
  String name,
  Map<String, dynamic> data, {
  http.Client? client,
  Duration timeout = const Duration(seconds: 40),
}) async {
  const region = HttpShopFunctions.region;
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) throw const ShopFunctionsException('UNAUTHENTICATED', 'login-required');
  final token = await user.getIdToken();
  final projectId = Firebase.app().options.projectId;
  final uri = Uri.parse('https://$region-$projectId.cloudfunctions.net/$name');
  http.Response res;
  try {
    final c = client ?? http.Client();
    res = await c
        .post(
          uri,
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
          body: jsonEncode({'data': data}),
        )
        .timeout(timeout);
  } catch (_) {
    throw const ShopFunctionsException('NETWORK', 'network');
  }
  return parseCallableResponse(res.statusCode, res.body);
}

/// callable 응답 해석(테스트용으로 따로 둔다).
Map<String, dynamic> parseCallableResponse(int statusCode, String body) {
  Map<String, dynamic> json;
  try {
    json = jsonDecode(body) as Map<String, dynamic>;
  } catch (_) {
    throw ShopFunctionsException('HTTP_$statusCode', 'internal');
  }
  final error = json['error'];
  if (error is Map<String, dynamic>) {
    final details = error['details'];
    final reason = details is Map<String, dynamic> ? details['reason'] as String? : null;
    throw ShopFunctionsException(error['status'] as String? ?? 'INTERNAL', reason ?? 'internal');
  }
  if (statusCode != 200) throw ShopFunctionsException('HTTP_$statusCode', 'internal');
  final result = json['result'];
  return result is Map<String, dynamic> ? result : <String, dynamic>{};
}

final shopFunctionsProvider = Provider<ShopFunctions>((ref) => const HttpShopFunctions());
