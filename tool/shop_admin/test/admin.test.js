'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { checkTransition, planRefund, refundIdempotencyKey, maskName, listLine } = require('../lib');

test('상태는 정해진 순서로만 — 건너뛰기 금지', () => {
  assert.equal(checkTransition('prepare', 'paid'), 'preparing');
  assert.equal(checkTransition('ship', 'preparing'), 'shipped');
  assert.equal(checkTransition('deliver', 'shipped'), 'delivered');
  assert.throws(() => checkTransition('ship', 'pendingPayment'));
  assert.throws(() => checkTransition('ship', 'paid'));
  assert.throws(() => checkTransition('deliver', 'preparing'));
  assert.throws(() => checkTransition('prepare', 'cancelled'));
  assert.throws(() => checkTransition('nope', 'paid'));
});

test('환불 계획 — 전액·부분·누적·초과 거부', () => {
  const order = { status: 'delivered', grandTotal: 30000, payment: { paymentKey: 'pk', totalAmount: 30000 } };
  assert.deepEqual(planRefund(order), { amount: 30000, total: 30000, canceledAfter: 30000, full: true });
  assert.deepEqual(planRefund(order, 10000), { amount: 10000, total: 30000, canceledAfter: 10000, full: false });
  const partly = { ...order, payment: { ...order.payment, canceledAmount: 10000 } };
  assert.equal(planRefund(partly).amount, 20000);
  assert.throws(() => planRefund(partly, 25000));
  assert.throws(() => planRefund({ ...order, status: 'pendingPayment' }));
  assert.throws(() => planRefund({ ...order, payment: {} }));
  assert.throws(() => planRefund({ ...order, payment: { paymentKey: 'pk', totalAmount: 30000, canceledAmount: 30000 } }));
  assert.equal(refundIdempotencyKey('o1', 10000, 5000), 'refund-o1-10000-5000');
});

test('목록 한 줄은 받는 분 이름 가운데를 가린다', () => {
  assert.equal(maskName('김구름'), '김*름');
  const line = listLine({ id: 'o1', createdAt: new Date('2026-12-01T01:02:00Z'), grandTotal: 15000, status: 'paid', shippingAddress: { name: '김구름', phone: '010', address1: '서울' } });
  assert.ok(line.includes('김*름'));
  assert.ok(!line.includes('김구름'));
  assert.ok(!line.includes('서울'));
});
