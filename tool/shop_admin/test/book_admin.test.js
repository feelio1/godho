'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const b = require('../book_lib');

test('책 상태는 정해진 순서로만', () => {
  assert.equal(b.checkBookTransition('printing', 'paid').to, 'printing');
  assert.equal(b.checkBookTransition('ship', 'printing').to, 'shipped');
  assert.equal(b.checkBookTransition('ship', 'reprint').to, 'shipped');
  assert.equal(b.checkBookTransition('deliver', 'shipped').to, 'delivered');
  assert.equal(b.checkBookTransition('reprint', 'delivered').to, 'reprint');
  for (const [cmd, from] of [['printing', 'pendingPayment'], ['printing', 'awaitingFile'], ['ship', 'paid'], ['deliver', 'printing'], ['reprint', 'paid'], ['nope', 'paid']]) {
    assert.throws(() => b.checkBookTransition(cmd, from), undefined, `${cmd} from ${from}`);
  }
});

test('책 환불 계획 — 토스 전액·부분, 쿠폰 주문은 결제 취소 없이', () => {
  const order = { status: 'delivered', paidBy: 'toss', amounts: { total: 30000 }, payment: { paymentKey: 'pk', totalAmount: 30000 } };
  assert.deepEqual(b.planBookRefund(order), { toss: true, amount: 30000, canceledBefore: 0, full: true });
  assert.equal(b.planBookRefund(order, 10000).full, false);
  assert.throws(() => b.planBookRefund(order, 40000));
  assert.throws(() => b.planBookRefund({ ...order, status: 'pendingPayment' }));
  assert.deepEqual(b.planBookRefund({ status: 'paid', paidBy: 'coupon' }), { toss: false, amount: 0, full: true });
  assert.throws(() => b.planBookRefund({ status: 'paid', paidBy: 'coupon' }, 1000));
});

test('coupon-create 코드 형식: 대문자·숫자 10자리, 0/O/1/I 없음', () => {
  for (let i = 0; i < 300; i++) {
    const code = b.newCouponCode();
    assert.match(code, b.COUPON_RE);
    assert.ok(!/[01OI]/.test(code), code);
  }
  assert.equal(b.COUPON_ALPHABET.length, 32);
  assert.ok(!/[01OI]/.test(b.COUPON_ALPHABET));
});

test('coupon-create 인자 → 문서(만료는 그날 끝 서울 시간)', () => {
  const doc = b.couponDocFromArgs({ binding: 'saddle', maxPages: '64', expires: '2027-03-31', note: '이벤트 1주' });
  assert.equal(doc.type, 'free_book');
  assert.equal(doc.maxPages, 64);
  assert.equal(doc.includesShipping, true);
  assert.equal(doc.expiresAt.toISOString(), '2027-03-31T14:59:59.000Z');
  assert.throws(() => b.couponDocFromArgs({ binding: 'hard', expires: '2027-03-31' }));
  assert.throws(() => b.couponDocFromArgs({ binding: 'any', expires: '2027/03/31' }));
  assert.throws(() => b.couponDocFromArgs({ binding: 'any', maxPages: 'x', expires: '2027-03-31' }));
});

test('book list 한 줄은 이름 가운데 가림, 주소 없음', () => {
  const line = b.bookListLine({ id: 'book_1', createdAt: new Date('2026-12-10T00:00:00Z'), binding: 'saddle', pageCount: 40, copies: 2, amounts: { total: 23100 }, status: 'paid', shipping: { name: '김구름', address1: '서울 마포구' } });
  assert.ok(line.includes('김*름'));
  assert.ok(line.includes('중철 40쪽×2'));
  assert.ok(!line.includes('서울'));
});
