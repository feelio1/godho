import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/toss_config.dart';
import '../../providers/auth_provider.dart';
import '../providers/shop_providers.dart';
import 'toss_payment_gateway.dart';

/// 서버(createShopOrder)가 만든 결제 대기 주문 — 금액은 서버가 정한 값이다.
class ServerOrder {
  final String orderId;
  final int amount;
  final String orderName;

  const ServerOrder({required this.orderId, required this.amount, required this.orderName});
}

/// 결제창 결과. 돈이 실제로 나가는지는 서버 승인(confirmShopPayment)이 정한다 —
/// [PaymentSucceeded]는 "토스 인증 성공, 이제 서버가 승인할 차례"라는 뜻이다.
sealed class PaymentOutcome {
  const PaymentOutcome();
}

class PaymentSucceeded extends PaymentOutcome {
  final String paymentKey;
  final String orderId;
  final int amount;

  const PaymentSucceeded({required this.paymentKey, required this.orderId, required this.amount});
}

/// 사용자가 결제창을 닫았다 — 청구된 금액 없음.
class PaymentCancelledByUser extends PaymentOutcome {
  const PaymentCancelledByUser();
}

/// 결제창이 실패를 알렸다(카드사 거절 등) — 청구된 금액 없음.
class PaymentFailed extends PaymentOutcome {
  final String code;

  const PaymentFailed(this.code);
}

/// 결제 게이트웨이 — 결제창을 띄우고 결과를 돌려준다. 승인은 하지 않는다.
abstract class PaymentGateway {
  /// 테스트 키라 실제로 청구되지 않는 결제인지.
  bool get isTestMode;

  Future<PaymentOutcome> pay(BuildContext context, ServerOrder order);
}

/// `config/shop`의 결제 스위치 — 문서·필드 없음·오류·로딩이면 전부 닫힘(fail-closed).
class ShopPaymentSwitch {
  final bool paymentEnabled;
  final bool allowTestKey;

  const ShopPaymentSwitch({this.paymentEnabled = false, this.allowTestKey = false});

  static const closed = ShopPaymentSwitch();
}

/// 결제를 열어도 되는지(8차 T-3) — 넷이 모두 참일 때만:
/// 1. 클라이언트 키가 있다, 2. `config/shop.paymentEnabled == true`,
/// 3. Firebase가 초기화돼 있다, 4. 릴리스 빌드에 테스트 키면 `allowTestKey == true`일 때만.
bool shouldOpenPayment({
  required String clientKey,
  required ShopPaymentSwitch paymentSwitch,
  required bool firebaseReady,
  required bool releaseMode,
}) {
  if (clientKey.isEmpty) return false;
  if (!paymentSwitch.paymentEnabled) return false;
  if (!firebaseReady) return false;
  if (releaseMode && isTossTestKey(clientKey) && !paymentSwitch.allowTestKey) return false;
  return true;
}

/// 토스 customerKey — uid를 그대로 쓰지 않고 uid의 SHA-256 앞 40자(영문 소문자·숫자,
/// 토스 규칙 2~50자 영문·숫자·`-_=.@` 안).
String tossCustomerKeyFor(String uid) => sha256.convert(utf8.encode('petcli:$uid')).toString().substring(0, 40);

/// 테스트에서 바꿔 끼우는 입력들.
final tossClientKeyProvider = Provider<String>((ref) => tossClientKey);
final firebaseReadyProvider = Provider<bool>((ref) {
  try {
    return Firebase.apps.isNotEmpty;
  } catch (_) {
    return false;
  }
});
final releaseModeProvider = Provider<bool>((ref) => kReleaseMode);

/// 결제 게이트웨이 — 결제를 열 수 없으면(위 조건 중 하나라도 거짓, 로그인 안 함) null이고,
/// 결제 버튼은 그 null을 보고 "결제 준비 중이에요"로 막힌다.
final paymentGatewayProvider = Provider<PaymentGateway?>((ref) {
  final clientKey = ref.watch(tossClientKeyProvider);
  final open = shouldOpenPayment(
    clientKey: clientKey,
    paymentSwitch: ref.watch(shopPaymentSwitchProvider).value ?? ShopPaymentSwitch.closed,
    firebaseReady: ref.watch(firebaseReadyProvider),
    releaseMode: ref.watch(releaseModeProvider),
  );
  final uid = ref.watch(authStateProvider).value?.uid;
  if (!open || uid == null) return null;
  return TossPaymentGateway(clientKey: clientKey, customerKey: tossCustomerKeyFor(uid));
});
