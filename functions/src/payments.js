'use strict';

const { ShopError } = require('./errors');
const { TossApiError, TossNetworkError } = require('./toss');

/** 결제 뒤 진행 중으로 보는 상태(취소·환불 웹훅이 반영될 수 있는 상태). */
const AFTER_PAYMENT = ['paid', 'preparing', 'shipped', 'delivered', 'cancelRequested', 'cancelled', 'refunded', 'returnRequested', 'returned'];
const PENDING_EXPIRE_MS = 24 * 60 * 60 * 1000;

function str(v, max = 200) {
  return typeof v === 'string' && v.trim().length > 0 && v.length <= max ? v.trim() : null;
}

function toDate(v) {
  const d = v ? new Date(v) : null;
  return d && !Number.isNaN(d.getTime()) ? d : null;
}

/** 저장할 결제 필드만 — 응답 원문은 저장하지 않는다. */
function paymentFields(p) {
  return {
    provider: 'tosspayments',
    paymentKey: p.paymentKey,
    method: p.method || null,
    approvedAt: toDate(p.approvedAt),
    receiptUrl: (p.receipt && p.receipt.url) || null,
    totalAmount: p.totalAmount,
  };
}

function paidPatch(p) {
  return { status: 'paid', paidAt: toDate(p.approvedAt) || new Date(), payment: paymentFields(p) };
}

function resultOf(orderId, order, p) {
  return {
    orderId,
    status: 'paid',
    amount: p ? p.totalAmount : order.grandTotal,
    method: p ? p.method || null : (order.payment && order.payment.method) || null,
    receiptUrl: p ? (p.receipt && p.receipt.url) || null : (order.payment && order.payment.receiptUrl) || null,
  };
}

async function loadOwnOrder(store, uid, orderId) {
  if (!uid) throw new ShopError('unauthenticated', 'login-required');
  if (!orderId) throw new ShopError('invalid-argument', 'order-id');
  const order = await store.getOrder(orderId);
  if (!order) throw new ShopError('not-found', 'order-not-found');
  if (order.uid !== uid) throw new ShopError('permission-denied', 'not-owner');
  return order;
}

/**
 * 결제 승인(8차 T-4). 주인·상태·금액이 하나라도 틀리면 토스 API를 부르지 않는다.
 * 승인은 Idempotency-Key "confirm-{orderId}"로 — 재시도해도 두 번 승인되지 않는다.
 * 응답을 못 받으면 같은 키로 1회 재시도, 그래도 모르면 결제 조회로 판단한다.
 */
async function confirmShopPayment({ uid, data }, { store, toss }) {
  const paymentKey = str(data && data.paymentKey);
  const orderId = str(data && data.orderId, 64);
  const amount = data && data.amount;
  if (!paymentKey || !Number.isInteger(amount)) throw new ShopError('invalid-argument', 'payment-args');
  const order = await loadOwnOrder(store, uid, orderId);

  if (order.status === 'paid' && order.payment && order.payment.paymentKey === paymentKey) {
    return resultOf(orderId, order, null); // 이미 승인됨(웹훅이 먼저 맞췄거나 재호출)
  }
  if (order.status !== 'pendingPayment') throw new ShopError('failed-precondition', 'order-status');
  if (amount !== order.grandTotal) throw new ShopError('failed-precondition', 'amount-mismatch');

  let payment;
  try {
    payment = await confirmWithRetry(toss, { paymentKey, orderId, amount });
  } catch (e) {
    if (e instanceof TossApiError) {
      throw new ShopError('aborted', e.code, 'toss confirm error', { tossCode: e.code });
    }
    throw new ShopError('unavailable', 'unknown-result');
  }

  if (payment.orderId !== orderId || payment.totalAmount !== order.grandTotal) {
    await store.updateOrderIf(orderId, ['pendingPayment'], { needsReview: true });
    throw new ShopError('failed-precondition', 'amount-mismatch');
  }
  if (payment.status === 'WAITING_FOR_DEPOSIT') {
    // 가상계좌는 쓰지 않는다 — 혹시 와도 승인 처리하지 않고 입금 대기로만 알린다.
    return { orderId, status: 'waitingForDeposit', amount: payment.totalAmount, method: payment.method || null, receiptUrl: null };
  }
  if (payment.status !== 'DONE') throw new ShopError('aborted', `payment-${String(payment.status).toLowerCase()}`);

  const update = await store.updateOrderIf(orderId, ['pendingPayment', 'expired'], paidPatch(payment));
  if (!update.ok && !(update.order && update.order.status === 'paid')) {
    await store.updateOrderIf(orderId, AFTER_PAYMENT.concat(['pendingPayment', 'expired']), { needsReview: true });
  }
  return resultOf(orderId, order, payment);
}

