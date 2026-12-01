'use strict';

const { PDFDocument } = require('pdf-lib');
const { ShopError } = require('./errors');
const { normalizeAddress } = require('./orders');
const { isJejuAddress } = require('./pricing');
const { parsePricing, pageRuleProblem, couponConditionProblem, quoteBook, bookOrderName } = require('./book_pricing');
const { TossApiError } = require('./toss');
const { confirmWithRetry, cancelWithRetry, paymentFields, toDate } = require('./payments');
const { redactedAddress } = require('./account');

/**
 * 그림일기 책 주문(9차) — 쇼핑 주문(orders)과 따로 book_orders 컬렉션을 쓴다. 금액은 서버가
 * config/book_pricing으로 정하고, 승인도 서버가 한다. 앱은 book_orders에 직접 쓰지 않는다.
 *
 * 상태: awaitingFile → pendingPayment → paid → printing → shipped → delivered,
 *       그 밖 cancelled · refunded · expired · reprint(재제작 중, 배송되면 다시 shipped).
 *
 * deps.store: src/store.js의 bookStore 모양, deps.files: 인쇄 파일 저장소(Storage),
 * deps.toss: 토스 클라이언트, deps.now: 시계.
 */

const COUPON_RE = /^[2-9A-HJ-NP-Z]{10}$/;
const RESERVE_MS = 30 * 60 * 1000;
const PENDING_EXPIRE_MS = 24 * 60 * 60 * 1000;
const MAX_FILE_BYTES = 200 * 1024 * 1024;
const PURGE_DELIVERED_MS = 30 * 24 * 60 * 60 * 1000;
const PURGE_CLOSED_MS = 7 * 24 * 60 * 60 * 1000;
const AFTER_PAYMENT = ['paid', 'printing', 'shipped', 'delivered', 'reprint', 'cancelled', 'refunded'];
const FINISHED = ['delivered', 'cancelled', 'refunded', 'expired'];

const str = (v, max = 200) => (typeof v === 'string' && v.trim() && v.length <= max ? v.trim() : null);
const uploadPrefix = (uid, orderId) => `book_print/${uid}/${orderId}/`;

/** 스위치 — config/book.enabled·orderEnabled가 정확히 true이고 가격표가 맞을 때만. */
async function loadSwitch(store) {
  const [book, pricingRaw] = await Promise.all([store.getConfig('book'), store.getConfig('book_pricing')]);
  const pricing = parsePricing(pricingRaw);
  const open = !!book && book.enabled === true && book.orderEnabled === true && !!pricing;
  return { open, pricing };
}

function normalizeCouponCode(raw) {
  if (raw == null || raw === '') return null;
  const code = String(raw).replace(/[\s-]/g, '').toUpperCase();
  if (!COUPON_RE.test(code)) throw new ShopError('failed-precondition', 'coupon-not-found');
  return code;
}

/** 쿠폰을 쓸 수 있는지(존재·사용·만료·예약·조건). 문제 없으면 null. orderId는 이 주문이 예약한 경우 통과. */
function couponProblem(coupon, { binding, pageCount, now, orderId = null }) {
  if (!coupon) return 'coupon-not-found';
  if (coupon.usedBy) return 'coupon-used';
  const expires = toDate(coupon.expiresAt);
  if (expires && expires.getTime() <= now.getTime()) return 'coupon-expired';
  const until = toDate(coupon.reservedUntil);
  if (coupon.reservedBy && coupon.reservedBy !== orderId && until && until.getTime() > now.getTime()) return 'coupon-reserved';
  return couponConditionProblem(coupon, binding, pageCount);
}

async function requireOpen(store) {
  const s = await loadSwitch(store);
  if (!s.open) throw new ShopError('failed-precondition', 'order-closed');
  return s.pricing;
}

