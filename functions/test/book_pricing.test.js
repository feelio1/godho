'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fixture = require('./fixtures/book_pricing_cases.json');
const { parsePricing, quoteBook, bookOrderName } = require('../src/book_pricing');

const pricing = parsePricing(fixture.pricing);

for (const c of fixture.cases) {
  test(`책 가격 픽스처: ${c.name}`, () => {
    const r = quoteBook(pricing, { binding: c.binding, pageCount: c.pageCount, copies: c.copies, isRemote: c.isRemote, coupon: c.coupon || null });
    if (c.problem) {
      assert.equal(r.problem, c.problem);
      assert.equal(r.amounts, undefined);
    } else {
      assert.deepEqual(r.amounts, c.expected);
    }
  });
}

test('가격표 형식이 틀리면 null(주문 닫힘)', () => {
  assert.ok(pricing);
  const bad = (mut) => {
    const p = JSON.parse(JSON.stringify(fixture.pricing));
    mut(p);
    return parsePricing(p);
  };
  assert.equal(parsePricing(null), null);
  assert.equal(bad((p) => { p.currency = 'USD'; }), null);
  assert.equal(bad((p) => { delete p.bindings.perfect; }), null);
  assert.equal(bad((p) => { p.bindings.saddle.tiers = []; }), null);
  assert.equal(bad((p) => { p.bindings.saddle.tiers = [{ maxPages: 64, price: 1 }, { maxPages: 40, price: 2 }]; }), null);
  assert.equal(bad((p) => { p.shippingFee = '3500'; }), null);
  assert.equal(bad((p) => { delete p.print.perfect.spineMmPerPage; }), null);
  assert.equal(bad((p) => { p.bindings.saddle.extraCopyPrice = 0; }), null);
  const disabled = bad((p) => { p.bindings.perfect.enabled = false; });
  assert.equal(quoteBook(disabled, { binding: 'perfect', pageCount: 40, copies: 1, isRemote: false }).problem, 'binding-disabled');
});

test('주문명', () => {
  assert.equal(bookOrderName(pricing, 'saddle', 40, 1), '그림일기 공책 (중철 40쪽)');
  assert.equal(bookOrderName(pricing, 'saddle', 40, 2), '그림일기 공책 (중철 40쪽) 외 1권');
  assert.equal(bookOrderName(pricing, 'perfect', 80, 1), '그림일기 책 (무선 80쪽)');
});
