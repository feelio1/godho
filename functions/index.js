const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');

initializeApp();

const { onRequest } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const functionsV1 = require('firebase-functions/v1');
const logger = require('firebase-functions/logger');
const { REGION, shopCallable } = require('./src/callable');
const { firestoreStore, bookStore } = require('./src/store');
const { storageFiles } = require('./src/files');
const books = require('./src/book_orders');
const { createShopOrder } = require('./src/orders');
const payments = require('./src/payments');
const { tossClient } = require('./src/toss');
const { redactOrdersForDeletedUser } = require('./src/account');

/** 토스 시크릿 키 — `firebase functions:secrets:set TOSS_SECRET_KEY`로만 넣는다. */
const TOSS_SECRET_KEY = defineSecret('TOSS_SECRET_KEY');
const toss = () => tossClient({ secretKey: TOSS_SECRET_KEY.value() });

let cachedStore;
const store = () => (cachedStore ||= firestoreStore());
let cachedBookStore;
const bstore = () => (cachedBookStore ||= bookStore());
let cachedFiles;
const files = () => (cachedFiles ||= storageFiles());

/**
 * 쇼핑 주문을 서버가 만든다(8차 T-2) — 앱이 보낸 금액은 믿지 않고
 * products·sellers를 다시 읽어 계산한다. 반환 { orderId, amount, orderName }.
 */
exports.createShopOrder = shopCallable('createShopOrder', (request) =>
  createShopOrder({ uid: request.auth && request.auth.uid, data: request.data }, { store: store() }),
);

/**
 * 결제 승인(8차 T-4) — 주인·상태·금액(grandTotal)이 맞을 때만 토스 승인 API를
 * Idempotency-Key "confirm-{orderId}"로 부르고, DONE이면 주문을 paid로.
 */
exports.confirmShopPayment = shopCallable(
  'confirmShopPayment',
  (request) =>
    payments.confirmShopPayment({ uid: request.auth && request.auth.uid, data: request.data }, { store: store(), toss: toss() }),
  { secrets: [TOSS_SECRET_KEY] },
);

/** 고객 주문 취소(8차 T-6) — paid(준비 전)만, 토스 전액 취소 후 cancelled. */
exports.cancelShopOrder = shopCallable(
  'cancelShopOrder',
  (request) =>
    payments.cancelShopOrder({ uid: request.auth && request.auth.uid, data: request.data }, { store: store(), toss: toss() }),
  { secrets: [TOSS_SECRET_KEY] },
);

/** 준비 시작 이후 취소·반품 문의(8차 T-6) — 상태만 cancelRequested, 환불은 운영자가. */
exports.requestOrderCancel = shopCallable('requestOrderCancel', (request) =>
  payments.requestOrderCancel({ uid: request.auth && request.auth.uid, data: request.data }, { store: store() }),
);

/**
 * 토스 웹훅(8차 T-5) — 상점관리자 > 웹훅에 이 함수 주소를 등록한다(README).
 * 본문은 믿지 않고 결제를 다시 조회해 맞춘다. 항상 200을 돌려준다(실패는 로그).
 */
exports.tossWebhook = onRequest({ region: REGION, secrets: [TOSS_SECRET_KEY] }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).send('');
    return;
  }
  try {
    const summary = await payments.handleTossWebhook(req.body, {
      store: store(),
      toss: toss(),
      bookHandler: (payment) => books.handleBookPayment(payment, { store: bstore() }),
    });
    logger.info('tossWebhook', summary);
  } catch (e) {
    logger.error('tossWebhook 처리 실패', { error: e && (e.code || e.name) });
  }
  res.status(200).send('');
});

/** 24시간 지난 결제 대기 주문을 expired로(8차 T-9, 매일 04:10 서울). */
exports.expirePendingOrders = onSchedule(
  { region: REGION, schedule: '10 4 * * *', timeZone: 'Asia/Seoul' },
  async () => {
    const r = await payments.expirePendingOrders({ store: store() });
    // 그림일기 책 주문(9차): awaitingFile·pendingPayment 24시간 → expired + 인쇄 파일 삭제 + 쿠폰 예약 해제.
    const book = await books.expireBookOrders({ store: bstore(), files: files() });
    logger.info('expirePendingOrders', { ...r, books: book.expired });
  },
);

/**
 * 회원 탈퇴 뒤(8차 T-9) — 주문은 지우지 않고(전자상거래법 5년 보관) 배송이 끝난
 * 주문의 배송지만 줄인다(이름 가운데 가림, 전화 뒤 4자리, 주소는 시·군·구까지).
 * Auth 삭제 트리거는 2세대에 없어 1세대 트리거를 쓴다.
 */
exports.redactOrdersOnAccountDelete = functionsV1
  .region(REGION)
  .auth.user()
  .onDelete(async (user) => {
    const r = await redactOrdersForDeletedUser(user.uid, { store: store() });
    // 그림일기 책 주문(9차)도 같은 방식으로 줄이고, 남은 인쇄 파일(book_print/{uid}/)은 바로 지운다.
    const book = await books.redactBookOrdersForDeletedUser(user.uid, { store: bstore(), files: files() });
    logger.info('redactOrdersOnAccountDelete', { ...r, books: book });
  });