async function confirmWithRetry(toss, args, idempotencyKey) {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      return await (idempotencyKey ? toss.confirm(args, idempotencyKey) : toss.confirm(args));
    } catch (e) {
      if (e instanceof TossApiError && e.code === 'ALREADY_PROCESSED_PAYMENT') return toss.getPayment(args.paymentKey);
      if (!(e instanceof TossNetworkError)) throw e;
    }
  }
  return toss.getPayment(args.paymentKey); // 그래도 모르면 조회로 판단
}

/**
 * 웹훅(8차 T-5) — 본문을 믿지 않는다. 받은 paymentKey(없으면 orderId)로 결제를
 * 다시 조회해 그 결과로만 주문을 맞춘다. 같은 이벤트가 여러 번 와도 결과가 같다.
 * 돌려주는 값은 로그용 요약.
 */
async function handleTossWebhook(body, { store, toss, bookHandler }) {
  if (!body || body.eventType !== 'PAYMENT_STATUS_CHANGED' || !body.data) return { ignored: 'event' };
  const paymentKey = str(body.data.paymentKey);
  const orderIdHint = str(body.data.orderId, 64);
  if (!paymentKey && !orderIdHint) return { ignored: 'no-key' };

  const payment = paymentKey ? await toss.getPayment(paymentKey) : await toss.getPaymentByOrderId(orderIdHint);
  // 그림일기 책 주문(9차, 주문 id가 book_으로 시작)은 book_orders에서 맞춘다.
  if (String(payment.orderId || '').startsWith('book_')) {
    return bookHandler ? bookHandler(payment) : { ignored: 'book' };
  }
  const orderId = payment.orderId;
  const order = orderId ? await store.getOrder(orderId) : null;
  if (!order) return { ignored: 'no-order' };
  if (order.payment && order.payment.paymentKey && order.payment.paymentKey !== payment.paymentKey) {
    await store.updateOrderIf(orderId, [order.status], { needsReview: true });
    return { orderId, result: 'payment-key-mismatch' };
  }

  if (payment.status === 'DONE') {
    const r = await store.updateOrderIf(orderId, ['pendingPayment', 'expired'], (o) =>
      payment.totalAmount === o.grandTotal ? paidPatch(payment) : { needsReview: true },
    );
    return { orderId, result: r.ok ? 'paid-synced' : 'unchanged' };
  }

  if (payment.status === 'CANCELED' || payment.status === 'PARTIAL_CANCELED') {
    const canceledAmount = (payment.totalAmount || 0) - (payment.balanceAmount || 0);
    const full = payment.status === 'CANCELED' || payment.balanceAmount === 0;
    const lastCancel = (payment.cancels || []).slice(-1)[0];
    const r = await store.updateOrderIf(orderId, AFTER_PAYMENT, (o) => {
      const patch = { payment: { canceledAmount } };
      if (lastCancel && lastCancel.canceledAt) patch.payment.canceledAt = toDate(lastCancel.canceledAt);
      if (full && o.status !== 'refunded' && o.status !== 'cancelled') patch.status = 'cancelled';
      return patch;
    });
    return { orderId, result: r.ok ? 'cancel-synced' : 'unchanged' };
  }
  return { orderId, result: `ignored-${payment.status}` };
}

/**
 * 고객 주문 취소(8차 T-6) — 결제 완료(`paid`, 아직 준비 전)만. 전액 취소,
 * Idempotency-Key "cancel-{orderId}".
 */
