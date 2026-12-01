'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { fakeStore } = require('./helpers/fake_store');
const { fakeToss } = require('./helpers/fake_toss');
const p = require('../src/payments');
const { tossClient } = require('../src/toss');

function pendingOrder(extra = {}) {
  return { uid: 'u1', kind: 'shop', status: 'pendingPayment', grandTotal: 15000, items: [], shippingAddress: {}, createdAt: new Date(), ...extra };
}
const args = { paymentKey: 'pk_1', orderId: 'o1', amount: 15000 };

test('confirm: 주인 아님 / 상태 다름 / 금액 다름 → 토스를 부르지 않고 거부', async () => {
  const cases = [
    [{ uid: 'u2' }, args, 'not-owner'],
    [{ status: 'paid' }, args, 'order-status'],
    [{ status: 'cancelled' }, args, 'order-status'],
    [{}, { ...args, amount: 14000 }, 'amount-mismatch'],
  ];
  for (const [over, a, reason] of cases) {
    const store = fakeStore({ orders: { o1: pendingOrder(over) } });
    const toss = fakeToss();
    await assert.rejects(p.confirmShopPayment({ uid: 'u1', data: a }, { store, toss }), (e) => e.reason === reason);
    assert.equal(toss.calls.length, 0, reason);
    assert.equal(store.data.orders.o1.status, over.status || 'pendingPayment');
  }
  await assert.rejects(
    p.confirmShopPayment({ uid: null, data: args }, { store: fakeStore({ orders: { o1: pendingOrder() } }), toss: fakeToss() }),
    (e) => e.code === 'unauthenticated',
  );
});

test('confirm: 맞으면 Idempotency-Key 붙여 승인하고 paid(필요한 필드만 저장)', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder() } });
  const toss = fakeToss();
  const r = await p.confirmShopPayment({ uid: 'u1', data: args }, { store, toss });
  assert.deepEqual(toss.calls.map((c) => c.op), ['confirm']);
  assert.equal(toss.calls[0].idempotencyKey, 'confirm-o1');
  assert.equal(r.status, 'paid');
  assert.equal(r.receiptUrl, 'https://receipt/x');
  const o = store.data.orders.o1;
  assert.equal(o.status, 'paid');
  assert.deepEqual(Object.keys(o.payment).sort(), ['approvedAt', 'method', 'paymentKey', 'provider', 'receiptUrl', 'totalAmount']);
  assert.equal(o.payment.provider, 'tosspayments');
  assert.ok(o.paidAt instanceof Date);
  // 다시 불러도 이미 paid면 토스를 또 부르지 않는다.
  await p.confirmShopPayment({ uid: 'u1', data: args }, { store, toss });
  assert.equal(toss.calls.length, 1);
});

test('confirm: 토스 오류면 pendingPayment 그대로, 코드를 돌려준다', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder() } });
  const toss = fakeToss({ confirmPlan: [{ error: 'REJECT_CARD_COMPANY' }] });
  await assert.rejects(p.confirmShopPayment({ uid: 'u1', data: args }, { store, toss }), (e) => e.code === 'aborted' && e.reason === 'REJECT_CARD_COMPANY');
  assert.equal(store.data.orders.o1.status, 'pendingPayment');
});

test('confirm: 응답을 못 받으면 같은 키로 1회 재시도, 그래도 모르면 조회로 판단', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder() } });
  const toss = fakeToss({ confirmPlan: ['network'] });
  await p.confirmShopPayment({ uid: 'u1', data: args }, { store, toss });
  assert.deepEqual(toss.calls.map((c) => c.op), ['confirm', 'confirm']);
  assert.ok(toss.calls.every((c) => c.idempotencyKey === 'confirm-o1'));
  assert.equal(store.data.orders.o1.status, 'paid');

  const store2 = fakeStore({ orders: { o1: pendingOrder() } });
  const toss2 = fakeToss({
    confirmPlan: ['network', 'network'],
    payments: { pk_1: { paymentKey: 'pk_1', orderId: 'o1', totalAmount: 15000, status: 'DONE', method: '카드' } },
  });
  await p.confirmShopPayment({ uid: 'u1', data: args }, { store: store2, toss: toss2 });
  assert.deepEqual(toss2.calls.map((c) => c.op), ['confirm', 'confirm', 'get']);
  assert.equal(store2.data.orders.o1.status, 'paid');
});

