// 결제·주문 오류 문구(8차 T-3) — 토스·서버가 준 메시지를 그대로 쓰지 않고 코드별로
// 담담하게. 화면에는 이 문구 + 회색 작은 글씨로 코드만 보인다. 빨강·압박 표현 없음.

/// 사용자가 결제창을 닫았을 때(토스 `PAY_PROCESS_CANCELED`).
const String kPaymentCancelledMessage = '결제가 취소됐어요. 청구된 금액은 없어요.';

const String kTossUserCancelCode = 'PAY_PROCESS_CANCELED';

/// 결제창 실패(카드사 거절 등) — 돈은 나가지 않았다.
String paymentFailMessage(String code) {
  final head = switch (code) {
    'PAY_PROCESS_ABORTED' => '결제가 중간에 멈췄어요.',
    'REJECT_CARD_COMPANY' || 'REJECT_CARD_PAYMENT' || 'REJECT_ACCOUNT_PAYMENT' => '카드사에서 결제를 승인하지 않았어요. 다른 카드나 결제수단으로 다시 시도해 주세요.',
    'EXCEED_MAX_DAILY_PAYMENT_COUNT' || 'EXCEED_MAX_PAYMENT_AMOUNT' || 'EXCEED_MAX_AMOUNT' => '결제 한도를 넘었어요. 다른 결제수단으로 다시 시도해 주세요.',
    'INVALID_CARD_EXPIRATION' || 'INVALID_CARD_NUMBER' || 'INVALID_STOPPED_CARD' => '카드 정보를 확인해 주세요.',
    'NOT_AVAILABLE_PAYMENT' => '지금은 이 결제수단을 쓸 수 없어요. 다른 결제수단으로 다시 시도해 주세요.',
    _ => '결제를 마치지 못했어요. 다시 시도해 주세요.',
  };
  return '$head 청구된 금액은 없어요.';
}

/// 서버 함수(createShopOrder·confirmShopPayment·취소) 오류 이유 → 문구.
String shopServerMessage(String reason) => switch (reason) {
      'sold-out' || 'option-sold-out' || 'unavailable' => '품절되거나 판매가 멈춘 상품이 있어요. 장바구니를 확인해 주세요.',
      'option-required' => '옵션을 다시 골라 주세요.',
      'min-qty' => '최소 주문 수량보다 적게 담긴 상품이 있어요.',
      'invalid-quantity' || 'items' || 'empty-order' => '주문 상품을 다시 확인해 주세요.',
      'address-name' => '받는 사람 이름을 확인해 주세요.',
      'address-phone' => '연락처를 확인해 주세요(숫자 9~11자리).',
      'address-zip' => '우편번호를 확인해 주세요(숫자 5자리).',
      'address-address1' || 'address-address2' || 'address-memo' => '주소를 확인해 주세요.',
      'amount-mismatch' => '결제 금액이 주문과 달라 승인하지 않았어요. 청구된 금액은 없어요.',
      'order-status' => '이미 처리된 주문이에요. 주문 내역에서 확인해 주세요.',
      'use-cancel' => '아직 준비 전이라 바로 취소할 수 있어요.',
      'login-required' || 'not-owner' => '로그인을 다시 확인해 주세요.',
      'unknown-result' || 'network' => '결제 결과를 아직 확인하지 못했어요. 잠시 뒤 주문 내역에서 확인해 주세요.',
      _ => '잠시 뒤 다시 시도해 주세요.',
    };
