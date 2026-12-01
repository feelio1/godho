'use strict';

/**
 * 쇼핑 가격 계산 — lib/shop/pricing.dart를 그대로 옮긴 순수 함수.
 * 두 구현이 같은 답을 내는지는 공용 픽스처(test/fixtures/pricing_cases.json)로
 * Dart 테스트와 이 쪽 테스트가 같이 확인한다. 규칙을 바꾸면 둘 다 바꾼다.
 *
 * - 판매자별로 묶는다.
 * - 일반(standard) 줄 소계로만 무료배송(freeOver)을 판정, 아니면 기본 배송비.
 * - 따로 배송(bulky): 서로 다른 상품 1종마다 bulkyFee(무료배송 기준과 무관).
 * - 제주면 묶음당 extraJejuFee 1회.
 */

/** 판매가 — 할인가가 있으면 할인가(Dart Product.displayPrice). */
function displayPrice(product) {
  return product.salePrice != null ? product.salePrice : product.price || 0;
}

function minQtyOf(product) {
  const v = product.minQty;
  return typeof v === 'number' && v >= 1 ? Math.floor(v) : 1;
}

function isBulky(product) {
  return product.shippingClass === 'bulky';
}

function findOption(product, optionId) {
  if (optionId == null) return null;
  return (product.options || []).find((o) => o.id === optionId) || null;
}

/**
 * 한 줄의 문제 — 없으면 null. 서버는 이 이유로 주문을 거부하고,
 * 앱(Dart summarizeCart)은 이런 줄을 합계에서 조용히 뺀다.
 */
function lineProblem(line, products, sellers) {
  const product = products[line.productId];
  if (!product) return 'unavailable';
  if (product.status === 'soldout') return 'sold-out';
  if (product.status !== 'active') return 'unavailable';
  const seller = sellers[product.sellerId];
  if (!seller || seller.status !== 'active') return 'unavailable';
  if (!Number.isInteger(line.quantity) || line.quantity < 1) return 'invalid-quantity';
  if (line.optionId != null) {
    const option = findOption(product, line.optionId);
    if (!option) return 'unavailable';
    if (option.soldOut) return 'option-sold-out';
  } else if ((product.options || []).length > 0) {
    return 'option-required';
  }
  if (line.quantity < minQtyOf(product)) return 'min-qty';
  return null;
}

function unitPrice(product, option) {
  return displayPrice(product) + ((option && option.extraPrice) || 0);
}

/** 판매자 한 곳의 배송비(Dart sellerShipping). */
function sellerShipping(shipping, lines, isJeju) {
  const policy = shipping || {};
  const standard = lines.filter((l) => !isBulky(l.product));
  let standardFee = 0;
  if (standard.length > 0) {
    const subtotal = standard.reduce((sum, l) => sum + l.lineTotal, 0);
    const freeOver = policy.freeOver;
    const isFree = freeOver != null && subtotal >= freeOver;
    standardFee = isFree ? 0 : policy.baseFee || 0;
  }
  const bulkyKinds = new Set(lines.filter((l) => isBulky(l.product)).map((l) => l.productId)).size;
  const bulkyFee = bulkyKinds * (policy.bulkyFee || 0);
  const jejuFee = isJeju ? policy.extraJejuFee || 0 : 0;
  return { total: standardFee + bulkyFee + jejuFee, bulkyFee, bulkyKinds };
}

/**
 * 장바구니 합계(Dart summarizeCart) — 살 수 없는 줄은 뺀다.
 * lines: [{ productId, optionId?, quantity }]
 * products/sellers: id → Firestore 문서 데이터
 */
function summarizeCart(lines, { products, sellers, isJeju = false }) {
  const priced = [];
  for (const line of lines) {
    if (lineProblem(line, products, sellers) !== null) continue;
    const product = products[line.productId];
    const option = findOption(product, line.optionId);
    const unit = unitPrice(product, option);
    priced.push({
      productId: line.productId,
      product,
      option,
      quantity: line.quantity,
      unitPrice: unit,
      lineTotal: unit * line.quantity,
    });
  }
  const bySeller = new Map();
  for (const l of priced) {
    const key = l.product.sellerId;
    if (!bySeller.has(key)) bySeller.set(key, []);
    bySeller.get(key).push(l);
  }
  const groups = [];
  let itemsTotal = 0;
  let shippingTotal = 0;
  for (const [sellerId, sellerLines] of bySeller) {
    const subtotal = sellerLines.reduce((sum, l) => sum + l.lineTotal, 0);
    const seller = sellers[sellerId];
    const shipping = seller ? sellerShipping(seller.shipping, sellerLines, isJeju) : { total: 0, bulkyFee: 0, bulkyKinds: 0 };
    groups.push({ sellerId, lines: sellerLines, subtotal, shippingFee: shipping.total });
    itemsTotal += subtotal;
    shippingTotal += shipping.total;
  }
  return { groups, itemsTotal, shippingTotal, grandTotal: itemsTotal + shippingTotal };
}

/** 제주 판정(Dart ShippingAddress.isJeju와 같은 규칙). */
function isJejuAddress(address) {
  return String(address.address1 || '').includes('제주') || String(address.zip || '').startsWith('63');
}

module.exports = { displayPrice, lineProblem, sellerShipping, summarizeCart, isJejuAddress, findOption };
