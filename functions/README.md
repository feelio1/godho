# 펫클 Cloud Functions

쇼핑 결제(토스페이먼츠 결제위젯) 서버 — **금액은 서버가 정하고, 승인도 서버가 한다.** 앱이 보낸
금액은 믿지 않는다. 새 함수는 전부 2세대(`firebase-functions/v2`), 리전 `asia-northeast3`(서울,
Firestore와 같은 곳), Node 22.

| 함수 | 종류 | 하는 일 |
|---|---|---|
| `createShopOrder` | callable | products·sellers를 다시 읽어 `lib/shop/pricing.dart`와 같은 규칙으로 계산, `orders/{id}`(`pendingPayment`) 생성 → `{ orderId, amount, orderName }` |
| `confirmShopPayment` | callable | 주인·상태·금액이 맞을 때만 토스 승인(`Idempotency-Key: confirm-{orderId}`) → `paid` |
| `cancelShopOrder` | callable | `paid`(준비 전)만 토스 전액 취소(`cancel-{orderId}`) → `cancelled` |
| `requestOrderCancel` | callable | 준비 시작 이후 취소·반품 문의 → `cancelRequested`(환불은 운영자가 `tool/shop_admin`) |
| `tossWebhook` | HTTPS | 토스 `PAYMENT_STATUS_CHANGED` — 본문을 믿지 않고 결제를 다시 조회해 주문을 맞춘다 |
| `expirePendingOrders` | 예약(매일 04:10 서울) | 24시간 지난 `pendingPayment` → `expired` |
| `redactOrdersOnAccountDelete` | Auth 삭제 트리거(1세대) | 탈퇴 뒤 배송이 끝난 주문의 배송지만 줄임(주문은 5년 보관) |
| `quoteBookOrder` | callable | 그림일기 책 금액 미리 계산(`config/book_pricing`, 문서·쿠폰 예약 없음) |
| `createBookOrder` | callable | 스위치·쪽수(중철 4의 배수 ≤64, 무선 짝수 ≤120)·수량·배송지 확인, 서버 금액, 쿠폰 30분 예약, `book_orders/{id}`(`awaitingFile`) + 업로드 경로 |
| `markBookFileUploaded` | callable(2GiB·300초) | `book_print/{uid}/{id}/interior.pdf` 쪽수를 pdf-lib로 서버가 셈(+무선 `cover.pdf`) → `pendingPayment` / 0원(쿠폰)은 쿠폰 확정 + `paid` |
| `confirmBookPayment` | callable | 쇼핑과 같은 검사, `Idempotency-Key: confirm-book-{id}` → `paid` + 쿠폰 확정 |
| `cancelBookOrder` | callable | `paid`(제작 전)만 전액 취소(`cancel-book-{id}`), 쿠폰 주문은 결제 취소 없이 쿠폰 되돌림 |
| `purgeBookPrintFiles` | 예약(매일 04:40 서울) | 배송 완료 30일·취소·환불 7일 지난 책 주문의 인쇄 파일 삭제(`filesPurgedAt`) |
| `exchangeKakaoToken` | callable(기본 리전) | 카카오 로그인 토큰 교환 — 앱은 카카오 플래그로 꺼 둬서 부르지 않는다 |

`tossWebhook`은 주문 id가 `book_`으로 시작하면 `book_orders`에서 맞추고, `expirePendingOrders`는 책 주문
`awaitingFile`·`pendingPayment` 24시간도 `expired`(인쇄 파일 삭제·쿠폰 예약 해제), 탈퇴 트리거는 책 주문 배송지도
줄이고 `book_print/{uid}/`를 지운다. 의존성은 `firebase-admin`·`firebase-functions`·`pdf-lib`뿐.

## 시크릿

시크릿 키는 Secret Manager에만 둔다(코드·저장소·로그 어디에도 없음):

```bash
firebase functions:secrets:set TOSS_SECRET_KEY
```

처음엔 테스트 시크릿 키(`test_gsk_…`), 토스 서비스 변경 승인 뒤 라이브 키로 다시 설정하고 함수를 다시 배포한다.

## 배포 순서

1. `C:\petcheck\dart_defines.json`에 `TOSS_CLIENT_KEY`(처음엔 테스트 결제위젯 클라이언트 키 `test_gck_…`).
2. `firebase functions:secrets:set TOSS_SECRET_KEY`(처음엔 `test_gsk_…`).
3. `firebase deploy --only "functions,firestore:rules,firestore:indexes,storage"`. Storage 규칙이 `book_orders`
   상태를 Firestore에서 읽으므로(인쇄 파일 업로드는 `awaitingFile`일 때만), 처음 배포 때 콘솔이 묻는 Storage→Firestore
   읽기 권한을 허용한다.
4. 토스 상점관리자 > 웹훅에 아래 주소 등록(이벤트 `PAYMENT_STATUS_CHANGED`), 결제위젯 결제수단에서
   **가상계좌 끄기**(입금 대기·입금 웹훅을 쓰지 않는다 — 앱은 혹시 와도 승인하지 않고 "입금 대기"로만 알린다).
5. Firestore `config/shop`에 `paymentEnabled: true`, `allowTestKey: true`(테스트할 때만, 끝나면 둘 다 false).
6. 테스트 결제 → 개발자센터 테스트 결제내역 확인 → 앱에서 취소까지.

### 웹훅 주소

```
https://asia-northeast3-<프로젝트 ID>.cloudfunctions.net/tossWebhook
```

(배포 출력에 나오는 `tossWebhook` 주소를 그대로 쓴다.)

## 테스트

```bash
cd functions
npm install
npm test
```

`node --test`만 쓴다(무거운 테스트 의존성 없음). Firestore·토스 호출은 `test/helpers/`의 가짜로 바꿔 끼운다.
가격 계산은 `test/fixtures/pricing_cases.json`을 Dart 테스트(`test/shop/pricing_fixture_test.dart`)와 같이 읽어
두 구현이 같은 값을 내는지 확인한다 — 가격 규칙을 바꾸면 두 쪽과 픽스처를 같이 고친다.

## 로그

함수 로그에는 주문 id·상태·이유(오류 코드)만 남긴다. 시크릿·카드 정보·주소·이름은 남기지 않는다.