/** 금액 미리 계산(화면 표시용) — 문서를 만들지 않고 쿠폰도 예약하지 않는다. */
async function quoteBookOrder({ uid, data }, { store, now = () => new Date() }) {
  if (!uid) throw new ShopError('unauthenticated', 'login-required');
  const pricing = await requireOpen(store);
  const binding = data && data.binding;
  const pageCount = data && data.pageCount;
  const copies = (data && data.copies) || 1;
  const isRemote = isJejuAddress({ zip: (data && data.zip) || '', address1: (data && data.address1) || '' });
  let coupon = null;
  let couponReason = null;
  if (data && data.couponCode) {
    let code;
    try {
      code = normalizeCouponCode(data.couponCode);
    } catch (e) {
      couponReason = e.reason;
    }
    if (code) {
      const c = await store.getCoupon(code);
      couponReason = couponProblem(c, { binding, pageCount, now: now() });
      if (!couponReason) coupon = c;
    }
  }
  const q = quoteBook(pricing, { binding, pageCount, copies, isRemote, coupon });
  if (q.problem) throw new ShopError('failed-precondition', q.problem);
  const b = pricing.bindings[binding];
  return {
    amounts: q.amounts,
    couponApplied: !!coupon,
    couponReason,
    coupon: coupon ? { binding: coupon.binding, maxPages: coupon.maxPages || null, includesShipping: !!coupon.includesShipping } : null,
    extraCopyAvailable: b.extraCopyPrice != null,
  };
}

/** 주문 만들기 — 상태 awaitingFile, 업로드 경로를 돌려준다. 쿠폰은 30분 예약(사용 확정은 결제·0원 확정 때). */
async function createBookOrder({ uid, data }, { store, now = () => new Date() }) {
  if (!uid) throw new ShopError('unauthenticated', 'login-required');
  const pricing = await requireOpen(store);
  const d = data || {};
  const binding = d.binding;
  const pageCount = d.pageCount;
  const copies = d.copies || 1;
  const pageProblem = pageRuleProblem(binding, pageCount);
  if (pageProblem) throw new ShopError('failed-precondition', pageProblem);
  const petId = str(d.petId, 128);
  const contentHash = str(d.contentHash, 128);
  const from = str(d.diaryRange && d.diaryRange.from, 32);
  const to = str(d.diaryRange && d.diaryRange.to, 32);
  if (!petId || !contentHash || !from || !to) throw new ShopError('invalid-argument', 'order-args');
  const shipping = normalizeAddress(d.shipping);
  const code = normalizeCouponCode(d.couponCode);
  const at = now();

  let coupon = null;
  if (code) {
    coupon = await store.getCoupon(code);
    const problem = couponProblem(coupon, { binding, pageCount, now: at });
    if (problem) throw new ShopError('failed-precondition', problem);
  }
  const q = quoteBook(pricing, { binding, pageCount, copies, isRemote: isJejuAddress(shipping), coupon });
  if (q.problem) throw new ShopError('failed-precondition', q.problem);

  const orderId = store.newBookOrderId();
  const doc = {
    uid,
    kind: 'book',
    petId,
    petName: str(d.petName, 30) || '',
    binding,
    printer: pricing.bindings[binding].printer,
    pageCount,
    copies,
    diaryRange: { from, to },
    contentHash,
    rendererVersion: Number.isInteger(d.rendererVersion) ? d.rendererVersion : null,
    amounts: q.amounts,
    couponCode: code,
    orderName: bookOrderName(pricing, binding, pageCount, copies),
    shipping,
    needsCover: binding === 'perfect' || pricing.print.saddle.separateCover,
    status: 'awaitingFile',
    statusHistory: [{ status: 'awaitingFile', at }],
  };
  const r = await store.createBookOrder(orderId, doc, code
    ? { code, until: new Date(at.getTime() + RESERVE_MS), check: (c) => couponProblem(c, { binding, pageCount, now: at }) }
    : null);
  if (!r.ok) throw new ShopError('failed-precondition', r.problem || 'coupon-reserved');
  return {
    orderId,
    amounts: q.amounts,
    total: q.amounts.total,
    orderName: doc.orderName,
    uploadPath: uploadPrefix(uid, orderId),
    needsCover: doc.needsCover,
  };
}

async function loadOwnBookOrder(store, uid, orderId) {
  if (!uid) throw new ShopError('unauthenticated', 'login-required');
  if (!orderId || !orderId.startsWith('book_')) throw new ShopError('invalid-argument', 'order-id');
  const order = await store.getBookOrder(orderId);
  if (!order) throw new ShopError('not-found', 'order-not-found');
  if (order.uid !== uid) throw new ShopError('permission-denied', 'not-owner');
  return order;
}

const history = (o, status, at) => [...(o.statusHistory || []), { status, at }];

