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
const { getStorage } = fnRequire('firebase-admin/storage');
const fs = require('fs');
const { firestoreStore, bookStore } = require(path.join(functionsDir, 'src', 'store'));
const { parsePricing } = require(path.join(functionsDir, 'src', 'book_pricing'));
const bookLib = require('./book_lib');
const { tossClient } = require(path.join(functionsDir, 'src', 'toss'));
const { checkTransition, planRefund, refundIdempotencyKey, listLine } = require('./lib');

function usage() {
  console.log(`사용법:
  node tool/shop_admin/admin.js list [status]
  node tool/shop_admin/admin.js show <orderId>
  node tool/shop_admin/admin.js prepare <orderId>
  node tool/shop_admin/admin.js ship <orderId> <carrier> <trackingNo>
  node tool/shop_admin/admin.js deliver <orderId>
  node tool/shop_admin/admin.js refund <orderId> [amount] --reason "사유"

그림일기 책(9차):
  node tool/shop_admin/admin.js book list [status]
  node tool/shop_admin/admin.js book show <id>
  node tool/shop_admin/admin.js book download <id> [dir]
  node tool/shop_admin/admin.js book printing <id>
  node tool/shop_admin/admin.js book ship <id> <carrier> <trackingNo>
  node tool/shop_admin/admin.js book deliver <id>
  node tool/shop_admin/admin.js book reprint <id> "사유"
  node tool/shop_admin/admin.js book refund <id> [amount] --reason "사유"
  node tool/shop_admin/admin.js coupon-create --binding saddle --max-pages 64 --expires 2027-03-31 --count 3 --note "메모"
  node tool/shop_admin/admin.js coupon-list
  node tool/shop_admin/admin.js coupon-show <code>
  node tool/shop_admin/admin.js book-pricing-set <가격표 json>`);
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

  if (command === 'book') return bookCommand(db, args);
  if (command.startsWith('coupon-')) return couponCommand(db, command, args);
  if (command === 'book-pricing-set') return pricingSet(db, args[0]);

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

// ── 그림일기 책(9차) ─────────────────────────────────────────────────

function bucket() {
  // 기본 버킷 이름 — FIREBASE_STORAGE_BUCKET이 있으면 그것, 없으면 서비스 계정의 프로젝트 id로.
  if (process.env.FIREBASE_STORAGE_BUCKET) return getStorage().bucket(process.env.FIREBASE_STORAGE_BUCKET);
  const key = JSON.parse(fs.readFileSync(process.env.GOOGLE_APPLICATION_CREDENTIALS, 'utf8'));
  return getStorage().bucket(`${key.project_id}.firebasestorage.app`);
}

const history = (o, status, at) => [...(o.statusHistory || []), { status, at }];

async function bookCommand(db, args) {
  const [sub, id, ...rest] = args;
  const store = bookStore(db);
  if (sub === 'list') {
    let q = db.collection('book_orders');
    if (id) q = q.where('status', '==', id);
    const snap = await q.orderBy('createdAt', 'desc').limit(50).get();
    for (const doc of snap.docs) {
      const d = doc.data();
      console.log(bookLib.bookListLine({ id: doc.id, ...d, createdAt: d.createdAt && d.createdAt.toDate() }));
    }
    if (snap.empty) console.log('(책 주문 없음)');
    return;
  }
  if (!id) return usage();
  const order = await store.getBookOrder(id);
  if (!order) throw new Error(`책 주문이 없어요: ${id}`);

  if (sub === 'show') {
    // 인쇄소 발주에 필요한 받는 분·주소·연락처 전체는 여기서만.
    const a = order.shipping || {};
    const printer = order.printer === 'booktory' ? '북토리(한국학술정보)' : order.printer === 'wowpress' ? '와우프레스' : order.printer;
    console.log(`책 주문 ${order.id}  상태 ${order.status}${order.needsReview ? '  [확인 필요]' : ''}`);
    console.log(`제본 ${order.binding === 'saddle' ? '중철' : '무선'} ${order.pageCount}쪽 × ${order.copies}권  인쇄소 ${printer}`);
    console.log(`기간 ${order.diaryRange && order.diaryRange.from} ~ ${order.diaryRange && order.diaryRange.to}  반려동물 ${order.petName}`);
    console.log(`금액 ${JSON.stringify(order.amounts)}  결제 ${order.paidBy || '-'}${order.couponCode ? `  쿠폰 ${order.couponCode}` : ''}`);
    console.log(`받는 분 ${a.name} / ${a.phone}`);
    console.log(`주소 (${a.zip}) ${a.address1} ${a.address2 || ''}`);
    if (a.memo) console.log(`메모 ${a.memo}`);
    console.log(`파일 ${JSON.stringify(order.files || {})}`);
    if (order.trackingNo) console.log(`송장 ${order.carrier} ${order.trackingNo}`);
    return;
  }

  if (sub === 'download') {
    const dir = rest[0] || path.join(process.cwd(), 'book_print', id);
    fs.mkdirSync(dir, { recursive: true });
    const prefix = `book_print/${order.uid}/${id}/`;
    for (const name of ['interior.pdf', 'cover.pdf']) {
      const file = bucket().file(prefix + name);
      const [exists] = await file.exists();
      if (!exists) continue;
      const out = path.join(dir, name);
      await file.download({ destination: out });
      console.log(`받음 ${out}`);
    }
    return;
  }

  if (['printing', 'ship', 'deliver', 'reprint'].includes(sub)) {
    const t = bookLib.checkBookTransition(sub, order.status);
    const at = new Date();
    const patch = { status: t.to, [t.at]: at };
    if (sub === 'ship') {
      const [carrier, trackingNo] = rest;
      if (!carrier || !trackingNo) return usage();
      Object.assign(patch, { carrier, trackingNo });
    }
    if (sub === 'reprint') {
      if (!rest[0]) throw new Error('book reprint <id> "사유" — 사유를 적어 주세요');
      patch.reprintReason = rest[0];
    }
    const r = await store.updateBookOrderIf(id, [order.status], (o) => ({ ...patch, statusHistory: history(o, t.to, at) }));
    if (!r.ok) throw new Error('그사이 상태가 바뀌었어요. 다시 확인해 주세요.');
    console.log(`${id}: ${order.status} → ${t.to}`);
    return;
  }

  if (sub === 'refund') {
    const reason = argValue(rest, '--reason');
    if (!reason) throw new Error('--reason "사유"를 적어 주세요.');
    const amountArg = rest[0] && !rest[0].startsWith('--') ? Number(rest[0]) : undefined;
    const plan = bookLib.planBookRefund(order, amountArg);
    const at = new Date();
    let patch = { refundReason: reason };
    if (plan.toss) {
      const secretKey = process.env.TOSS_SECRET_KEY;
      if (!secretKey) throw new Error('TOSS_SECRET_KEY 환경 변수가 없어요.');
      const payment = await tossClient({ secretKey }).cancel(
        order.payment.paymentKey,
        { cancelReason: reason, cancelAmount: plan.full && plan.canceledBefore === 0 ? undefined : plan.amount },
        `refund-${id}-${plan.canceledBefore}-${plan.amount}`,
      );
      const canceledAmount = payment.totalAmount - (payment.balanceAmount || 0);
      patch.payment = { canceledAmount, canceledAt: at };
      if (canceledAmount >= payment.totalAmount) Object.assign(patch, { status: 'refunded', refundedAt: at });
    } else {
      Object.assign(patch, { status: 'refunded', refundedAt: at });
    }
    const r = await store.updateBookOrderIf(id, [order.status], (o) =>
      patch.status ? { ...patch, statusHistory: history(o, 'refunded', at) } : patch,
    );
    if (!r.ok) {
      // 토스는 취소됐는데 그사이 상태가 바뀌었다 — 상태는 두고 운영자 확인 표시.
      const { status: _ignored, refundedAt: _at, ...rest } = patch;
      await store.updateBookOrderIf(id, [r.order ? r.order.status : order.status], { ...rest, needsReview: true });
    }
    console.log(`${id}: ${plan.toss ? `${plan.amount}원 환불` : '쿠폰 주문 — 결제 취소 없이'}${patch.status ? ' → refunded' : ''}`);
    return;
  }
  usage();
}

async function couponCommand(db, command, args) {
  const coupons = db.collection('book_coupons');
  if (command === 'coupon-create') {
    const doc = bookLib.couponDocFromArgs({
      binding: argValue(args, '--binding'),
      maxPages: argValue(args, '--max-pages'),
      expires: argValue(args, '--expires'),
      note: argValue(args, '--note'),
    });
    const count = Number(argValue(args, '--count') || 1);
    if (!Number.isInteger(count) || count < 1 || count > 100) throw new Error('--count는 1~100');
    const made = [];
    while (made.length < count) {
      const code = bookLib.newCouponCode();
      try {
        await coupons.doc(code).create({ ...doc, createdAt: new Date() });
        made.push(code);
      } catch (e) {
        if (!String(e.message).includes('ALREADY_EXISTS') && e.code !== 6) throw e; // 같은 코드가 있으면 다시 뽑기
      }
    }
    console.log(made.join('\n'));
    return;
  }
  if (command === 'coupon-list') {
    const snap = await coupons.limit(200).get();
    for (const d of snap.docs) {
      const c = d.data();
      const state = c.usedBy ? `사용됨(${c.orderId})` : c.reservedBy ? `예약 중(${c.reservedBy})` : '미사용';
      const exp = c.expiresAt && c.expiresAt.toDate ? c.expiresAt.toDate().toISOString().slice(0, 10) : '-';
      console.log(`${d.id}  ${c.binding} ${c.maxPages || '-'}쪽  ~${exp}  ${state}  ${c.note || ''}`);
    }
    if (snap.empty) console.log('(쿠폰 없음)');
    return;
  }
  if (command === 'coupon-show') {
    const code = String(args[0] || '').toUpperCase();
    if (!bookLib.COUPON_RE.test(code)) throw new Error('쿠폰 코드 형식이 아니에요(대문자·숫자 10자리)');
    const snap = await coupons.doc(code).get();
    if (!snap.exists) throw new Error(`쿠폰이 없어요: ${code}`);
    console.log(code, JSON.stringify(snap.data(), null, 2));
    return;
  }
  usage();
}

async function pricingSet(db, file) {
  if (!file) return usage();
  const raw = JSON.parse(fs.readFileSync(file, 'utf8'));
  // 서버(functions/src/book_pricing.js)와 같은 형식 검사 — 틀리면 쓰지 않는다(틀린 표는 주문을 닫는다).
  if (!parsePricing(raw)) throw new Error('가격표 형식이 맞지 않아요. 쓰지 않았어요(tool/shop_admin/README.md 형식 참고).');
  await db.collection('config').doc('book_pricing').set(raw);
  console.log('config/book_pricing 썼어요.');
}

main().catch((e) => {
  console.error(`오류: ${e.message}`);
  process.exit(1);
});