async function cancelShopOrder({ uid, data }, { store, toss }) {
  const order = await loadOwnOrder(store, uid, str(data && data.orderId, 64));
  if (order.status !== 'paid') throw new ShopError('failed-precondition', 'order-status');
  const paymentKey = order.payment && order.payment.paymentKey;
  if (!paymentKey) throw new ShopError('failed-precondition', 'no-payment');
  const cancelReason = str(data && data.reason) || '고객 요청';

  let payment;
  try {
    payment = await cancelWithRetry(toss, paymentKey, cancelReason, `cancel-${order.id}`);
  } catch (e) {
    if (e instanceof TossApiError) throw new ShopError('aborted', e.code, 'toss cancel error', { tossCode: e.code });
    throw new ShopError('unavailable', 'unknown-result');
  }
  if (payment.status !== 'CANCELED') throw new ShopError('aborted', `payment-${String(payment.status).toLowerCase()}`);

  const lastCancel = (payment.cancels || []).slice(-1)[0];
  const patch = {
    status: 'cancelled',
    cancelReason,
    payment: {
      canceledAt: toDate(lastCancel && lastCancel.canceledAt) || new Date(),
      canceledAmount: payment.totalAmount - (payment.balanceAmount || 0),
    },
  };
  const r = await store.updateOrderIf(order.id, ['paid'], patch);
  if (!r.ok) {
    // 토스는 취소됐는데 그사이 운영자가 상태를 바꿨다 — 상태는 두고 운영자 확인 표시.
    const { status: _ignored, ...rest } = patch;
    await store.updateOrderIf(order.id, AFTER_PAYMENT, { ...rest, needsReview: true });
  }
  return { orderId: order.id, status: 'cancelled' };
}

async function cancelWithRetry(toss, paymentKey, cancelReason, key) {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      return await toss.cancel(paymentKey, { cancelReason }, key);
    } catch (e) {
      if (e instanceof TossApiError && e.code === 'ALREADY_CANCELED_PAYMENT') return toss.getPayment(paymentKey);
      if (!(e instanceof TossNetworkError)) throw e;
    }
  }
  return toss.getPayment(paymentKey);
}

/**
 * 준비 시작 이후(preparing·shipped·delivered) 취소·반품 문의 — 돈은 운영자가
 * 확인 후 관리 도구로 돌려준다. 상태만 cancelRequested로 표시한다.
 */
async function requestOrderCancel({ uid, data }, { store, now = () => new Date() }) {
  const order = await loadOwnOrder(store, uid, str(data && data.orderId, 64));
  if (order.status === 'paid') throw new ShopError('failed-precondition', 'use-cancel');
  const allowed = ['preparing', 'shipped', 'delivered'];
  if (!allowed.includes(order.status)) throw new ShopError('failed-precondition', 'order-status');
  const r = await store.updateOrderIf(order.id, allowed, (o) => ({
    status: 'cancelRequested',
    cancelRequest: { reason: str(data && data.reason) || '', requestedAt: now(), previousStatus: o.status },
  }));
  if (!r.ok) throw new ShopError('failed-precondition', 'order-status');
  return { orderId: order.id, status: 'cancelRequested' };
}

/** 24시간 지난 결제 대기 주문을 expired로(매일 1회). */
async function expirePendingOrders({ store, now = () => new Date() }) {
  const cutoff = new Date(now().getTime() - PENDING_EXPIRE_MS);
  const ids = await store.findOrderIdsByStatusBefore('pendingPayment', cutoff);
  let expired = 0;
  for (const id of ids) {
    const r = await store.updateOrderIf(id, ['pendingPayment'], { status: 'expired', expiredAt: now() });
    if (r.ok) expired++;
  }
  return { expired };
}

module.exports = {
  confirmWithRetry,
  cancelWithRetry,
  paymentFields,
  toDate,
  confirmShopPayment,
  handleTossWebhook,
  cancelShopOrder,
  requestOrderCancel,
  expirePendingOrders,
  PENDING_EXPIRE_MS,
};