/** 인쇄 파일 PDF의 쪽 수(서버가 직접 센다). 읽을 수 없으면 null. */
async function pdfPageCount(bytes) {
  try {
    const doc = await PDFDocument.load(bytes, { ignoreEncryption: true, updateMetadata: false });
    return doc.getPageCount();
  } catch (_) {
    return null;
  }
}

/**
 * 업로드 확인 — interior.pdf 쪽 수가 주문 쪽수와 같은지, 표지가 필요하면 cover.pdf가 있는지 서버가
 * 직접 확인한다. 틀리면 거부(awaitingFile 그대로 — 다시 올리기). 맞으면 금액 > 0은 pendingPayment,
 * 0원(쿠폰)은 쿠폰 사용 확정 + paid(paidBy: coupon, 결제 없음).
 */
async function markBookFileUploaded({ uid, data }, { store, files, now = () => new Date() }) {
  const order = await loadOwnBookOrder(store, uid, str(data && data.orderId, 64));
  if (order.status !== 'awaitingFile') throw new ShopError('failed-precondition', 'order-status');
  const prefix = uploadPrefix(uid, order.id);
  const interiorPath = `${prefix}interior.pdf`;
  const coverPath = `${prefix}cover.pdf`;
  if (!(await files.exists(interiorPath))) throw new ShopError('failed-precondition', 'file-missing');
  const size = await files.size(interiorPath);
  if (size > MAX_FILE_BYTES) throw new ShopError('failed-precondition', 'file-too-large');
  const pages = await pdfPageCount(await files.read(interiorPath));
  if (pages !== order.pageCount) throw new ShopError('failed-precondition', 'file-page-count', undefined, { pages });
  const hasCover = await files.exists(coverPath);
  if (order.needsCover && !hasCover) throw new ShopError('failed-precondition', 'file-missing');
  const at = now();
  const fileInfo = { interior: interiorPath, cover: hasCover ? coverPath : null, uploadedAt: at, interiorPages: pages };

  if (order.amounts.total > 0) {
    const r = await store.updateBookOrderIf(order.id, ['awaitingFile'], (o) => ({
      status: 'pendingPayment',
      files: fileInfo,
      statusHistory: history(o, 'pendingPayment', at),
    }));
    if (!r.ok) throw new ShopError('failed-precondition', 'order-status');
    return { orderId: order.id, status: 'pendingPayment', amount: order.amounts.total, orderName: order.orderName };
  }
  // 0원(무료 제작권) — 결제를 부르지 않는다. 쿠폰 사용을 먼저 확정한다.
  const used = await store.consumeCoupon(order.couponCode, order.id, uid, at);
  if (!used.ok) throw new ShopError('failed-precondition', used.problem || 'coupon-used');
  const r = await store.updateBookOrderIf(order.id, ['awaitingFile'], (o) => ({
    status: 'paid',
    paidBy: 'coupon',
    paidAt: at,
    files: fileInfo,
    statusHistory: history(o, 'paid', at),
  }));
  if (!r.ok) {
    await store.restoreCoupon(order.couponCode, order.id);
    throw new ShopError('failed-precondition', 'order-status');
  }
  return { orderId: order.id, status: 'paid', amount: 0, orderName: order.orderName };
}

function paidPatch(o, payment, at) {
  return {
    status: 'paid',
    paidBy: 'toss',
    paidAt: toDate(payment.approvedAt) || at,
    payment: paymentFields(payment),
    statusHistory: history(o, 'paid', at),
  };
}

