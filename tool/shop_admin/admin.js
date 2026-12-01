#!/usr/bin/env node
'use strict';

/**
 * 펫클 쇼핑 주문 관리 도구(8차 T-8) — 운영자 PC에서 실행. 사용법은 README.md.
 *
 * firebase-admin은 functions/ 폴더의 것을 그대로 쓴다(같은 Firestore 트랜잭션 규칙·
 * 토스 클라이언트 재사용) — 먼저 `cd functions && npm install`.
 * 서비스 계정 파일은 저장소 밖에 두고 GOOGLE_APPLICATION_CREDENTIALS로 가리킨다.
 * 환불은 TOSS_SECRET_KEY 환경 변수로만(파일·인자로 받지 않는다).
 */
const path = require('path');
const { createRequire } = require('module');

const functionsDir = path.join(__dirname, '..', '..', 'functions');
const fnRequire = createRequire(path.join(functionsDir, 'package.json'));
const { initializeApp, applicationDefault } = fnRequire('firebase-admin/app');
const { getFirestore } = fnRequire('firebase-admin/firestore');
const { firestoreStore } = require(path.join(functionsDir, 'src', 'store'));
const { tossClient } = require(path.join(functionsDir, 'src', 'toss'));
const { checkTransition, planRefund, refundIdempotencyKey, listLine } = require('./lib');

function usage() {
  console.log(`사용법:
  node tool/shop_admin/admin.js list [status]
  node tool/shop_admin/admin.js show <orderId>
  node tool/shop_admin/admin.js prepare <orderId>
  node tool/shop_admin/admin.js ship <orderId> <carrier> <trackingNo>
  node tool/shop_admin/admin.js deliver <orderId>
  node tool/shop_admin/admin.js refund <orderId> [amount] --reason "사유"`);
}

function argValue(args, name) {
  const i = args.indexOf(name);
  return i >= 0 ? args[i + 1] : undefined;
}

async function main() {
  const [command, ...args] = process.argv.slice(2);
  if (!command) return usage();
  if (!process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    throw new Error('GOOGLE_APPLICATION_CREDENTIALS에 서비스 계정 파일 경로(저장소 밖)를 넣어 주세요.');
  }
  initializeApp({ credential: applicationDefault() });
  const db = getFirestore();
  const store = firestoreStore(db);

  if (command === 'list') {
    let q = db.collection('orders');
    if (args[0]) q = q.where('status', '==', args[0]);
    const snap = await q.orderBy('createdAt', 'desc').limit(50).get();
    for (const doc of snap.docs) {
      const data = doc.data();
      console.log(listLine({ id: doc.id, ...data, createdAt: data.createdAt && data.createdAt.toDate() }));
    }
    if (snap.empty) console.log('(주문 없음)');
    return;
  }

  const orderId = args[0];
  if (!orderId) return usage();
  const order = await store.getOrder(orderId);
  if (!order) throw new Error(`주문이 없어요: ${orderId}`);

  if (command === 'show') {
    // 공급사 발주에 필요한 상품·옵션·수량·배송지 전체는 여기서만 보여 준다.
    const { shippingAddress: a = {} } = order;
    console.log(`주문 ${order.id}  상태 ${order.status}${order.needsReview ? '  [확인 필요]' : ''}`);
    console.log(`금액 ${order.grandTotal}원 (상품 ${order.itemsTotal} + 배송 ${order.shippingTotal})`);
    for (const i of order.items || []) {
      console.log(`  - ${i.nameSnapshot}${i.optionName ? ` [${i.optionName}]` : ''} × ${i.quantity}  ${i.lineTotal}원  (${i.productId})`);
    }
    console.log(`받는 분 ${a.name} / ${a.phone}`);
    console.log(`주소 (${a.zip}) ${a.address1} ${a.address2 || ''}`);
    if (a.memo) console.log(`메모 ${a.memo}`);
    if (order.payment) {
      const p = order.payment;
      console.log(`결제 ${p.method || '-'} ${p.totalAmount || '-'}원, 취소 ${p.canceledAmount || 0}원`);
    }
    if (order.shipments) console.log(`송장 ${JSON.stringify(order.shipments)}`);
    return;
  }

  if (command === 'prepare' || command === 'deliver') {
    const to = checkTransition(command, order.status);
    const r = await store.updateOrderIf(orderId, [order.status], { status: to, [`${to}At`]: new Date() });
    if (!r.ok) throw new Error('그사이 상태가 바뀌었어요. 다시 확인해 주세요.');
    console.log(`${orderId}: ${order.status} → ${to}`);
    return;
  }

  if (command === 'ship') {
    const [, carrier, trackingNo] = args;
    if (!carrier || !trackingNo) return usage();
    const to = checkTransition('ship', order.status);
    const sellerIds = Object.keys(order.shippingFees || {});
    const shipments = Object.fromEntries(sellerIds.map((id) => [id, { carrier, trackingNo, shippedAt: new Date() }]));
    const r = await store.updateOrderIf(orderId, [order.status], { status: to, shipments });
    if (!r.ok) throw new Error('그사이 상태가 바뀌었어요. 다시 확인해 주세요.');
    console.log(`${orderId}: ${order.status} → ${to} (${carrier} ${trackingNo})`);
    return;
  }

  if (command === 'refund') {
    const reason = argValue(args, '--reason');
    if (!reason) throw new Error('--reason "사유"를 적어 주세요(토스 취소 사유로 남아요).');
    const amountArg = args[1] && !args[1].startsWith('--') ? Number(args[1]) : undefined;
    const plan = planRefund(order, amountArg);
    const secretKey = process.env.TOSS_SECRET_KEY;
    if (!secretKey) throw new Error('TOSS_SECRET_KEY 환경 변수가 없어요.');
    const toss = tossClient({ secretKey });
    const canceledBefore = (order.payment && order.payment.canceledAmount) || 0;
    const payment = await toss.cancel(
      order.payment.paymentKey,
      { cancelReason: reason, cancelAmount: plan.full && canceledBefore === 0 ? undefined : plan.amount },
      refundIdempotencyKey(orderId, canceledBefore, plan.amount),
    );
    const canceledAmount = payment.totalAmount - (payment.balanceAmount || 0);
    const patch = { payment: { canceledAmount, canceledAt: new Date() }, refundReason: reason };
    if (canceledAmount >= payment.totalAmount) patch.status = 'refunded';
    const r = await store.updateOrderIf(orderId, [order.status], patch);
    if (!r.ok) await store.updateOrderIf(orderId, [r.order ? r.order.status : order.status], { ...patch, needsReview: true });
    console.log(`${orderId}: ${plan.amount}원 환불(누적 ${canceledAmount}/${payment.totalAmount}원)${patch.status ? ' → refunded' : ''}`);
    return;
  }

  usage();
}

main().catch((e) => {
  console.error(`오류: ${e.message}`);
  process.exit(1);
});
