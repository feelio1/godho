'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { PDFDocument } = require('pdf-lib');
const fixture = require('./fixtures/book_pricing_cases.json');
const { fakeBookStore, fakeFiles } = require('./helpers/fake_book_store');
const { fakeToss } = require('./helpers/fake_toss');
const b = require('../src/book_orders');

const NOW = new Date('2026-12-10T03:00:00Z');
const now = () => NOW;
const open = { book: { enabled: true, orderEnabled: true }, book_pricing: fixture.pricing };
const shipping = { name: '김구름', phone: '010-1234-5678', zip: '04001', address1: '서울 마포구 월드컵로 1', address2: '', memo: '' };
const order = (over = {}) => ({
  petId: 'account:p1', petName: '구름이', binding: 'saddle', pageCount: 40, copies: 1, shipping,
  diaryRange: { from: '2026-09-01', to: '2026-11-30' }, contentHash: 'h1', ...over,
});
const coupon = (over = {}) => ({ type: 'free_book', binding: 'saddle', maxPages: 64, includesShipping: true, expiresAt: new Date('2027-03-31T00:00:00Z'), note: '이벤트', ...over });

async function pdf(pages) {
  const doc = await PDFDocument.create();
  for (let i = 0; i < pages; i++) doc.addPage([437, 612]);
  return Buffer.from(await doc.save());
}

test('스위치: book.enabled·orderEnabled·가격표 중 하나라도 없으면 order-closed', async () => {
  const cases = [
    {},
    { book: { enabled: true }, book_pricing: fixture.pricing },
    { book: { enabled: true, orderEnabled: 'true' }, book_pricing: fixture.pricing },
    { book: { enabled: false, orderEnabled: true }, book_pricing: fixture.pricing },
    { book: { enabled: true, orderEnabled: true } },
    { book: { enabled: true, orderEnabled: true }, book_pricing: { ...fixture.pricing, currency: 'USD' } },
  ];
  for (const config of cases) {
    const store = fakeBookStore({ config });
    await assert.rejects(b.createBookOrder({ uid: 'u1', data: order() }, { store, now }), (e) => e.reason === 'order-closed');
    await assert.rejects(b.quoteBookOrder({ uid: 'u1', data: order() }, { store, now }), (e) => e.reason === 'order-closed');
  }
});

test('quote: 서버 가격표로 계산, 문서를 만들지 않는다', async () => {
  const store = fakeBookStore({ config: open });
  const q = await b.quoteBookOrder({ uid: 'u1', data: { binding: 'saddle', pageCount: 64, copies: 3, zip: '63100' } }, { store, now });
  assert.deepEqual(q.amounts, { book: 24000, extraCopies: 16000, shipping: 3100, remote: 2700, coupon: 0, total: 45800 });
  assert.equal(Object.keys(store.data.orders).length, 0);
  await assert.rejects(b.quoteBookOrder({ uid: null, data: {} }, { store, now }), (e) => e.code === 'unauthenticated');
});

test('create: 쪽수 규칙·수량·배송지 확인, 앱 금액은 받지 않고 awaitingFile + 업로드 경로', async () => {
  const store = fakeBookStore({ config: open });
  for (const [over, reason] of [
    [{ pageCount: 42 }, 'page-count'],
    [{ pageCount: 68 }, 'page-count'],
    [{ binding: 'perfect', pageCount: 41 }, 'page-count'],
    [{ binding: 'perfect', pageCount: 122 }, 'page-count'],
    [{ binding: 'perfect', copies: 2 }, 'copies'],
    [{ copies: 6 }, 'copies'],
    [{ shipping: { ...shipping, zip: '123' } }, 'address-zip'],
    [{ contentHash: '' }, 'order-args'],
  ]) {
    await assert.rejects(b.createBookOrder({ uid: 'u1', data: order(over) }, { store, now }), (e) => e.reason === reason, reason);
  }
  assert.equal(Object.keys(store.data.orders).length, 0);
  const r = await b.createBookOrder({ uid: 'u1', data: order({ amount: 1, amounts: { total: 1 } }) }, { store, now });
  assert.equal(r.total, 23100);
  assert.ok(r.orderId.startsWith('book_'));
  assert.equal(r.uploadPath, `book_print/u1/${r.orderId}/`);
  assert.equal(r.needsCover, false);
  const o = store.data.orders[r.orderId];
  assert.equal(o.status, 'awaitingFile');
  assert.equal(o.printer, 'booktory');
  assert.equal(o.amounts.total, 23100);
  assert.equal(o.orderName, '그림일기 공책 (중철 40쪽)');
  const perfect = await b.createBookOrder({ uid: 'u1', data: order({ binding: 'perfect' }) }, { store, now });
  assert.equal(perfect.needsCover, true);
  assert.equal(store.data.orders[perfect.orderId].printer, 'wowpress');
});

