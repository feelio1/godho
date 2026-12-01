# 쇼핑 주문 관리 도구 (`tool/shop_admin`, 8차 T-8)

운영자 PC에서 주문을 확인하고 상태를 바꾸고(발주·배송·완료), 환불(전액·부분)하는 도구다.
앱에는 이 기능이 없다 — 앱은 주문을 읽기만 하고, 상태는 서버 함수와 이 도구만 바꾼다.

## 준비 (처음 한 번)

1. Node 22.
2. `functions/` 폴더에서 `npm install` — 이 도구는 `functions/`의 firebase-admin·토스 클라이언트·
   트랜잭션 코드를 그대로 쓴다(따로 설치하지 않는다).
3. Firebase 콘솔 → 프로젝트 설정 → 서비스 계정 → 새 비공개 키 → JSON 파일을 **저장소 밖**
   (예: `C:\petcheck\keys\serviceAccount.json`)에 둔다. 절대 커밋하지 않는다.
4. 환경 변수
   - `GOOGLE_APPLICATION_CREDENTIALS` = 위 JSON 파일 경로
   - `TOSS_SECRET_KEY` = 토스 시크릿 키(환불할 때만 필요, 테스트 중엔 `test_gsk_…`)

PowerShell 예:

```powershell
$env:GOOGLE_APPLICATION_CREDENTIALS = "C:\petcheck\keys\serviceAccount.json"
$env:TOSS_SECRET_KEY = "(상점관리자에서 복사)"
```

## 명령 (저장소 루트에서)

| 명령 | 하는 일 |
|---|---|
| `node tool/shop_admin/admin.js list [status]` | 최근 주문 50건(주문 id, 시각, 금액, 상태, 받는 분 이름 가운데 가림 "김*수"). `[확인 필요]`는 서버가 금액·결제가 맞지 않아 표시한 주문 |
| `node tool/shop_admin/admin.js show <orderId>` | 상세 — 공급사 발주에 필요한 상품·옵션·수량·배송지 전체는 여기서만 |
| `node tool/shop_admin/admin.js prepare <orderId>` | `paid → preparing` (공급사에 발주했을 때) |
| `node tool/shop_admin/admin.js ship <orderId> <carrier> <trackingNo>` | `preparing → shipped` + 송장(앱 주문 상세에 택배사·송장·[배송 조회]) |
| `node tool/shop_admin/admin.js deliver <orderId>` | `shipped → delivered` |
| `node tool/shop_admin/admin.js refund <orderId> [amount] --reason "사유"` | 토스 취소 API로 환불. 금액을 안 적으면 남은 금액 전부 → `refunded`, 적으면 부분 환불(상태 그대로, `payment.canceledAmount` 누적) |

- 상태는 정해진 순서로만 바뀐다(`pendingPayment`에서 `shipped`로 건너뛰기 등은 거부).
- 바꾸는 순간 Firestore 트랜잭션으로 지금 상태를 다시 확인한다 — 그사이 고객이 취소했으면 멈춘다.
- 환불은 같은 명령을 다시 실행해도 두 번 환불되지 않는다(Idempotency-Key `refund-{orderId}-{이전 누적}-{금액}`).
- 고객이 앱에서 [취소·반품 문의]를 누르면 상태가 `cancelRequested`가 된다 — 확인 뒤 `refund`로 돌려준다.
- `list cancelRequested`처럼 상태로 거르는 목록은 `firestore.indexes.json`의 orders(status, createdAt) 색인을 쓴다
  (`firebase deploy --only firestore:indexes`).

테스트: `node --test "tool/shop_admin/test/**/*.test.js"`

---

## 그림일기 책 주문 (9차)

인쇄는 운영자가 한다 — 중철은 북토리(한국학술정보(주)), 무선은 와우프레스(와우프레스(주)). 인쇄소 사이트 자동 주문·
개인정보 자동 전송은 하지 않는다. 같은 환경 변수(`GOOGLE_APPLICATION_CREDENTIALS`, 환불 때 `TOSS_SECRET_KEY`)를 쓰고,
인쇄 파일 내려받기는 기본 버킷(`<프로젝트 id>.firebasestorage.app`, 다르면 `FIREBASE_STORAGE_BUCKET`)에서 한다.

### 하루 순서

1. 새 주문 확인: `node tool/shop_admin/admin.js book list paid`
2. 발주 정보: `node tool/shop_admin/admin.js book show <id>` (받는 분·주소·연락처·제본·쪽수·권수·인쇄소)
3. 인쇄 파일 받기: `node tool/shop_admin/admin.js book download <id> [폴더]` → `interior.pdf`(무선은 `cover.pdf`도)
4. 인쇄소 사이트에 주문 — **수령지 = 고객 주소**(book show의 주소)
5. `node tool/shop_admin/admin.js book printing <id>` (고객 앱에 "제작 중", 이때부터 고객이 직접 취소할 수 없다)
6. 송장 받으면 `node tool/shop_admin/admin.js book ship <id> <택배사> <송장번호>`
7. 배송 완료 `node tool/shop_admin/admin.js book deliver <id>` (30일 뒤 인쇄 파일 자동 삭제)

| 명령 | 하는 일 |
|---|---|
| `book list [status]` | 최근 책 주문 50건(받는 분 이름 가운데 가림) |
| `book show <id>` | 발주용 전체 정보 |
| `book download <id> [dir]` | Storage에서 interior/cover PDF 내려받기 |
| `book printing <id>` | `paid → printing` |
| `book ship <id> <carrier> <trackingNo>` | `printing·reprint → shipped` + 송장 |
| `book deliver <id>` | `shipped → delivered` |
| `book reprint <id> "사유"` | `shipped·delivered → reprint`(불량·파손·잘못된 배송 재제작 — 다시 보내면 `book ship`) |
| `book refund <id> [amount] --reason "사유"` | 토스 취소(부분 가능) → `refunded`. 쿠폰 주문은 결제 취소 없이 상태만 |
| `coupon-create --binding saddle --max-pages 64 --expires 2027-03-31 --count 3 --note "메모"` | 무료 제작권 쿠폰 만들기 → 코드 목록 출력(대문자·숫자 10자리, 0/O/1/I 없음) |
| `coupon-list` / `coupon-show <code>` | 쿠폰 목록(미사용·예약 중·사용됨) / 한 장 |
| `book-pricing-set <json>` | `config/book_pricing` 쓰기(형식 검사 후 — 틀리면 쓰지 않는다) |

- 상태는 정해진 순서로만, 트랜잭션으로 바꾼다.
- 가격표 형식은 `book_pricing.example.json`(숫자는 예시 — 배송비·책등 값은 인쇄소 확인 뒤 고친다). 형식이 틀리거나 문서가
  없으면 앱의 [책으로 주문하기]가 닫힌다.
- `book list <status>`는 `firestore.indexes.json`의 book_orders(status, createdAt) 색인을 쓴다.