/** 결제 승인 — 쇼핑 confirm과 같은 검사(주인·상태·금액이 틀리면 토스를 부르지 않음). */
async function confirmBookPayment({ uid, data }, { store, toss, now = () => new Date() }) {
  const paymentKey = str(data && data.paymentKey);
  const amount = data && data.amount;
  if (!paymentKey || !Number.isInteger(amount)) throw new ShopError('invalid-argument', 'payment-args');
  const order = await loadOwnBookOrder(store, uid, str(data && data.orderId, 64));
  if (order.status === 'paid' && order.payment && order.payment.paymentKey === paymentKey) {
    return { orderId: order.id, status: 'paid', amount: order.amounts.total, method: order.payment.method || null, receiptUrl: order.payment.receiptUrl || null };
  }
  if (order.status !== 'pendingPayment') throw new ShopError('failed-precondition', 'order-status');
  if (amount !== order.amounts.total) throw new ShopError('failed-precondition', 'amount-mismatch');

  let payment;
  try {
    payment = await confirmWithRetry(toss, { paymentKey, orderId: order.id, amount }, `confirm-book-${order.id}`);
  } catch (e) {
    if (e instanceof TossApiError) throw new ShopError('aborted', e.code, 'toss confirm error', { tossCode: e.code });
    throw new ShopError('unavailable', 'unknown-result');
  }
  if (payment.orderId !== order.id || payment.totalAmount !== order.amounts.total) {
    await store.updateBookOrderIf(order.id, ['pendingPayment'], { needsReview: true });
    throw new ShopError('failed-precondition', 'amount-mismatch');
  }
  if (payment.status === 'WAITING_FOR_DEPOSIT') {
    return { orderId: order.id, status: 'waitingForDeposit', amount: payment.totalAmount, method: payment.method || null, receiptUrl: null };
  }
  if (payment.status !== 'DONE') throw new ShopError('aborted', `payment-${String(payment.status).toLowerCase()}`);
  await settlePaid(store, order, payment, now());
  return {
    orderId: order.id,
    status: 'paid',
    amount: payment.totalAmount,
    method: payment.method || null,
    receiptUrl: (payment.receipt && payment.receipt.url) || null,
  };
}

/** 결제 확인 뒤 paid로 + 쿠폰 사용 확정(일부만 쿠폰으로 낸 주문). */
async function settlePaid(store, order, payment, at) {
  const r = await store.updateBookOrderIf(order.id, ['pendingPayment', 'expired'], (o) =>
    payment.totalAmount === o.amounts.total ? paidPatch(o, payment, at) : { needsReview: true },
  );
  if (r.ok && order.couponCode) {
    const used = await store.consumeCoupon(order.couponCode, order.id, order.uid, at);
    if (!used.ok) await store.updateBookOrderIf(order.id, AFTER_PAYMENT, { needsReview: true });
  }
  return r;
}

/** 주문 취소 — paid(제작 시작 전)만. 쿠폰 주문은 결제 취소 없이, 쿠폰은 다시 쓸 수 있게 되돌린다. */
async function cancelBookOrder({ uid, data }, { store, toss, now = () => new Date() }) {
  const order = await loadOwnBookOrder(store, uid, str(data && data.orderId, 64));
  if (order.status !== 'paid') throw new ShopError('failed-precondition', 'order-status');
  const at = now();
  const reason = str(data && data.reason) || '고객 요청';
  let paymentPatch = null;
  if (order.paidBy === 'toss') {
    const paymentKey = order.payment && order.payment.paymentKey;
    if (!paymentKey) throw new ShopError('failed-precondition', 'no-payment');
    let payment;
    try {
      payment = await cancelWithRetry(toss, paymentKey, reason, `cancel-book-${order.id}`);
    } catch (e) {
      if (e instanceof TossApiError) throw new ShopError('aborted', e.code, 'toss cancel error', { tossCode: e.code });
      throw new ShopError('unavailable', 'unknown-result');
    }
    if (payment.status !== 'CANCELED') throw new ShopError('aborted', `payment-${String(payment.status).toLowerCase()}`);
    const last = (payment.cancels || []).slice(-1)[0];
    paymentPatch = { canceledAt: toDate(last && last.canceledAt) || at, canceledAmount: payment.totalAmount - (payment.balanceAmount || 0) };
  }
  const r = await store.updateBookOrderIf(order.id, ['paid'], (o) => ({
    status: 'cancelled',
    cancelledAt: at,
    cancelReason: reason,
    ...(paymentPatch ? { payment: paymentPatch } : {}),
    statusHistory: history(o, 'cancelled', at),
  }));
  if (!r.ok) {
    if (paymentPatch) await store.updateBookOrderIf(order.id, AFTER_PAYMENT, { payment: paymentPatch, needsReview: true });
    throw new ShopError('failed-precondition', 'order-status');
  }
  if (order.couponCode) await store.restoreCoupon(order.couponCode, order.id);
  return { orderId: order.id, status: 'cancelled' };
}