test('쿠폰: 없음·사용됨·만료·제본 불일치·쪽수 초과·형식', async () => {
  const store = fakeBookStore({
    config: open,
    coupons: {
      USEDCD2345: coupon({ usedBy: 'x', orderId: 'book_other' }),
      EXPRD23456: coupon({ expiresAt: new Date('2026-12-01T00:00:00Z') }),
      SADDLE2345: coupon({ binding: 'saddle' }),
      SMALL45678: coupon({ binding: 'any', maxPages: 40 }),
    },
  });
  for (const [code, over, reason] of [
    ['NOPE234567', {}, 'coupon-not-found'],
    ['bad-0', {}, 'coupon-not-found'],
    ['USEDCD2345', {}, 'coupon-used'],
    ['EXPRD23456', {}, 'coupon-expired'],
    ['SADDLE2345', { binding: 'perfect' }, 'coupon-binding'],
    ['SMALL45678', { pageCount: 44 }, 'coupon-pages'],
  ]) {
    await assert.rejects(b.createBookOrder({ uid: 'u1', data: order({ ...over, couponCode: code }) }, { store, now }), (e) => e.reason === reason, code);
    const q = await b.quoteBookOrder({ uid: 'u1', data: { binding: over.binding || 'saddle', pageCount: over.pageCount || 40, couponCode: code } }, { store, now });
    assert.equal(q.couponApplied, false);
    assert.equal(q.couponReason, reason, code);
  }
});

test('쿠폰 동시 사용 경쟁 — 같은 쿠폰으로 두 주문을 동시에 만들면 하나만 된다', async () => {
  const store = fakeBookStore({ config: open, coupons: { FREEBK2345: coupon() } });
  const results = await Promise.allSettled([
    b.createBookOrder({ uid: 'u1', data: order({ couponCode: 'freebk2345' }) }, { store, now }),
    b.createBookOrder({ uid: 'u2', data: order({ couponCode: 'FREEBK2345' }) }, { store, now }),
  ]);
  assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1);
  const rejected = results.find((r) => r.status === 'rejected');
  assert.equal(rejected.reason.reason, 'coupon-reserved');
});

test('업로드 확인: PDF 쪽수가 다르면 거부(awaitingFile 그대로), 무선은 cover.pdf 필요', async () => {
  const store = fakeBookStore({ config: open });
  const r = await b.createBookOrder({ uid: 'u1', data: order({ binding: 'perfect' }) }, { store, now });
  const files = fakeFiles();
  await assert.rejects(b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now }), (e) => e.reason === 'file-missing');
  files.map.set(`${r.uploadPath}interior.pdf`, await pdf(38));
  await assert.rejects(b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now }), (e) => e.reason === 'file-page-count');
  files.map.set(`${r.uploadPath}interior.pdf`, await pdf(40));
  await assert.rejects(b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now }), (e) => e.reason === 'file-missing');
  files.map.set(`${r.uploadPath}interior.pdf`, Buffer.from('not a pdf'));
  files.map.set(`${r.uploadPath}cover.pdf`, await pdf(1));
  await assert.rejects(b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now }), (e) => e.reason === 'file-page-count');
  assert.equal(store.data.orders[r.orderId].status, 'awaitingFile');
  files.map.set(`${r.uploadPath}interior.pdf`, await pdf(40));
  await assert.rejects(b.markBookFileUploaded({ uid: 'u2', data: { orderId: r.orderId } }, { store, files, now }), (e) => e.reason === 'not-owner');
  const ok = await b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now });
  assert.equal(ok.status, 'pendingPayment');
  assert.equal(ok.amount, 33100);
  assert.equal(store.data.orders[r.orderId].files.interiorPages, 40);
});

test('0원 주문(쿠폰): 토스를 부르지 않고 쿠폰 사용 확정 + paid(paidBy coupon)', async () => {
  const store = fakeBookStore({ config: open, coupons: { FREEBK2345: coupon() } });
  const r = await b.createBookOrder({ uid: 'u1', data: order({ couponCode: 'FREEBK2345' }) }, { store, now });
  assert.equal(r.total, 0);
  assert.equal(store.data.coupons.FREEBK2345.reservedBy, r.orderId);
  const files = fakeFiles({ [`${r.uploadPath}interior.pdf`]: await pdf(40) });
  const toss = fakeToss();
  const done = await b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now });
  assert.equal(done.status, 'paid');
  assert.equal(toss.calls.length, 0);
  assert.equal(store.data.orders[r.orderId].paidBy, 'coupon');
  assert.equal(store.data.coupons.FREEBK2345.usedBy, 'u1');
  assert.equal(store.data.coupons.FREEBK2345.orderId, r.orderId);
  // 취소하면 결제 취소 없이 cancelled + 쿠폰을 다시 쓸 수 있게.
  const c = await b.cancelBookOrder({ uid: 'u1', data: { orderId: r.orderId } }, { store, toss, now });
  assert.equal(c.status, 'cancelled');
  assert.equal(toss.calls.length, 0);
  assert.equal(store.data.coupons.FREEBK2345.usedBy, undefined);
});

