'use strict';

/** 메모리 가짜 bookStore·files — src/store.js bookStore, src/files.js와 같은 모양. */
function fakeBookStore({ config = {}, coupons = {}, orders = {} } = {}) {
  const cloneEach = (o) => Object.fromEntries(Object.entries(o).map(([k, v]) => [k, structuredClone(v)]));
  const data = { config, coupons: cloneEach(coupons), orders: cloneEach(orders) };
  let seq = 0;
  const flatten = (patch, prefix = '', out = {}) => {
    for (const [k, v] of Object.entries(patch)) {
      const key = prefix ? `${prefix}.${k}` : k;
      if (v && typeof v === 'object' && !(v instanceof Date) && !Array.isArray(v)) flatten(v, key, out);
      else out[key] = v;
    }
    return out;
  };
  const setPath = (obj, path, value) => {
    const keys = path.split('.');
    let cur = obj;
    for (const k of keys.slice(0, -1)) {
      if (!cur[k] || typeof cur[k] !== 'object') cur[k] = {};
      cur = cur[k];
    }
    cur[keys[keys.length - 1]] = value;
  };
  const coupon = (code) => (data.coupons[code] ? { ...data.coupons[code] } : null);

  return {
    data,
    newBookOrderId: () => `book_order${++seq}abcd`,
    getConfig: async (id) => data.config[id] || null,
    getCoupon: async (code) => coupon(code),
    async createBookOrder(orderId, doc, reservation) {
      // 트랜잭션처럼 확인과 쓰기 사이에 다른 작업이 끼지 않는다.
      if (reservation) {
        const problem = reservation.check(coupon(reservation.code));
        if (problem) return { ok: false, problem };
        Object.assign(data.coupons[reservation.code], { reservedBy: orderId, reservedUntil: reservation.until });
      }
      data.orders[orderId] = { ...JSON.parse(JSON.stringify(doc)), createdAt: new Date(), updatedAt: new Date() };
      data.orders[orderId].statusHistory = doc.statusHistory;
      return { ok: true };
    },
    getBookOrder: async (id) => (data.orders[id] ? { id, ...data.orders[id] } : null),
    async updateBookOrderIf(id, allowed, patch) {
      const cur = data.orders[id];
      if (!cur) return { ok: false, order: null };
      const order = { id, ...cur };
      if (!allowed.includes(cur.status)) return { ok: false, order };
      const next = typeof patch === 'function' ? patch(order) : patch;
      if (!next) return { ok: false, order };
      for (const [k, v] of Object.entries(flatten(next))) setPath(cur, k, v);
      cur.updatedAt = new Date();
      return { ok: true, order };
    },
    async consumeCoupon(code, orderId, uid, at) {
      const c = data.coupons[code];
      if (!c) return { ok: false, problem: 'coupon-not-found' };
      if (c.usedBy) return c.orderId === orderId ? { ok: true } : { ok: false, problem: 'coupon-used' };
      if (c.reservedBy && c.reservedBy !== orderId && c.reservedUntil > at) return { ok: false, problem: 'coupon-reserved' };
      Object.assign(c, { usedBy: uid, usedAt: at, orderId });
      delete c.reservedBy;
      delete c.reservedUntil;
      return { ok: true };
    },
    async releaseCoupon(code, orderId) {
      const c = data.coupons[code];
      if (c && c.reservedBy === orderId) {
        delete c.reservedBy;
        delete c.reservedUntil;
      }
    },
    async restoreCoupon(code, orderId) {
      const c = data.coupons[code];
      if (!c || (c.orderId !== orderId && c.reservedBy !== orderId)) return;
      for (const k of ['usedBy', 'usedAt', 'orderId', 'reservedBy', 'reservedUntil']) delete c[k];
    },
    findBookOrderIdsByStatusBefore: async (status, before) =>
      Object.entries(data.orders).filter(([, o]) => o.status === status && o.createdAt < before).map(([id]) => id),
    findBookOrdersByStatus: async (status) =>
      Object.entries(data.orders).filter(([, o]) => o.status === status).map(([id, o]) => ({ id, order: { id, ...o } })),
    findBookOrderIdsByUid: async (uid) => Object.entries(data.orders).filter(([, o]) => o.uid === uid).map(([id]) => id),
  };
}

function fakeFiles(initial = {}) {
  const map = new Map(Object.entries(initial));
  return {
    map,
    exists: async (p) => map.has(p),
    size: async (p) => (map.get(p) || Buffer.alloc(0)).length,
    read: async (p) => map.get(p),
    deletePrefix: async (prefix) => {
      for (const k of [...map.keys()]) if (k.startsWith(prefix)) map.delete(k);
    },
  };
}

module.exports = { fakeBookStore, fakeFiles };
