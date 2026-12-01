'use strict';

/**
 * 그림일기 책 가격 계산(9차) — Firestore config/book_pricing을 읽어 서버가 계산한다. 앱(Dart
 * lib/diary_book/order/book_pricing.dart)은 화면 미리보기용으로 같은 규칙을 쓰고, 두 구현이
 * test/fixtures/book_pricing_cases.json으로 같은 값을 내는지 확인한다. 최종 금액은 늘 서버.
 *
 * - 쪽수에 맞는 첫 구간(pageCount <= maxPages)의 가격, 구간이 없으면 그 제본은 주문 불가.
 * - 한 권 더: extraCopyPrice × (copies - 1), null이면 1권만.
 * - 배송비는 주문당 1회, 제주·도서(address1에 "제주" 또는 우편번호 63)는 remoteExtraFee 1회.
 * - 무료 제작권 쿠폰: 책 1권 값(+ includesShipping이면 배송비·도서 추가) 만큼 뺀다. 한 권 더는 그대로.
 */

const BINDINGS = ['saddle', 'perfect'];
const MAX_COPIES = 5;

const int = (v) => Number.isInteger(v) && v >= 0;

/** 가격표 형식 검사 — 맞으면 정리된 값, 틀리면 null(주문 닫힘). */
function parsePricing(raw) {
  if (!raw || typeof raw !== 'object' || raw.currency !== 'KRW') return null;
  if (!int(raw.shippingFee) || !int(raw.remoteExtraFee)) return null;
  const bindings = {};
  for (const name of BINDINGS) {
    const b = raw.bindings && raw.bindings[name];
    if (!b || typeof b !== 'object') return null;
    if (typeof b.enabled !== 'boolean' || typeof b.label !== 'string' || typeof b.printer !== 'string') return null;
    if (!Array.isArray(b.tiers) || b.tiers.length === 0) return null;
    let prev = 0;
    for (const t of b.tiers) {
      if (!t || !Number.isInteger(t.maxPages) || t.maxPages <= prev || !Number.isInteger(t.price) || t.price <= 0) return null;
      prev = t.maxPages;
    }
    if (!(b.extraCopyPrice === null || b.extraCopyPrice === undefined || (Number.isInteger(b.extraCopyPrice) && b.extraCopyPrice > 0))) return null;
    bindings[name] = {
      enabled: b.enabled,
      label: b.label,
      printer: b.printer,
      tiers: b.tiers.map((t) => ({ maxPages: t.maxPages, price: t.price })),
      extraCopyPrice: b.extraCopyPrice == null ? null : b.extraCopyPrice,
    };
  }
  const print = raw.print || {};
  const perfect = print.perfect || {};
  if (typeof perfect.spineMmPerPage !== 'number' || perfect.spineMmPerPage <= 0) return null;
  if (typeof perfect.spineMmBase !== 'number' || perfect.spineMmBase < 0) return null;
  const separateCover = (print.saddle || {}).separateCover;
  if (separateCover !== undefined && typeof separateCover !== 'boolean') return null;
  return {
    currency: 'KRW',
    shippingFee: raw.shippingFee,
    remoteExtraFee: raw.remoteExtraFee,
    leadTimeText: typeof raw.leadTimeText === 'string' && raw.leadTimeText.trim() ? raw.leadTimeText.trim() : null,
    bindings,
    print: {
      saddle: { separateCover: separateCover === true },
      perfect: { spineMmPerPage: perfect.spineMmPerPage, spineMmBase: perfect.spineMmBase },
    },
  };
}

/** 제본 쪽수 규칙 — 중철 4의 배수 ≤64, 무선 짝수 ≤120, 둘 다 4쪽 이상. 문제 없으면 null. */
function pageRuleProblem(binding, pageCount) {
  if (!BINDINGS.includes(binding)) return 'binding';
  if (!Number.isInteger(pageCount) || pageCount < 4) return 'page-count';
  if (binding === 'saddle' && (pageCount % 4 !== 0 || pageCount > 64)) return 'page-count';
  if (binding === 'perfect' && (pageCount % 2 !== 0 || pageCount > 120)) return 'page-count';
  return null;
}

/** 쿠폰이 이 주문에 맞는지(형식 조건만 — 사용·예약·만료는 호출부). 문제 없으면 null. */
function couponConditionProblem(coupon, binding, pageCount) {
  if (!coupon || coupon.type !== 'free_book') return 'coupon-invalid';
  if (coupon.binding !== 'any' && coupon.binding !== binding) return 'coupon-binding';
  if (Number.isInteger(coupon.maxPages) && pageCount > coupon.maxPages) return 'coupon-pages';
  return null;
}

/**
 * 금액 내역 — 주문할 수 없으면 { problem }, 아니면 { amounts: { book, extraCopies, shipping, remote,
 * coupon(0 또는 음수), total } }. coupon은 조건을 이미 통과한 쿠폰(또는 null).
 */
function quoteBook(pricing, { binding, pageCount, copies, isRemote, coupon = null }) {
  if (!pricing) return { problem: 'pricing' };
  const pageProblem = pageRuleProblem(binding, pageCount);
  if (pageProblem) return { problem: pageProblem };
  const b = pricing.bindings[binding];
  if (!b.enabled) return { problem: 'binding-disabled' };
  const tier = b.tiers.find((t) => pageCount <= t.maxPages);
  if (!tier) return { problem: 'page-count' };
  if (!Number.isInteger(copies) || copies < 1 || copies > MAX_COPIES) return { problem: 'copies' };
  if (copies > 1 && b.extraCopyPrice == null) return { problem: 'copies' };
  const book = tier.price;
  const extraCopies = copies > 1 ? b.extraCopyPrice * (copies - 1) : 0;
  const shipping = pricing.shippingFee;
  const remote = isRemote ? pricing.remoteExtraFee : 0;
  let couponAmount = 0;
  if (coupon) {
    if (couponConditionProblem(coupon, binding, pageCount)) return { problem: couponConditionProblem(coupon, binding, pageCount) };
    couponAmount = -(book + (coupon.includesShipping ? shipping + remote : 0));
  }
  const total = book + extraCopies + shipping + remote + couponAmount;
  return { amounts: { book, extraCopies, shipping, remote, coupon: couponAmount, total } };
}

/** 토스 주문명 — "그림일기 공책 (중철 40쪽)" + " 외 n권". */
function bookOrderName(pricing, binding, pageCount, copies) {
  const label = pricing.bindings[binding].label;
  const kind = binding === 'saddle' ? '중철' : '무선';
  return `${label} (${kind} ${pageCount}쪽)${copies > 1 ? ` 외 ${copies - 1}권` : ''}`;
}

module.exports = { parsePricing, pageRuleProblem, couponConditionProblem, quoteBook, bookOrderName, MAX_COPIES, BINDINGS };