async function pendingOrder(store, over = {}) {
  const r = await b.createBookOrder({ uid: 'u1', data: order(over) }, { store, now });
  const files = fakeFiles({ [`${r.uploadPath}interior.pdf`]: await pdf(over.pageCount || 40) });
  await b.markBookFileUploaded({ uid: 'u1', data: { orderId: r.orderId } }, { store, files, now });
  return { ...r, files };
}

test('confirm: 주인·상태·금액이 틀리면 토스를 부르지 않음, 맞으면 confirm-book-{id}로 승인 → paid', async () => {
  const store = fakeBookStore({ config: open });
  const { orderId } = await pendingOrder(store);
  for (const [uid, amount, reason] of [['u2', 23100, 'not-owner'], ['u1', 23000, 'amount-mismatch']]) {
    const toss = fakeToss();
    await assert.rejects(b.confirmBookPayment({ uid, data: { orderId, paymentKey: 'pk', amount } }, { store, toss, now }), (e) => e.reason === reason);
    assert.equal(toss.calls.length, 0);
  }
  const toss = fakeToss();
  const r = await b.confirmBookPayment({ uid: 'u1', data: { orderId, paymentKey: 'pk', amount: 23100 } }, { store, toss, now });
  assert.equal(r.status, 'paid');
  assert.equal(toss.calls[0].op, 'confirm');
  assert.equal(store.data.orders[orderId].paidBy, 'toss');
  assert.equal(store.data.orders[orderId].payment.paymentKey, 'pk');
  assert.deepEqual(store.data.orders[orderId].statusHistory.map((h) => h.status), ['awaitingFile', 'pendingPayment', 'paid']);
  // 상태가 paid가 아니면 다시 부르지 않는다(이미 paid면 그대로 돌려줌).
  const toss2 = fakeToss();
  await b.confirmBookPayment({ uid: 'u1', data: { orderId, paymentKey: 'pk', amount: 23100 } }, { store, toss: toss2, now });
  assert.equal(toss2.calls.length, 0);
});

test('confirm 멱등 키는 confirm-book-{orderId}, cancel은 paid만·cancel-book-{orderId}', async () => {
  const store = fakeBookStore({ config: open });
  const { orderId } = await pendingOrder(store);
  const seen = [];
  const toss = fakeToss();
  const origConfirm = toss.confirm;
  toss.confirm = async (args, key) => { seen.push(key); return origConfirm(args); };
  await b.confirmBookPayment({ uid: 'u1', data: { orderId, paymentKey: 'pk', amount: 23100 } }, { store, toss, now });
  assert.deepEqual(seen, [`confirm-book-${orderId}`]);
  store.data.orders[orderId].status = 'printing';
  await assert.rejects(b.cancelBookOrder({ uid: 'u1', data: { orderId } }, { store, toss, now }), (e) => e.reason === 'order-status');
  store.data.orders[orderId].status = 'paid';
  const c = await b.cancelBookOrder({ uid: 'u1', data: { orderId } }, { store, toss, now });
  assert.equal(c.status, 'cancelled');
  assert.equal(toss.calls.find((x) => x.op === 'cancel').idempotencyKey, `cancel-book-${orderId}`);
  assert.equal(store.data.orders[orderId].payment.canceledAmount, 23100);
});

test('웹훅: 책 주문(book_)은 조회 결과로 paid 맞춤, 멱등', async () => {
  const store = fakeBookStore({ config: open });
  const { orderId } = await pendingOrder(store);
  const payment = { paymentKey: 'pk9', orderId, totalAmount: 23100, status: 'DONE', method: '카드' };
  await b.handleBookPayment(payment, { store, now });
  const once = JSON.stringify({ ...store.data.orders[orderId], updatedAt: 0 });
  await b.handleBookPayment(payment, { store, now });
  assert.equal(JSON.stringify({ ...store.data.orders[orderId], updatedAt: 0 }), once);
  assert.equal(store.data.orders[orderId].status, 'paid');
  // 쇼핑 웹훅이 book_ 주문을 책 쪽으로 넘긴다.
  const { handleTossWebhook } = require('../src/payments');
  let routed = null;
  const toss = fakeToss({ payments: { pk9: payment } });
  await handleTossWebhook({ eventType: 'PAYMENT_STATUS_CHANGED', data: { paymentKey: 'pk9' } }, { store: {}, toss, bookHandler: async (p) => { routed = p.orderId; return {}; } });
  assert.equal(routed, orderId);
});