/** 웹훅의 책 주문 부분 — 조회한 결제 결과로만 맞춘다(멱등). */
async function handleBookPayment(payment, { store, now = () => new Date() }) {
  const order = await store.getBookOrder(payment.orderId);
  if (!order) return { ignored: 'no-book-order' };
  if (order.payment && order.payment.paymentKey && order.payment.paymentKey !== payment.paymentKey) {
    await store.updateBookOrderIf(order.id, [order.status], { needsReview: true });
    return { orderId: order.id, result: 'payment-key-mismatch' };
  }
  const at = now();
  if (payment.status === 'DONE') {
    const r = await settlePaid(store, order, payment, at);
    return { orderId: order.id, result: r.ok ? 'paid-synced' : 'unchanged' };
  }
  if (payment.status === 'CANCELED' || payment.status === 'PARTIAL_CANCELED') {
    const canceledAmount = (payment.totalAmount || 0) - (payment.balanceAmount || 0);
    const full = payment.status === 'CANCELED' || payment.balanceAmount === 0;
    const r = await store.updateBookOrderIf(order.id, AFTER_PAYMENT, (o) => {
      const patch = { payment: { canceledAmount } };
      if (full && o.status !== 'refunded' && o.status !== 'cancelled') {
        patch.status = 'cancelled';
        patch.cancelledAt = at;
        patch.statusHistory = history(o, 'cancelled', at);
      }
      return patch;
    });
    return { orderId: order.id, result: r.ok ? 'cancel-synced' : 'unchanged' };
  }
  return { orderId: order.id, result: `ignored-${payment.status}` };
}

/** 24시간 지난 awaitingFile·pendingPayment → expired + 인쇄 파일 삭제 + 쿠폰 예약 풀기. */
async function expireBookOrders({ store, files, now = () => new Date() }) {
  const at = now();
  const cutoff = new Date(at.getTime() - PENDING_EXPIRE_MS);
  let expired = 0;
  for (const status of ['awaitingFile', 'pendingPayment']) {
    for (const id of await store.findBookOrderIdsByStatusBefore(status, cutoff)) {
      const r = await store.updateBookOrderIf(id, [status], (o) => ({ status: 'expired', expiredAt: at, statusHistory: history(o, 'expired', at) }));
      if (!r.ok) continue;
      expired++;
      await files.deletePrefix(uploadPrefix(r.order.uid, id));
      if (r.order.couponCode) await store.releaseCoupon(r.order.couponCode, id);
    }
  }
  return { expired };
}

/** 인쇄 파일 지우기 — 배송 완료 30일 뒤, 취소·환불 7일 뒤(개인정보처리방침 3항). */
async function purgeBookPrintFiles({ store, files, now = () => new Date() }) {
  const at = now();
  let purged = 0;
  const plans = [
    ['delivered', 'deliveredAt', PURGE_DELIVERED_MS],
    ['cancelled', 'cancelledAt', PURGE_CLOSED_MS],
    ['refunded', 'refundedAt', PURGE_CLOSED_MS],
  ];
  for (const [status, field, age] of plans) {
    for (const { id, order } of await store.findBookOrdersByStatus(status)) {
      if (order.filesPurgedAt) continue;
      const when = toDate(order[field]) || toDate(order.updatedAt);
      if (!when || at.getTime() - when.getTime() < age) continue;
      await files.deletePrefix(uploadPrefix(order.uid, id));
      const r = await store.updateBookOrderIf(id, [status], { filesPurgedAt: at });
      if (r.ok) purged++;
    }
  }
  return { purged };
}

/** 탈퇴 뒤 — 배송이 끝난 책 주문의 배송지를 줄이고, 남은 인쇄 파일은 바로 지운다. */
async function redactBookOrdersForDeletedUser(uid, { store, files }) {
  const ids = await store.findBookOrderIdsByUid(uid);
  let redacted = 0;
  for (const id of ids) {
    const r = await store.updateBookOrderIf(id, FINISHED, (o) =>
      o.shipping && o.shipping.redacted ? null : { shipping: redactedAddress(o.shipping), uidDeleted: true },
    );
    if (r.ok) redacted++;
  }
  await files.deletePrefix(`book_print/${uid}/`);
  return { redacted, total: ids.length };
}

module.exports = {
  loadSwitch,
  couponProblem,
  normalizeCouponCode,
  quoteBookOrder,
  createBookOrder,
  markBookFileUploaded,
  confirmBookPayment,
  cancelBookOrder,
  handleBookPayment,
  expireBookOrders,
  purgeBookPrintFiles,
  redactBookOrdersForDeletedUser,
  pdfPageCount,
  COUPON_RE,
  uploadPrefix,
};