// ── 그림일기 책 주문(9차) ────────────────────────────────────────────────
// 금액은 서버가 config/book_pricing으로 정하고, 스위치(config/book.enabled·orderEnabled + 가격표)를
// 서버에서도 다시 확인한다. 앱은 book_orders에 직접 쓰지 않는다.

/** 금액 미리 계산(화면 표시용, 문서·쿠폰 예약 없음). */
exports.quoteBookOrder = shopCallable('quoteBookOrder', (request) =>
  books.quoteBookOrder({ uid: request.auth && request.auth.uid, data: request.data }, { store: bstore() }),
);

/** 주문 만들기 → awaitingFile + 업로드 경로(book_print/{uid}/{orderId}/), 쿠폰 30분 예약. */
exports.createBookOrder = shopCallable('createBookOrder', (request) =>
  books.createBookOrder({ uid: request.auth && request.auth.uid, data: request.data }, { store: bstore() }),
);

/** 업로드 확인(PDF 쪽수를 서버가 직접 셈) → 금액 > 0 pendingPayment / 0원 paid(쿠폰). */
exports.markBookFileUploaded = shopCallable(
  'markBookFileUploaded',
  (request) =>
    books.markBookFileUploaded({ uid: request.auth && request.auth.uid, data: request.data }, { store: bstore(), files: files() }),
  { memory: '2GiB', timeoutSeconds: 300 },
);

/** 책 결제 승인 — 쇼핑과 같은 검사, Idempotency-Key confirm-book-{orderId}. */
exports.confirmBookPayment = shopCallable(
  'confirmBookPayment',
  (request) =>
    books.confirmBookPayment({ uid: request.auth && request.auth.uid, data: request.data }, { store: bstore(), toss: toss() }),
  { secrets: [TOSS_SECRET_KEY] },
);

/** 책 주문 취소 — paid(제작 시작 전)만, 쿠폰 주문은 결제 취소 없이 쿠폰 되돌림. */
exports.cancelBookOrder = shopCallable(
  'cancelBookOrder',
  (request) =>
    books.cancelBookOrder({ uid: request.auth && request.auth.uid, data: request.data }, { store: bstore(), toss: toss() }),
  { secrets: [TOSS_SECRET_KEY] },
);

/** 인쇄 파일 지우기(매일 04:40 서울) — 배송 완료 30일 뒤, 취소·환불 7일 뒤(개인정보처리방침 3항). */
exports.purgeBookPrintFiles = onSchedule(
  { region: REGION, schedule: '40 4 * * *', timeZone: 'Asia/Seoul' },
  async () => {
    const r = await books.purgeBookPrintFiles({ store: bstore(), files: files() });
    logger.info('purgeBookPrintFiles', r);
  },
);

/**
 * 카카오 액세스 토큰 → Firebase Custom Token 교환 (펫클 2단계 지시서 1).
 *
 * 배포 전제: 8차(1.0.0+10)부터 쇼핑 함수와 함께 배포된다. 클라이언트
 * (lib/data/auth_repository.dart의 signInWithKakao)는 카카오 로그인
 * 플래그(kEnableKakaoLogin = false)로 버튼이 숨어 있어 이 함수를 부르지
 * 않는다 — 같이 배포돼도 영향이 없다. 리전은 처음 만든 그대로(기본값).
 *
 * 흐름: 클라이언트가 카카오 SDK(kakao_flutter_sdk_user)로 로그인해 얻은
 * accessToken을 넘기면, 카카오 사용자 정보 API로 그 토큰이 실제 유효한
 * 카카오 세션인지 서버에서 확인한 뒤(클라이언트가 보낸 값을 그대로
 * 믿지 않는다), 같은 카카오 사용자 ID로 Firebase Custom Token을 만들어
 * 돌려준다. 클라이언트는 이 토큰으로 signInWithCustomToken을 호출해
 * Firebase 세션을 얻는다.
 */
exports.exchangeKakaoToken = onCall(async (request) => {
  const accessToken = request.data && request.data.accessToken;
  if (!accessToken || typeof accessToken !== 'string') {
    throw new HttpsError('invalid-argument', 'accessToken이 필요합니다.');
  }

  const response = await fetch('https://kapi.kakao.com/v2/user/me', {
    headers: { Authorization: `Bearer ${accessToken}` },
  });
  if (!response.ok) {
    throw new HttpsError('unauthenticated', '카카오 액세스 토큰이 유효하지 않습니다.');
  }
  const kakaoUser = await response.json();

  // Firebase uid와 카카오 회원번호가 절대 우연히 겹치지 않게 접두사를
  // 붙인다 — 다른 로그인 제공자(구글 등)의 uid는 Firebase Auth가 이미
  // 자체 형식으로 발급하므로 충돌 여지가 없다.
  const uid = `kakao:${kakaoUser.id}`;
  const account = kakaoUser.kakao_account || {};

  const customToken = await getAuth().createCustomToken(uid, {
    provider: 'kakao',
  });

  return {
    customToken,
    profile: {
      email: account.email || null,
      displayName: (account.profile && account.profile.nickname) || null,
    },
  };
});
