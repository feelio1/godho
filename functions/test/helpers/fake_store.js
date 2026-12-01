'use strict';

/** 메모리 가짜 store — src/store.js와 같은 모양. */
function fakeStore({ products = {}, sellers = {}, orders = {} } = {}) {
  const data = { products, sellers, orders: JSON.parse(JSON.stringify(orders)) };
  let seq = 0;
  const writes = [];

  function setPath(obj, path, value) {
    const keys = path.split('.');
    let cur = obj;
    for (const k of keys.slice(0, -1)) {
      if (!cur[k] || typeof cur[k] !== 'object') cur[k] = {};
      cur = cur[k];
    }
    cur[keys[keys.length - 1]] = value;
  }
  function flatten(patch, prefix = '', out = {}) {
    for (const [k, v] of Object.entries(patch)) {
      const key = prefix ? `${prefix}.${k}` : k;
      if (v && typeof v === 'object' && !(v instanceof Date) && !Array.isArray(v)) flatten(v, key, out);
      else out[key] = v;
    }
    return out;
  }

  return {
    data,
    writes,
    getProducts: async (ids) => Object.fromEntries(ids.filter((id) => data.products[id]).map((id) => [id, data.products[id]])),
    getSellers: async (ids) => Object.fromEntries(ids.filter((id) => data.sellers[id]).map((id) => [id, data.sellers[id]])),
    async createOrder(doc) {
      const id = `order_${++seq}_abcdef`;
      data.orders[id] = { ...JSON.parse(JSON.stringify(doc)), createdAt: new Date(), updatedAt: new Date() };
      writes.push({ op: 'create', id });
      return id;
    },
    async getOrder(id) {
      return data.orders[id] ? { id, ...data.orders[id] } : null;
    },
    async updateOrderIf(id, allowed, patch) {
      const current = data.orders[id];
      if (!current) return { ok: false, order: null };
      const order = { id, ...current };
      if (!allowed.includes(current.status)) return { ok: false, order };
      const next = typeof patch === 'function' ? patch(order) : patch;
      if (!next) return { ok: false, order };
      for (const [k, v] of Object.entries(flatten(next))) setPath(current, k, v);
      current.updatedAt = new Date();
      writes.push({ op: 'update', id, patch: next });
      return { ok: true, order };
    },
    async findOrderIdsByUid(uid) {
      return Object.entries(data.orders).filter(([, o]) => o.uid === uid).map(([id]) => id);
    },
    async findOrderIdsByStatusBefore(status, before) {
      return Object.entries(data.orders)
        .filter(([, o]) => o.status === status && o.createdAt < before)
        .map(([id]) => id);
    },
  };
}

module.exports = { fakeStore };
