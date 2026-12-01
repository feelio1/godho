'use strict';

const { ShopError } = require('./errors');
const { summarizeCart, lineProblem, isJejuAddress, findOption } = require('./pricing');

const MAX_LINES = 50;
const MAX_QUANTITY = 999;
const ORDER_NAME_MAX = 100;

function str(v) {
  return typeof v === 'string' ? v.trim() : '';
}

/** 배송지 기본 검증 — 정리된 배송지를 돌려주고, 문제가 있으면 ShopError. */
function normalizeAddress(raw) {
  const a = raw && typeof raw === 'object' ? raw : {};
  const address = {
    name: str(a.name),
    phone: str(a.phone),
    zip: str(a.zip),
    address1: str(a.address1),
    address2: str(a.address2),
    memo: str(a.memo),
  };
  const digits = address.phone.replace(/[^0-9]/g, '');
  if (!address.name || address.name.length > 50) throw new ShopError('invalid-argument', 'address-name');
  if (!/^[0-9+\-\s()]+$/.test(address.phone) || digits.length < 9 || digits.length > 11) {
    throw new ShopError('invalid-argument', 'address-phone');
  }
  if (!/^[0-9]{5}$/.test(address.zip)) throw new ShopError('invalid-argument', 'address-zip');
  if (!address.address1 || address.address1.length > 200) throw new ShopError('invalid-argument', 'address-address1');
  if (address.address2.length > 200) throw new ShopError('invalid-argument', 'address-address2');
  if (address.memo.length > 200) throw new ShopError('invalid-argument', 'address-memo');
  return address;
}

/** 주문 줄 입력 검증 — [{ productId, optionId|null, quantity }]. */
function normalizeItems(raw) {
  if (!Array.isArray(raw) || raw.length === 0 || raw.length > MAX_LINES) {
    throw new ShopError('invalid-argument', 'items');
  }
  return raw.map((item) => {
    const productId = str(item && item.productId);
    const optionId = item && item.optionId != null ? str(item.optionId) : null;
    const quantity = item && item.quantity;
    if (!productId || (optionId !== null && !optionId)) throw new ShopError('invalid-argument', 'items');
    if (!Number.isInteger(quantity) || quantity < 1 || quantity > MAX_QUANTITY) {
      throw new ShopError('invalid-argument', 'invalid-quantity');
    }
    return { productId, optionId, quantity };
  });
}

/** 토스 주문명 — "첫 상품 이름" 또는 "첫 상품 이름 외 n건", 100자 이내. */
function buildOrderName(names) {
  const first = names[0] || '주문 상품';
  const suffix = names.length > 1 ? ` 외 ${names.length - 1}건` : '';
  const room = ORDER_NAME_MAX - suffix.length;
  const head = Array.from(first).length > room ? Array.from(first).slice(0, room - 1).join('') + '…' : first;
  return head + suffix;
}

/**
 * 쇼핑 주문을 서버가 만든다. 앱이 보낸 금액은 받지도 않는다 — products·
 * sellers를 다시 읽어 lib/shop/pricing.dart와 같은 규칙으로 계산한다.
 * 살 수 없는 줄(품절·비공개·옵션 품절·최소 수량 미달)이 하나라도 있으면
 * 주문을 거부한다(앱은 그런 줄을 이미 빼고 보낸다).
 *
 * deps.store: { getProducts(ids), getSellers(ids), createOrder(doc) → id }
 */
async function createShopOrder({ uid, data }, { store }) {
  if (!uid) throw new ShopError('unauthenticated', 'login-required');
  const lines = normalizeItems(data && data.items);
  const shippingAddress = normalizeAddress(data && data.shippingAddress);

  const products = await store.getProducts([...new Set(lines.map((l) => l.productId))]);
  const sellerIds = [...new Set(Object.values(products).map((p) => p.sellerId).filter(Boolean))];
  const sellers = await store.getSellers(sellerIds);

  for (const line of lines) {
    const problem = lineProblem(line, products, sellers);
    if (problem) throw new ShopError('failed-precondition', problem, undefined, { productId: line.productId });
  }

  const summary = summarizeCart(lines, { products, sellers, isJeju: isJejuAddress(shippingAddress) });
  if (summary.grandTotal <= 0) throw new ShopError('failed-precondition', 'empty-order');

  const items = summary.groups.flatMap((g) =>
    g.lines.map((l) => {
      const option = findOption(l.product, l.option && l.option.id);
      return {
        productId: l.productId,
        sellerId: l.product.sellerId,
        nameSnapshot: l.product.name || '',
        optionId: option ? option.id : null,
        optionName: option ? option.name : null,
        unitPrice: l.unitPrice,
        quantity: l.quantity,
        lineTotal: l.lineTotal,
      };
    }),
  );
  const shippingFees = Object.fromEntries(summary.groups.map((g) => [g.sellerId, g.shippingFee]));
  const orderName = buildOrderName(items.map((i) => i.nameSnapshot));

  const orderId = await store.createOrder({
    uid,
    kind: 'shop',
    status: 'pendingPayment',
    items,
    shippingFees,
    itemsTotal: summary.itemsTotal,
    shippingTotal: summary.shippingTotal,
    grandTotal: summary.grandTotal,
    orderName,
    shippingAddress,
  });
  return { orderId, amount: summary.grandTotal, orderName };
}

module.exports = { createShopOrder, normalizeAddress, normalizeItems, buildOrderName };
