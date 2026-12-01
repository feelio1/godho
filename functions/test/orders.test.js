'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fixture = require('./fixtures/pricing_cases.json');
const { createShopOrder, buildOrderName, normalizeAddress } = require('../src/orders');
const { fakeStore } = require('./helpers/fake_store');

const address = { name: '김구름', phone: '010-1234-5678', zip: '04001', address1: '서울 마포구 월드컵로 1', address2: '101호', memo: '' };

function store() {
  return fakeStore({ products: fixture.products, sellers: fixture.sellers });
}

test('createShopOrder: 서버가 다시 계산한 금액으로 pendingPayment 주문을 만든다(앱 금액은 받지 않음)', async () => {
  const s = store();
  const result = await createShopOrder(
    { uid: 'u1', data: { items: [{ productId: 'food', quantity: 1 }, { productId: 'pad', quantity: 1 }], shippingAddress: address, amount: 1 } },
    { store: s },
  );
  assert.equal(result.amount, 44000); // 12,000 + 25,000 + 일반 3,000 + bulky 4,000
  assert.equal(result.orderName, '강아지 사료 2kg 외 1건');
  const order = s.data.orders[result.orderId];
  assert.equal(order.uid, 'u1');
  assert.equal(order.kind, 'shop');
  assert.equal(order.status, 'pendingPayment');
  assert.equal(order.grandTotal, 44000);
  assert.equal(order.itemsTotal, 37000);
  assert.equal(order.shippingTotal, 7000);
  assert.deepEqual(order.shippingFees, { aggaeng: 7000 });
  assert.equal(order.items[0].nameSnapshot, '강아지 사료 2kg');
  assert.equal(order.items[0].unitPrice, 12000);
  assert.equal(order.shippingAddress.zip, '04001');
  assert.equal(order.amount, undefined);
});

test('createShopOrder: 제주 우편번호면 묶음당 1회 추가', async () => {
  const s = store();
  const r = await createShopOrder(
    { uid: 'u1', data: { items: [{ productId: 'food', quantity: 1 }], shippingAddress: { ...address, zip: '63100', address1: '제주특별자치도 제주시 1' } } },
    { store: s },
  );
  assert.equal(r.amount, 18000);
});

test('createShopOrder: 살 수 없는 줄이 있으면 거부(최소 수량·품절·옵션 품절·비공개·옵션 누락)', async () => {
  const cases = [
    [{ productId: 'bulkset', quantity: 2 }, 'min-qty'],
    [{ productId: 'gone', quantity: 1 }, 'sold-out'],
    [{ productId: 'shirt', optionId: 'red', quantity: 1 }, 'option-sold-out'],
    [{ productId: 'secret', quantity: 1 }, 'unavailable'],
    [{ productId: 'nope', quantity: 1 }, 'unavailable'],
    [{ productId: 'shirt', quantity: 1 }, 'option-required'],
  ];
  for (const [line, reason] of cases) {
    const s = store();
    await assert.rejects(
      createShopOrder({ uid: 'u1', data: { items: [line, { productId: 'food', quantity: 1 }], shippingAddress: address } }, { store: s }),
      (e) => e.code === 'failed-precondition' && e.reason === reason,
    );
    assert.equal(Object.keys(s.data.orders).length, 0);
  }
});

test('createShopOrder: 로그인 필수, 수량·주소 검증', async () => {
  await assert.rejects(createShopOrder({ uid: null, data: {} }, { store: store() }), (e) => e.code === 'unauthenticated');
  const bad = [
    [{ ...address, name: ' ' }, 'address-name'],
    [{ ...address, phone: '0101234' }, 'address-phone'],
    [{ ...address, phone: '010-1234-56789' }, 'address-phone'],
    [{ ...address, phone: '010-abcd-5678' }, 'address-phone'],
    [{ ...address, zip: '1234' }, 'address-zip'],
    [{ ...address, zip: '12a45' }, 'address-zip'],
    [{ ...address, address1: '' }, 'address-address1'],
  ];
  for (const [a, reason] of bad) assert.throws(() => normalizeAddress(a), (e) => e.reason === reason);
  await assert.rejects(
    createShopOrder({ uid: 'u1', data: { items: [{ productId: 'food', quantity: 0 }], shippingAddress: address } }, { store: store() }),
    (e) => e.reason === 'invalid-quantity',
  );
  await assert.rejects(
    createShopOrder({ uid: 'u1', data: { items: [], shippingAddress: address } }, { store: store() }),
    (e) => e.reason === 'items',
  );
});

test('buildOrderName: 100자 이내, "외 n건"은 남긴다', () => {
  assert.equal(buildOrderName(['사료']), '사료');
  assert.equal(buildOrderName(['사료', '간식', '옷']), '사료 외 2건');
  const long = buildOrderName(['가'.repeat(150), '나']);
  assert.ok(Array.from(long).length <= 100);
  assert.ok(long.endsWith('… 외 1건'));
});