test('confirm: WAITING_FOR_DEPOSIT(가상계좌)는 승인 처리하지 않는다', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder() } });
  const toss = fakeToss({ confirmPlan: [{ paymentKey: 'pk_1', orderId: 'o1', totalAmount: 15000, status: 'WAITING_FOR_DEPOSIT' }] });
  const r = await p.confirmShopPayment({ uid: 'u1', data: args }, { store, toss });
  assert.equal(r.status, 'waitingForDeposit');
  assert.equal(store.data.orders.o1.status, 'pendingPayment');
});

test('웹훅: 본문 금액을 믿지 않고 조회 결과로만, 같은 이벤트 두 번 → 결과 같음', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder() } });
  const toss = fakeToss({ payments: { pk_1: { paymentKey: 'pk_1', orderId: 'o1', totalAmount: 15000, status: 'DONE', method: '카드' } } });
  const body = { eventType: 'PAYMENT_STATUS_CHANGED', data: { paymentKey: 'pk_1', orderId: 'o1', status: 'DONE', totalAmount: 1 } };
  await p.handleTossWebhook(body, { store, toss });
  const once = JSON.stringify({ ...store.data.orders.o1, updatedAt: 0, paidAt: 0 });
  await p.handleTossWebhook(body, { store, toss });
  assert.equal(JSON.stringify({ ...store.data.orders.o1, updatedAt: 0, paidAt: 0 }), once);
  assert.equal(store.data.orders.o1.status, 'paid');
  assert.equal(store.data.orders.o1.payment.totalAmount, 15000);

  // 본문은 DONE이라 해도 조회 결과가 다른 금액이면 paid로 만들지 않고 운영자 확인 표시.
  const store2 = fakeStore({ orders: { o1: pendingOrder() } });
  const toss2 = fakeToss({ payments: { pk_1: { paymentKey: 'pk_1', orderId: 'o1', totalAmount: 9000, status: 'DONE' } } });
  await p.handleTossWebhook({ ...body, data: { ...body.data, totalAmount: 15000 } }, { store: store2, toss: toss2 });
  assert.equal(store2.data.orders.o1.status, 'pendingPayment');
  assert.equal(store2.data.orders.o1.needsReview, true);

  // 본문이 CANCELED라고 해도 조회 결과가 DONE이면 취소하지 않는다.
  const store3 = fakeStore({ orders: { o1: pendingOrder({ status: 'paid', payment: { paymentKey: 'pk_1' } }) } });
  await p.handleTossWebhook({ eventType: 'PAYMENT_STATUS_CHANGED', data: { paymentKey: 'pk_1', status: 'CANCELED' } }, { store: store3, toss });
  assert.equal(store3.data.orders.o1.status, 'paid');
});

test('웹훅: 취소·부분 취소 반영, 다른 이벤트는 무시', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder({ status: 'preparing', payment: { paymentKey: 'pk_1', totalAmount: 15000 } }) } });
  const toss = fakeToss({ payments: { pk_1: { paymentKey: 'pk_1', orderId: 'o1', totalAmount: 15000, balanceAmount: 5000, status: 'PARTIAL_CANCELED' } } });
  await p.handleTossWebhook({ eventType: 'PAYMENT_STATUS_CHANGED', data: { paymentKey: 'pk_1' } }, { store, toss });
  assert.equal(store.data.orders.o1.status, 'preparing');
  assert.equal(store.data.orders.o1.payment.canceledAmount, 10000);
  toss.payments.pk_1 = { ...toss.payments.pk_1, balanceAmount: 0, status: 'CANCELED' };
  await p.handleTossWebhook({ eventType: 'PAYMENT_STATUS_CHANGED', data: { paymentKey: 'pk_1' } }, { store, toss });
  assert.equal(store.data.orders.o1.status, 'cancelled');
  assert.equal(store.data.orders.o1.payment.canceledAmount, 15000);
  assert.deepEqual(await p.handleTossWebhook({ eventType: 'DEPOSIT_CALLBACK', data: {} }, { store, toss }), { ignored: 'event' });
});

