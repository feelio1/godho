'use strict';

/** 배송이 끝난 주문 — 탈퇴 뒤 배송지를 줄여도 되는 상태. */
const FINISHED = ['delivered', 'cancelled', 'refunded', 'returned', 'expired'];

/** "김구름" → "김*름", "김구" → "김*". */
function maskName(name) {
  const chars = Array.from(String(name || ''));
  if (chars.length <= 1) return chars.length ? '*' : '';
  if (chars.length === 2) return `${chars[0]}*`;
  return chars[0] + '*'.repeat(chars.length - 2) + chars[chars.length - 1];
}

/** 전화는 뒤 4자리만 — "010-1234-5678" → "****5678". */
function maskPhone(phone) {
  const digits = String(phone || '').replace(/[^0-9]/g, '');
  return digits.length >= 4 ? `****${digits.slice(-4)}` : '';
}

/** 기본 주소는 시·도와 시·군·구까지만. */
function shortenAddress(address1) {
  return String(address1 || '').trim().split(/\s+/).slice(0, 2).join(' ');
}

function redactedAddress(a) {
  const src = a || {};
  return {
    name: maskName(src.name),
    phone: maskPhone(src.phone),
    zip: String(src.zip || ''),
    address1: shortenAddress(src.address1),
    address2: '',
    memo: '',
    redacted: true,
  };
}

/**
 * 회원 탈퇴 뒤(8차 T-9): 주문 문서는 지우지 않고(전자상거래법상 계약·결제 기록
 * 5년 보관) 배송이 끝난 주문의 배송지만 줄인다. 진행 중 주문은 배송을 위해
 * 그대로 둔다(앱이 탈퇴 전에 막지만, 혹시 남아 있어도 배송은 이어져야 한다).
 */
async function redactOrdersForDeletedUser(uid, { store }) {
  const ids = await store.findOrderIdsByUid(uid);
  let redacted = 0;
  for (const id of ids) {
    const r = await store.updateOrderIf(id, FINISHED, (o) =>
      o.shippingAddress && o.shippingAddress.redacted ? null : { shippingAddress: redactedAddress(o.shippingAddress), uidDeleted: true },
    );
    if (r.ok) redacted++;
  }
  return { redacted, total: ids.length };
}

module.exports = { redactOrdersForDeletedUser, redactedAddress, maskName, maskPhone, FINISHED };
