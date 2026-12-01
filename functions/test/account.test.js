'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { fakeStore } = require('./helpers/fake_store');
const { redactOrdersForDeletedUser, maskName, maskPhone } = require('../src/account');

test('탈퇴: 배송이 끝난 주문만 배송지를 줄이고, 진행 중 주문·다른 회원 주문은 그대로', async () => {
  const addr = { name: '김구름', phone: '010-1234-5678', zip: '04001', address1: '서울특별시 마포구 월드컵로 1', address2: '101호', memo: '문 앞' };
  const store = fakeStore({
    orders: {
      done: { uid: 'u1', status: 'delivered', shippingAddress: addr },
      going: { uid: 'u1', status: 'shipped', shippingAddress: addr },
      other: { uid: 'u2', status: 'delivered', shippingAddress: addr },
    },
  });
  const r = await redactOrdersForDeletedUser('u1', { store });
  assert.deepEqual(r, { redacted: 1, total: 2 });
  assert.deepEqual(store.data.orders.done.shippingAddress, {
    name: '김*름', phone: '****5678', zip: '04001', address1: '서울특별시 마포구', address2: '', memo: '', redacted: true,
  });
  assert.equal(store.data.orders.going.shippingAddress.name, '김구름');
  assert.equal(store.data.orders.other.shippingAddress.name, '김구름');
  assert.equal(maskName('김구'), '김*');
  assert.equal(maskPhone('02-123-4567'), '****4567');
});