test('취소: paid만 가능, 토스 취소(Idempotency-Key) 성공 시 cancelled', async () => {
  for (const status of ['pendingPayment', 'preparing', 'shipped', 'cancelled']) {
    const store = fakeStore({ orders: { o1: pendingOrder({ status, payment: { paymentKey: 'pk_1' } }) } });
    const toss = fakeToss();
    await assert.rejects(p.cancelShopOrder({ uid: 'u1', data: { orderId: 'o1' } }, { store, toss }), (e) => e.reason === 'order-status');
    assert.equal(toss.calls.length, 0);
  }
  const store = fakeStore({ orders: { o1: pendingOrder({ status: 'paid', payment: { paymentKey: 'pk_1', totalAmount: 15000 } }) } });
  const toss = fakeToss({ payments: { pk_1: { paymentKey: 'pk_1', orderId: 'o1', totalAmount: 15000, status: 'DONE' } } });
  await assert.rejects(p.cancelShopOrder({ uid: 'u2', data: { orderId: 'o1' } }, { store, toss }), (e) => e.reason === 'not-owner');
  const r = await p.cancelShopOrder({ uid: 'u1', data: { orderId: 'o1', reason: '단순 변심' } }, { store, toss });
  assert.equal(r.status, 'cancelled');
  assert.equal(toss.calls[0].idempotencyKey, 'cancel-o1');
  assert.deepEqual(toss.calls[0].body, { cancelReason: '단순 변심' });
  const o = store.data.orders.o1;
  assert.equal(o.status, 'cancelled');
  assert.equal(o.payment.canceledAmount, 15000);
  assert.ok(o.payment.canceledAt instanceof Date);
  assert.equal(o.payment.paymentKey, 'pk_1'); // 다른 결제 필드는 지우지 않는다
});

test('취소 문의: preparing 이후만 cancelRequested, paid는 바로 취소로 안내', async () => {
  const store = fakeStore({ orders: { o1: pendingOrder({ status: 'shipped' }), o2: pendingOrder({ status: 'paid' }) } });
  const r = await p.requestOrderCancel({ uid: 'u1', data: { orderId: 'o1', reason: '반품' } }, { store });
  assert.equal(r.status, 'cancelRequested');
  assert.equal(store.data.orders.o1.cancelRequest.previousStatus, 'shipped');
  await assert.rejects(p.requestOrderCancel({ uid: 'u1', data: { orderId: 'o2' } }, { store }), (e) => e.reason === 'use-cancel');
});

test('만료: 24시간 지난 pendingPayment만 expired', async () => {
  const now = new Date('2026-12-02T00:00:00Z');
  const store = fakeStore({
    orders: {
      old: pendingOrder(),
      fresh: pendingOrder(),
      paid: pendingOrder({ status: 'paid' }),
    },
  });
  store.data.orders.old.createdAt = new Date('2026-11-30T00:00:00Z');
  store.data.orders.fresh.createdAt = new Date('2026-12-01T12:00:00Z');
  store.data.orders.paid.createdAt = new Date('2026-11-01T00:00:00Z');
  const r = await p.expirePendingOrders({ store, now: () => now });
  assert.equal(r.expired, 1);
  assert.equal(store.data.orders.old.status, 'expired');
  assert.equal(store.data.orders.fresh.status, 'pendingPayment');
  assert.equal(store.data.orders.paid.status, 'paid');
});

test('토스 클라이언트: Basic 인증·Idempotency-Key·경로', async () => {
  const seen = [];
  const client = tossClient({
    secretKey: 'test_gsk_abc',
    fetchImpl: async (url, init) => {
      seen.push({ url, init });
      return { ok: true, json: async () => ({ status: 'DONE' }) };
    },
  });
  await client.confirm({ paymentKey: 'pk', orderId: 'o1', amount: 100 });
  await client.cancel('pk/1', { cancelReason: 'r' }, 'cancel-o1');
  assert.equal(seen[0].url, 'https://api.tosspayments.com/v1/payments/confirm');
  assert.equal(seen[0].init.headers.Authorization, 'Basic ' + Buffer.from('test_gsk_abc:').toString('base64'));
  assert.equal(seen[0].init.headers['Idempotency-Key'], 'confirm-o1');
  assert.equal(seen[1].url, 'https://api.tosspayments.com/v1/payments/pk%2F1/cancel');
  assert.equal(seen[1].init.headers['Idempotency-Key'], 'cancel-o1');
});
