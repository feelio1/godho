'use strict';

/**
 * 운영자 관리 도구의 순수 규칙(테스트 대상) — 주문 상태는 정해진 순서로만 바뀐다.
 *   prepare : paid → preparing (공급사에 발주했을 때)
 *   ship    : preparing → shipped (+ 송장)
 *   deliver : shipped → delivered
 *   refund  : 결제 뒤 상태 → refunded(전액) / 부분이면 상태 그대로 + payment.canceledAmount
 */
const TRANSITIONS = {
  prepare: { from: ['paid'], to: 'preparing' },
  ship: { from: ['preparing'], to: 'shipped' },
  deliver: { from: ['shipped'], to: 'delivered' },
};

const REFUNDABLE = ['paid', 'preparing', 'shipped', 'delivered', 'cancelRequested', 'returnRequested', 'returned'];

function transitionFor(command) {
  const t = TRANSITIONS[command];
  if (!t) throw new Error(`알 수 없는 명령: ${command}`);
  return t;
}

function checkTransition(command, currentStatus) {
  const t = transitionFor(command);
  if (!t.from.includes(currentStatus)) {
    throw new Error(`지금 상태(${currentStatus})에서는 ${command}할 수 없어요 — ${t.from.join('·')}에서만 → ${t.to}`);
  }
  return t.to;
}

/**
 * 환불 계획 — 금액을 안 주면 남은 금액 전부. 반환 { amount, total, canceledAfter, full }.
 */
function planRefund(order, requestedAmount) {
  if (!REFUNDABLE.includes(order.status)) {
    throw new Error(`지금 상태(${order.status})에서는 환불할 수 없어요`);
  }
  const payment = order.payment || {};
  if (!payment.paymentKey) throw new Error('결제 정보(paymentKey)가 없는 주문이에요');
  const total = payment.totalAmount || order.grandTotal;
  const canceled = payment.canceledAmount || 0;
  const remaining = total - canceled;
  if (remaining <= 0) throw new Error('이미 전액 환불된 주문이에요');
  const amount = requestedAmount == null ? remaining : requestedAmount;
  if (!Number.isInteger(amount) || amount <= 0) throw new Error('환불 금액은 1원 이상 정수여야 해요');
  if (amount > remaining) throw new Error(`남은 금액(${remaining}원)보다 많이 환불할 수 없어요`);
  const canceledAfter = canceled + amount;
  return { amount, total, canceledAfter, full: canceledAfter === total };
}

/** 같은 환불 명령을 다시 실행해도 토스가 두 번 환불하지 않게 하는 키. */
function refundIdempotencyKey(orderId, canceledBefore, amount) {
  return `refund-${orderId}-${canceledBefore}-${amount}`;
}

function maskName(name) {
  const chars = Array.from(String(name || ''));
  if (chars.length <= 1) return chars.length ? '*' : '';
  if (chars.length === 2) return `${chars[0]}*`;
  return chars[0] + '*'.repeat(chars.length - 2) + chars[chars.length - 1];
}

/** list 한 줄 — 받는 분 이름은 가운데를 가린다. 배송지 전체는 show에서만. */
function listLine(order) {
  const when = order.createdAt instanceof Date ? order.createdAt.toISOString().slice(0, 16).replace('T', ' ') : '-';
  const name = maskName(order.shippingAddress && order.shippingAddress.name);
  const review = order.needsReview ? '  [확인 필요]' : '';
  return `${order.id}  ${when}  ${String(order.grandTotal).padStart(8)}원  ${order.status.padEnd(15)}  ${name}${review}`;
}

module.exports = { TRANSITIONS, REFUNDABLE, checkTransition, planRefund, refundIdempotencyKey, maskName, listLine };
