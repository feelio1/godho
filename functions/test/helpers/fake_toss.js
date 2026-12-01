'use strict';
const { TossApiError, TossNetworkError } = require('../../src/toss');

/** 가짜 토스 — 호출을 기록하고, 정해 둔 결과를 차례로 돌려준다. */
function fakeToss({ payments = {}, confirmPlan = [], cancelPlan = [] } = {}) {
  const calls = [];
  function next(plan, fallback) {
    const step = plan.length ? plan.shift() : fallback;
    if (step === 'network') throw new TossNetworkError('net');
    if (step && step.error) throw new TossApiError(step.status || 400, step.error, 'x');
    return step;
  }
  return {
    calls,
    payments,
    async confirm(args) {
      calls.push({ op: 'confirm', args, idempotencyKey: `confirm-${args.orderId}` });
      const p = next(confirmPlan, { paymentKey: args.paymentKey, orderId: args.orderId, totalAmount: args.amount, status: 'DONE', method: '카드', approvedAt: '2026-12-01T10:00:00+09:00', receipt: { url: 'https://receipt/x' } });
      if (p && p.paymentKey) payments[p.paymentKey] = p;
      return p;
    },
    async getPayment(key) {
      calls.push({ op: 'get', key });
      if (!payments[key]) throw new TossApiError(404, 'NOT_FOUND_PAYMENT');
      return payments[key];
    },
    async getPaymentByOrderId(orderId) {
      calls.push({ op: 'getByOrder', orderId });
      const p = Object.values(payments).find((x) => x.orderId === orderId);
      if (!p) throw new TossApiError(404, 'NOT_FOUND_PAYMENT');
      return p;
    },
    async cancel(key, body, idempotencyKey) {
      calls.push({ op: 'cancel', key, body, idempotencyKey });
      const p = next(cancelPlan, { ...payments[key], status: 'CANCELED', balanceAmount: 0, cancels: [{ canceledAt: '2026-12-02T10:00:00+09:00' }] });
      if (p && p.paymentKey) payments[key] = p;
      return p;
    },
  };
}

module.exports = { fakeToss };
