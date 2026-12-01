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

/**
 * 그림일기 책 주문(book_orders)·쿠폰(book_coupons)·설정(config) 접근(9차). 로직(book_orders.js)은 이
 * 모양만 알고, 테스트는 test/helpers/fake_book_store.js를 쓴다.
 */
function bookStore(db = getFirestore()) {
  const orders = db.collection('book_orders');
  const coupons = db.collection('book_coupons');
  const toPlainDoc = (snap) => {
    const out = { id: snap.id };
    for (const [k, v] of Object.entries(snap.data())) out[k] = v instanceof Timestamp ? v.toDate() : v;
    return out;
  };
  const plainCoupon = (data) => {
    const out = {};
    for (const [k, v] of Object.entries(data || {})) out[k] = v instanceof Timestamp ? v.toDate() : v;
    return out;
  };

  return {
    newBookOrderId: () => `book_${orders.doc().id}`,

    async getConfig(docId) {
      const snap = await db.collection('config').doc(docId).get();
      return snap.exists ? snap.data() : null;
    },

    async getCoupon(code) {
      const snap = await coupons.doc(code).get();
      return snap.exists ? plainCoupon(snap.data()) : null;
    },

    /** 주문 생성 + (있으면) 같은 트랜잭션에서 쿠폰 예약 — 동시에 같은 쿠폰을 쓰려 하면 하나만 된다. */
    async createBookOrder(orderId, doc, reservation) {
      return db.runTransaction(async (tx) => {
        if (reservation) {
          const ref = coupons.doc(reservation.code);
          const snap = await tx.get(ref);
          const problem = reservation.check(snap.exists ? plainCoupon(snap.data()) : null);
          if (problem) return { ok: false, problem };
          tx.update(ref, { reservedBy: orderId, reservedUntil: reservation.until });
        }
        tx.set(orders.doc(orderId), { ...doc, createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
        return { ok: true };
      });
    },

    async getBookOrder(orderId) {
      const snap = await orders.doc(orderId).get();
      return snap.exists ? toPlainDoc(snap) : null;
    },

    async updateBookOrderIf(orderId, allowed, patch) {
      return db.runTransaction(async (tx) => {
        const ref = orders.doc(orderId);
        const snap = await tx.get(ref);
        if (!snap.exists) return { ok: false, order: null };
        const order = toPlainDoc(snap);
        if (!allowed.includes(order.status)) return { ok: false, order };
        const next = typeof patch === 'function' ? patch(order) : patch;
        if (!next) return { ok: false, order };
        tx.update(ref, { ...flatten(next), updatedAt: FieldValue.serverTimestamp() });
        return { ok: true, order };
      });
    },

    /** 쿠폰 사용 확정 — 이 주문이 예약했거나(예약이 끝났어도 남이 안 썼으면) 쓸 수 있다. */
    async consumeCoupon(code, orderId, uid, at) {
      return db.runTransaction(async (tx) => {
        const ref = coupons.doc(code);
        const snap = await tx.get(ref);
        if (!snap.exists) return { ok: false, problem: 'coupon-not-found' };
        const c = plainCoupon(snap.data());
        if (c.usedBy) return c.orderId === orderId ? { ok: true } : { ok: false, problem: 'coupon-used' };
        if (c.reservedBy && c.reservedBy !== orderId && c.reservedUntil && c.reservedUntil > at) {
          return { ok: false, problem: 'coupon-reserved' };
        }
        tx.update(ref, { usedBy: uid, usedAt: at, orderId, reservedBy: FieldValue.delete(), reservedUntil: FieldValue.delete() });
        return { ok: true };
      });
    },

    /** 예약만 풀기(만료). */
    async releaseCoupon(code, orderId) {
      await db.runTransaction(async (tx) => {
        const ref = coupons.doc(code);
        const snap = await tx.get(ref);
        if (!snap.exists || snap.data().reservedBy !== orderId) return;
        tx.update(ref, { reservedBy: FieldValue.delete(), reservedUntil: FieldValue.delete() });
      });
    },

    /** 사용 되돌리기(이 주문이 쓴 경우만) — 취소된 쿠폰 주문. */
    async restoreCoupon(code, orderId) {
      await db.runTransaction(async (tx) => {
        const ref = coupons.doc(code);
        const snap = await tx.get(ref);
        if (!snap.exists) return;
        const c = snap.data();
        if (c.orderId !== orderId && c.reservedBy !== orderId) return;
        tx.update(ref, {
          usedBy: FieldValue.delete(),
          usedAt: FieldValue.delete(),
          orderId: FieldValue.delete(),
          reservedBy: FieldValue.delete(),
          reservedUntil: FieldValue.delete(),
        });
      });
    },

    async findBookOrderIdsByStatusBefore(status, before, limit = 300) {
      const snap = await orders.where('status', '==', status).where('createdAt', '<', before).limit(limit).get();
      return snap.docs.map((d) => d.id);
    },

    async findBookOrdersByStatus(status, limit = 500) {
      const snap = await orders.where('status', '==', status).limit(limit).get();
      return snap.docs.map((d) => ({ id: d.id, order: toPlainDoc(d) }));
    },

    async findBookOrderIdsByUid(uid) {
      const snap = await orders.where('uid', '==', uid).get();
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

module.exports = { firestoreStore, bookStore, flatten };
