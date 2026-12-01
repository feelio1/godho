'use strict';

const crypto = require('crypto');

/**
 * 그림일기 책 주문 관리 규칙(9차, 테스트 대상) — 상태는 정해진 순서로만 바뀐다.
 *   printing : paid → printing (인쇄소에 주문했을 때)
 *   ship     : printing·reprint → shipped (+ 택배사·송장)
 *   deliver  : shipped → delivered
 *   reprint  : shipped·delivered → reprint (불량·파손·잘못된 배송으로 다시 만들 때, 사유 필수)
 *   refund   : 결제 뒤 상태 → refunded(전액) / 부분이면 상태 그대로 + payment.canceledAmount
 */
const BOOK_TRANSITIONS = {
  printing: { from: ['paid'], to: 'printing', at: 'printingAt' },
  ship: { from: ['printing', 'reprint'], to: 'shipped', at: 'shippedAt' },
  deliver: { from: ['shipped'], to: 'delivered', at: 'deliveredAt' },
  reprint: { from: ['shipped', 'delivered'], to: 'reprint', at: 'reprintAt' },
};

const BOOK_REFUNDABLE = ['paid', 'printing', 'shipped', 'delivered', 'reprint'];

function checkBookTransition(command, status) {
  const t = BOOK_TRANSITIONS[command];
  if (!t) throw new Error(`알 수 없는 명령: book ${command}`);
  if (!t.from.includes(status)) {
    throw new Error(`지금 상태(${status})에서는 book ${command}할 수 없어요 — ${t.from.join('·')}에서만 → ${t.to}`);
  }
  return t;
}

/** 책 환불 계획 — 쿠폰 주문은 결제 취소 없이 상태만(toss: false). */
function planBookRefund(order, requestedAmount) {
  if (!BOOK_REFUNDABLE.includes(order.status)) throw new Error(`지금 상태(${order.status})에서는 환불할 수 없어요`);
  if (order.paidBy === 'coupon') {
    if (requestedAmount != null) throw new Error('쿠폰 주문은 결제 금액이 없어 부분 환불을 할 수 없어요');
    return { toss: false, amount: 0, full: true };
  }
  const payment = order.payment || {};
  if (!payment.paymentKey) throw new Error('결제 정보(paymentKey)가 없는 주문이에요');
  const total = payment.totalAmount || (order.amounts && order.amounts.total) || 0;
  const canceled = payment.canceledAmount || 0;
  const remaining = total - canceled;
  if (remaining <= 0) throw new Error('이미 전액 환불된 주문이에요');
  const amount = requestedAmount == null ? remaining : requestedAmount;
  if (!Number.isInteger(amount) || amount <= 0) throw new Error('환불 금액은 1원 이상 정수여야 해요');
  if (amount > remaining) throw new Error(`남은 금액(${remaining}원)보다 많이 환불할 수 없어요`);
  return { toss: true, amount, canceledBefore: canceled, full: canceled + amount === total };
}

/** 쿠폰 코드 글자 — 대문자·숫자, 헷갈리는 0/O/1/I 제외. */
const COUPON_ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const COUPON_RE = /^[2-9A-HJ-NP-Z]{10}$/;

function newCouponCode(random = (n) => crypto.randomInt(n)) {
  let code = '';
  for (let i = 0; i < 10; i++) code += COUPON_ALPHABET[random(COUPON_ALPHABET.length)];
  return code;
}

/** coupon-create 인자 → 쿠폰 문서(코드 제외). --expires YYYY-MM-DD는 그날 끝(서울 시간)까지. */
function couponDocFromArgs({ binding, maxPages, expires, note, includesShipping = true }) {
  if (!['saddle', 'perfect', 'any'].includes(binding)) throw new Error('--binding은 saddle·perfect·any 중 하나');
  const pages = maxPages == null ? null : Number(maxPages);
  if (pages !== null && (!Number.isInteger(pages) || pages < 4)) throw new Error('--max-pages는 4 이상 정수');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(expires || '')) throw new Error('--expires는 YYYY-MM-DD');
  const expiresAt = new Date(`${expires}T23:59:59+09:00`);
  if (Number.isNaN(expiresAt.getTime())) throw new Error('--expires 날짜가 이상해요');
  return { type: 'free_book', binding, maxPages: pages, includesShipping, expiresAt, note: note || '' };
}

function maskName(name) {
  const chars = Array.from(String(name || ''));
  if (chars.length <= 1) return chars.length ? '*' : '';
  if (chars.length === 2) return `${chars[0]}*`;
  return chars[0] + '*'.repeat(chars.length - 2) + chars[chars.length - 1];
}

/** book list 한 줄 — 받는 분 이름은 가운데를 가린다(주소 전체는 book show에서만). */
function bookListLine(order) {
  const when = order.createdAt instanceof Date ? order.createdAt.toISOString().slice(0, 16).replace('T', ' ') : '-';
  const kind = order.binding === 'saddle' ? '중철' : '무선';
  const total = order.amounts ? order.amounts.total : 0;
  const name = maskName(order.shipping && order.shipping.name);
  const review = order.needsReview ? '  [확인 필요]' : '';
  return `${order.id}  ${when}  ${kind} ${order.pageCount}쪽×${order.copies || 1}  ${String(total).padStart(7)}원  ${String(order.status).padEnd(14)}  ${name}${review}`;
}

module.exports = {
  BOOK_TRANSITIONS,
  BOOK_REFUNDABLE,
  checkBookTransition,
  planBookRefund,
  COUPON_ALPHABET,
  COUPON_RE,
  newCouponCode,
  couponDocFromArgs,
  bookListLine,
};