test('만료: 24시간 지난 awaitingFile·pendingPayment → expired + 파일 삭제 + 쿠폰 예약 해제', async () => {
  const store = fakeBookStore({ config: open, coupons: { FREEBK2345: coupon() } });
  const r = await b.createBookOrder({ uid: 'u1', data: order({ couponCode: 'FREEBK2345' }) }, { store, now });
  const fresh = await b.createBookOrder({ uid: 'u1', data: order() }, { store, now });
  store.data.orders[r.orderId].createdAt = new Date(NOW.getTime() - 25 * 3600 * 1000);
  store.data.orders[fresh.orderId].createdAt = new Date(NOW.getTime() - 3600 * 1000);
  const files = fakeFiles({ [`${r.uploadPath}interior.pdf`]: Buffer.from('x'), [`${fresh.uploadPath}interior.pdf`]: Buffer.from('y') });
  const res = await b.expireBookOrders({ store, files, now });
  assert.equal(res.expired, 1);
  assert.equal(store.data.orders[r.orderId].status, 'expired');
  assert.equal(store.data.orders[fresh.orderId].status, 'awaitingFile');
  assert.equal(files.map.has(`${r.uploadPath}interior.pdf`), false);
  assert.equal(files.map.has(`${fresh.uploadPath}interior.pdf`), true);
  assert.equal(store.data.coupons.FREEBK2345.reservedBy, undefined);
});

test('인쇄 파일 지우기: 배송 완료 30일 뒤, 취소 7일 뒤 — filesPurgedAt', async () => {
  const day = 24 * 3600 * 1000;
  const store = fakeBookStore({
    orders: {
      book_a: { uid: 'u1', status: 'delivered', deliveredAt: new Date(NOW - 31 * day) },
      book_b: { uid: 'u1', status: 'delivered', deliveredAt: new Date(NOW - 29 * day) },
      book_c: { uid: 'u1', status: 'cancelled', cancelledAt: new Date(NOW - 8 * day) },
      book_d: { uid: 'u1', status: 'printing' },
    },
  });
  const files = fakeFiles(Object.fromEntries(['book_a', 'book_b', 'book_c', 'book_d'].map((id) => [`book_print/u1/${id}/interior.pdf`, Buffer.from('x')])));
  const r = await b.purgeBookPrintFiles({ store, files, now });
  assert.equal(r.purged, 2);
  assert.ok(store.data.orders.book_a.filesPurgedAt);
  assert.ok(store.data.orders.book_c.filesPurgedAt);
  assert.equal(store.data.orders.book_b.filesPurgedAt, undefined);
  assert.deepEqual([...files.map.keys()].sort(), ['book_print/u1/book_b/interior.pdf', 'book_print/u1/book_d/interior.pdf']);
});

test('탈퇴 뒤: 끝난 책 주문 배송지 줄이고 인쇄 파일 전부 삭제', async () => {
  const store = fakeBookStore({
    orders: {
      book_a: { uid: 'u1', status: 'delivered', shipping },
      book_b: { uid: 'u1', status: 'printing', shipping },
    },
  });
  const files = fakeFiles({ 'book_print/u1/book_a/interior.pdf': Buffer.from('x'), 'book_print/u2/book_z/interior.pdf': Buffer.from('y') });
  const r = await b.redactBookOrdersForDeletedUser('u1', { store, files });
  assert.deepEqual(r, { redacted: 1, total: 2 });
  assert.equal(store.data.orders.book_a.shipping.name, '김*름');
  assert.equal(store.data.orders.book_b.shipping.name, '김구름');
  assert.deepEqual([...files.map.keys()], ['book_print/u2/book_z/interior.pdf']);
});

test('쿠폰 코드 형식: 대문자·숫자 10자리, 0/O/1/I 제외', () => {
  assert.ok(b.COUPON_RE.test('ABCDEFGH23'));
  for (const bad of ['ABCDEFGH2O', 'ABCDEFGH21', 'ABCDEFGHI2', 'ABCDEFGH0X', 'ABC', 'abcdefgh23']) assert.ok(!b.COUPON_RE.test(bad), bad);
  assert.equal(b.normalizeCouponCode(' abcd-efgh-23 '), 'ABCDEFGH23');
});
