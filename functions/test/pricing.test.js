'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fixture = require('./fixtures/pricing_cases.json');
const { summarizeCart, lineProblem } = require('../src/pricing');

for (const c of fixture.cases) {
  test(`가격 픽스처: ${c.name}`, () => {
    const summary = summarizeCart(c.lines, {
      products: fixture.products,
      sellers: fixture.sellers,
      isJeju: c.isJeju === true,
    });
    assert.equal(summary.itemsTotal, c.expected.itemsTotal);
    assert.equal(summary.shippingTotal, c.expected.shippingTotal);
    assert.equal(summary.grandTotal, c.expected.grandTotal);
    const problems = c.lines.map((l) => lineProblem(l, fixture.products, fixture.sellers)).filter((p) => p);
    assert.deepEqual(problems, c.reject ? [c.reject] : []);
  });
}
