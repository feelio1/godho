'use strict';

const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');

/**
 * 쇼핑 함수의 Firestore 접근 — 로직(orders.js·payments.js)은 이 모양만 알고,
 * 테스트는 같은 모양의 메모리 가짜(test/helpers/fake_store.js)를 쓴다.
 * 날짜는 JS Date로 넘기면 Firestore Timestamp로 저장된다.
 */
function firestoreStore(db = getFirestore()) {
  const orders = db.collection('orders');

  async function getMany(collection, ids) {
    if (ids.length === 0) return {};
    const refs = ids.map((id) => db.collection(collection).doc(id));
    const snaps = await db.getAll(...refs);
    const out = {};
    for (const snap of snaps) if (snap.exists) out[snap.id] = snap.data();
    return out;
  }

  function toPlain(data) {
    if (!data) return null;
    const out = {};
    for (const [k, v] of Object.entries(data)) out[k] = v instanceof Timestamp ? v.toDate() : v;
    return out;
  }

  return {
    getProducts: (ids) => getMany('products', ids),
    getSellers: (ids) => getMany('sellers', ids),

    async createOrder(doc) {
      const ref = await orders.add({
        ...doc,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return ref.id;
    },

    async getOrder(orderId) {
      const snap = await orders.doc(orderId).get();
      return snap.exists ? { id: snap.id, ...toPlain(snap.data()) } : null;
    },

    /**
     * 트랜잭션: 지금 상태가 allowed 안에 있을 때만 patch를 쓴다(멱등·경쟁 방지).
     * patch가 함수면 지금 주문을 받아 patch(또는 null = 쓰지 않음)를 돌려준다.
     */
    async updateOrderIf(orderId, allowed, patch) {
      return db.runTransaction(async (tx) => {
        const ref = orders.doc(orderId);
        const snap = await tx.get(ref);
        if (!snap.exists) return { ok: false, order: null };
        const order = { id: snap.id, ...toPlain(snap.data()) };
        if (!allowed.includes(order.status)) return { ok: false, order };
        const next = typeof patch === 'function' ? patch(order) : patch;
        if (!next) return { ok: false, order };
        tx.update(ref, { ...flatten(next), updatedAt: FieldValue.serverTimestamp() });
        return { ok: true, order };
      });
    },

    async findOrderIdsByUid(uid) {
      const snap = await orders.where('uid', '==', uid).get();
      return snap.docs.map((d) => d.id);
    },

    async findOrderIdsByStatusBefore(status, before, limit = 300) {
      const snap = await orders.where('status', '==', status).where('createdAt', '<', before).limit(limit).get();
      return snap.docs.map((d) => d.id);
    },
  };
}

/** { payment: { a: 1 } } → { 'payment.a': 1 } — 중첩 맵의 다른 필드를 지우지 않게. */
function flatten(patch, prefix = '', out = {}) {
  for (const [k, v] of Object.entries(patch)) {
    const key = prefix ? `${prefix}.${k}` : k;
    if (v && typeof v === 'object' && !(v instanceof Date) && !Array.isArray(v) && !(v instanceof Timestamp)) {
      flatten(v, key, out);
    } else {
      out[key] = v;
    }
  }
  return out;
}

module.exports = { firestoreStore, flatten };
