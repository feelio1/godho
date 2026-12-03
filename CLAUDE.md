# 펫클 (Petcli, 구 펫병원체크/PetClinicCheck) — 프로젝트 규칙

## 이 앱이 무엇인가
동물병원 방문 전, 공개된 행정·가격 정보를 확인하는 **팩트체크 앱**에서 출발해, 로그인 후에는 반려동물 일기·건강기록·예약·쇼핑까지 아우르는 앱으로 커졌다. 병원을 평가·판정하지 않고, 보호자가 스스로 판단하도록 공공데이터 사실만 보여준다는 원칙은 병원 관련 화면 전체에서 그대로 유지한다. 병원 검색은 지도가 아니라 검색 중심 확인 화면이고, 지도는 "병원" 탭 안의 보기 중 하나일 뿐이다.

## 절대 원칙 (모든 코드·문구가 준수) — 병원 관련 화면 전체
1. **평가 금지**: '좋은/나쁜/위험 병원', 신뢰도 점수, 위험 등급, '안전한 순' 정렬을 만들지 않는다. 앱 자체 평점·리뷰도 제공하지 않는다 — 리뷰가 필요하면 네이버/카카오맵 등 외부로 안내한다.
2. **운영 기간 ≠ 신뢰도**: 오래됨을 좋음으로, 신규를 나쁨으로 치환하지 않는다. 신규는 "공개 데이터에서 확인할 수 있는 정보가 부족합니다"로 표기.
3. **원장 개인 추정 금지**: 주소·상호 유사성으로 동일 운영자를 암시하지 않는다.
4. **출처·날짜 필수**: 상세 화면에는 항상 최종 갱신일과 출처를 표기.
5. **'확인 안 됨'을 솔직히**: 데이터 없으면 추정·계산하지 않는다. 데이터 없음 ≠ 문제 있음을 UI에서 분리.

## 워딩 규칙 (하드코딩 문구는 이 표현을 쓸 것)
- "폐업 N회" (X) → "동일 주소에서 확인된 동물병원 인허가 기록 N건" (O)
- 병합 구간: "운영 N년 (기간 중 재등록 기록 M건 포함)" + 탭 시 원 기록 펼침. "휴업 후 재개" 등 서사 추정 금지.
- 진료비 비교: '비싸다/바가지' (X) → "지역 평균보다 높은 편 / 낮은 편 / 비슷함 / 비교할 데이터가 부족함" (O)
- 타임라인 하단 필수 고지: "이 정보는 동일한 주소에서 확인된 병원 인허가 기록입니다. 각 병원의 운영자가 동일한 사람인지는 확인할 수 없습니다."
- 색상: 빨강은 시스템 오류에만. 폐업·신규·정보부족은 모두 회색(중립) — 그 자리가 문제 있어 보이지 않게. 이 "평가처럼 보이는 색 금지" 규칙은 쇼핑 주문 상태 배지 등 병원 관련이 아닌 화면에도 그대로 적용한다.
- 가입·온보딩 문구에 과장·혜택 미끼("또래 반려인 기준" 류의 담백한 통계 안내는 예외)를 쓰지 않는다.

## 디자인 ("장구름의 수첩", 1.0.0+4)
- 색은 `lib/theme/app_colors.dart` 토큰만 쓴다(네이비 `primary` 주색, 버터 `warmBackground`/`butter`는 우리 아이·구름이 자리, 고지문 바탕 `softPanel`, 점선·공책 줄 `notebookLine`). 영업 중 = 네이비 점·글자, 폐업·확인 안 됨 = 회색 칩.
- 숫자는 IBM Plex Sans KR + tabular figures(`AppTextStyles.mono` — 이름만 남았고 IBM Plex Mono는 화면에 쓰지 않는다). 손글씨 한 줄은 `AppTextStyles.hand`(나눔손글씨 펜).
- 주요 버튼 56dp 알약, 보조 버튼 48dp 1.5px 네이비 알약, 카드 그림자 없음·반지름 22, 입력칸 라벨은 칸 위. 짧은 제목·손글씨 한 줄은 `keepWords()`(lib/utils/keep_words.dart)로 낱말 단위 줄바꿈.

## 기술 스택
- Flutter (Android 우선, iOS는 아이폰 전용 — 아래 "iOS" 절), Dart. `intl`은 **0.20.3에 고정** — 다른 패키지 추가/갱신 때문에 버전이 바뀌지 않게 항상 확인한다.
- 폰트 라이선스(SIL OFL 1.1, 폰트와 함께 배포 — pubspec assets에 등록): IBM Plex Sans KR·Mono는 `assets/fonts/OFL.txt`(IBM/plex 저장소 원문), 나눔손글씨 펜은 `assets/fonts/nanum_pen_script/OFL.txt`. 폰트를 추가하면 라이선스 파일도 같이 넣는다.
- 상태관리: **Riverpod**
- 지도: **카카오맵 SDK**(kakao_map_sdk) — "병원" 탭의 지도 보기 전용. 네이티브 지도 생명주기 호출(클러스터링·줌 상수, SDK 초기화 순서)은 함부로 바꾸지 않는다 — 과거 초기화 실패가 앱 전체를 막은 적이 있어, 키가 없거나 네이티브 초기화가 실패해도 그 탭만 "준비 중" 안내로 대체하고 앱은 정상 동작해야 한다(`lib/main.dart`, `kakaoMapSdkInitialized`). 지도 화면 자체의 "선택된 구로 필터하지 말 것" 같은 화면별 주석도 그대로 지킨다.
- 인증: **Firebase Auth**. 현재 실제로 켜져 있는 로그인 수단은 **구글·이메일/비밀번호 + 게스트**, 그리고 **iOS에서만 애플**(`kEnableAppleLogin = true`, 버튼은 `showAppleSignIn(defaultTargetPlatform)` — 안드로이드는 플래그와 무관하게 숨김)이다. 카카오 로그인은 코드·버튼까지 이미 구현돼 있지만 `lib/config/feature_flags.dart`의 `kEnableKakaoLogin` 플래그로 숨겨 둔 v1 범위 밖 기능이다 — 다시 켤 일이 있으면 플래그만 바꾸면 되므로(iOS는 `LSApplicationQueriesSchemes`에 카카오 스킴도 더한다), 이 코드를 지우거나 "안 쓰는 코드"로 취급해 정리하지 않는다.
- 데이터베이스: **Firestore**(계정·일기·쇼핑·설정 스위치 등 로그인 이후 데이터 전부). 리전은 **asia-northeast3**로 콘솔에 설정돼 있다 — 새 컬렉션을 추가할 때 다른 리전을 가정하지 않는다.
- 파일 저장: **Firebase Storage** — 일기 사진(`diary_photos/{uid}/{diaryId}/{photoId}.jpg` 원본 + `_t.jpg` 썸네일), 반려동물 사진(`pet_photos/{uid}/{petId}.jpg`), 그림일기 책 인쇄 파일(`book_print/{uid}/{orderId}/interior.pdf`·`cover.pdf`, 9차 — 배송 완료 30일 뒤 서버가 삭제).
- 로컬 저장(SharedPreferences, 계정·서버 무관): 관심 병원 id 배열, 일기 알림 설정, 일기 작성 임시저장, 일기 사진 업로드 대기열.
- **Android 15 edge-to-edge**(7차 S-6): targetSdk 36이라 Android 15+는 시스템이 화면을 끝까지 그린다. `MainActivity`는 `FlutterActivity`(ComponentActivity 아님)라 `enableEdgeToEdge()`를 넣지 않았다 — 하단 고정 버튼·배너·시트·끝까지 스크롤하는 목록은 `SafeArea` 또는 `MediaQuery.paddingOf(context).bottom`으로 제스처 막대를 피한다(새 화면도 같이). 앱 코드는 `setStatusBarColor`/`setNavigationBarColor`를 쓰지 않는다.
- **Cloud Functions**(`functions/`, Node 22, `firebase-functions` 7·`firebase-admin` 14·`pdf-lib`, 새 함수는 2세대·`asia-northeast3`): 쇼핑 주문·결제 승인·취소·웹훅·만료("쇼핑 런타임 스위치" 절), 그림일기 책 주문("그림일기 책 주문" 절). 테스트는 `cd functions && npm test`(`node --test`, 무거운 의존성 없음).
- **안드로이드 빌드(AGP 9.0.1·Gradle 9.1)용 플러그인 사본** `third_party/`: 토스 결제위젯 SDK가 가져오는 `flutter_inappwebview_android`(옛 `proguard-android.txt` → `proguard-android-optimize.txt`)와 `tosspayments_webview_flutter`(compileSdk 31 → 36)를 한 줄씩만 고쳐 `dependency_overrides: path:`로 쓴다 — 바꾼 것·이유·지울 조건은 각 폴더 README. `test/android_build_config_test.dart`가 사본과, `.flutter-plugins-dependencies`의 안드로이드 플러그인 전부(compileSdk 34 이상·namespace·옛 proguard·jcenter 없음)를 검사한다 — 패키지를 올리거나 더할 때 같이 확인한다. 루트 `android/build.gradle.kts`에서 모든 하위 프로젝트 설정을 강제로 바꾸지 않는다.
- 병원·진료비 데이터는 여전히 Firestore를 쓰지 않는다: 정적 JSON 번들(`assets/hospitals.json`, `assets/fees.json`)을 앱 시작 시 로드해 메모리에서 검색·필터한다.

## 데이터 번들 스키마 (assets/hospitals.json)
- hospitals[]: id, name, status(open|closed|unknown), sido, sigungu, roadAddr, jibunAddr, lat, lng(null 가능), phone(null 가능), openDate, closeDate, continuousSince, merged, timelineId(null 가능)
- timelines{}: { addrKey, segments[]: { names[], start, end, status, merged } }
- 좌표 null인 병원은 지도 마커에서 제외, 검색·상세에는 정상 표시.

## 정보구조
- 하단 탭 5개(7차 S-4, 1.0.0+9): **홈 / 우리 아이 / 병원(지도·검색) / 쇼핑 / 내 정보** — `enum AppTab { home, pet, map, shop, my }` 순서가 곧 탭 순서이고, `MainShell`의 `IndexedStack`·하단 막대는 둘 다 이 enum 순서로 만든다(라벨은 `appTabLabel`). 내부 enum 이름은 과거 "지도" 탭 시절 그대로 `AppTab.map`을 쓰지만 라벨은 "병원"이다(`lib/providers/nav_provider.dart`) — 코드에서 `map`이라는 이름을 보고 지도 전용 탭으로 착각하지 않는다. 호출부는 숫자 대신 `AppTab.x.index`를 쓴다.
- **온보딩은 한 장**(7차 S-1): 버터색 바탕 구름이 그림 + "펫클" + "우리 아이 기록과 / 동물병원 정보를 한곳에" + 회색 "공공데이터 기반 · 병원으로부터 비용을 받지 않아요" + [시작하기] + "이미 계정이 있어요 · 로그인". "할 수 있는 것 3줄"은 없다.
- **시작 고르기 "무엇부터 해 볼까요?"**(7차 S-2, `lib/start_focus/`): 온보딩 [시작하기] 바로 뒤(로그인으로 들어가도 아직 안 골랐으면) **첫 실행 1회만** — 온보딩을 이미 본 기존 사용자에게는 보여주지 않는다. 카드 = 우리 아이 그림일기(그림일기 스위치가 닫히면 "우리 아이 일기 · 진료기록") / 동물병원 확인 / 우리 아이 용품(쇼핑 스위치가 확실히 열렸을 때만 — 닫힘·로딩·오류면 카드 없음). 고르면 SharedPreferences **`start_focus_v1`** = `diary | hospital | shop`(값 없음 = `hospital`)에 저장하고 홈 탭으로, [건너뛰기] = `hospital`. 이벤트 `start_focus_selected { focus }`(건너뛰기는 `skipped`, `lib/data/app_analytics.dart` — Firebase 없으면 조용히 건너뜀). `AppOpenAdSuppressor`로 감싼다. 혜택·"무료"·압박 문구 없음. **내 정보 > 설정 맨 위 "홈" 칸**(S-5)에서 같은 카드 시트로 바꾸고, 고르면 홈이 바로 바뀐다(`startFocusProvider`).
- **주제별 홈 3종**(7차 S-3, `HomeScreen`이 `start_focus_v1`로 고른다 — 셋 다 같은 머리(브랜드·로그인 표시·지역)이고 목록 맨 끝은 인라인 광고):
  - 그림일기 홈(`lib/screens/home/diary_home.dart`): 버터색 "오늘" 카드([일기 쓰기]/[오늘 일기 보기]) → "그림일기 {n}장이 모였어요 · 나만 볼 수 있어요" + 최근 6편 공책형 장 썸네일(그림일기 장 이미지 캐시 재사용, 그리는 동안·실패면 사진 썸네일) + [그림일기 만들기] → 1년 전 오늘 → 우리 아이 카드 → 바로가기(동물병원 확인하기·동네 진료비 보기) → 광고. 0마리는 견본 장 + 등록 안내 + [반려동물 등록](pet_guard), 게스트는 견본 장 + 손글씨 한 줄 + [로그인하고 일기 쓰기]. **게스트에게 견본을 보여 주는 건 허용**이다 — `assets/diary/sample_page.png`는 앱 에셋이지 사용자 데이터가 아니다("우리 아이" 탭의 게스트 규칙은 그대로). 그림일기 스위치가 닫히면 견본·썸네일·만들기 없이 최근 일기 3편 요약. "연속 ○일"·목표·남은 개수 없음.
  - 동물병원 홈(기본, `HospitalHome`): 예전 홈 그대로이되 우리 아이 영역(일기 띠·우리 아이 카드·1년 전 오늘)이 바로가기 3개 아래, 쇼핑 추천은 그 뒤(병원 데이터 카드와 붙지 않게). 출처·기준일 줄과 "평가하지 않아요" 한 곳 규칙 그대로.
  - 쇼핑 홈(`lib/screens/home/shop_home.dart`): 쇼핑 스위치가 확실히 열렸을 때만(아니면 동물병원 홈, fail-closed). 배송 띠 → "{이름}에게 맞는"(Pet 프로필만 근거) 또는 일반 추천 → 카테고리 칩(상품 있는 것만, 누르면 그 카테고리로 쇼핑 탭) → "새로 들어왔어요"(최신 6, 2열) + [쇼핑 전체 보기] → 바로가기 → 직판 고지 → 광고. 병원 데이터 카드·과장 배지·취소선·"마감 임박" 없음.
  - **앱은 늘 홈 탭에서 시작한다** — 고른 주제는 탭을 숨기거나 시작 탭을 바꾸지 않고 홈의 내용만 바꾼다(다른 탭은 그대로 다 열려 있고, 병원 탭을 미리 만들면 위치 권한 요청이 시작에 떠 버린다). 매번 고르게 하기·탭 숨기기·딥링크는 하지 않는다.
- **"우리 아이" 탭**은 일기 / 캘린더 / 진료기록 3개 세그먼트를 전환하며, Scaffold·AppBar·반려동물 선택을 이 탭이 한 번만 갖는다. 기본 세그먼트는 일기다.
- 비교는 탭 아님: 검색결과·상세에서 "비교 추가" → 하단 플로팅 바 → 비교 화면(최대 3곳).
- 설정·데이터 출처·이용안내·개인정보처리방침·이용약관은 **"내 정보" 탭 안의 메뉴**에 있다(홈 화면 우측 상단이 아님).

## 게스트/회원 게이팅
- **게스트로 전부 되는 것**: 병원 검색·상세·지도, 진료비 시세 비교, 비교함, 쇼핑 둘러보기. "보기는 열어두고 쓰기만 막는다"가 기본 원칙이다.
- **로그인해야 열리는 액션**(기능 전체를 막지 않고, 그 액션에서만 로그인을 가볍게 유도): 저장한 병원 목록 열기, 병원 저장(관심 등록) 토글, 쇼핑 결제. `lib/widgets/guest_gate.dart`의 `requireLogin()`을 쓴다.
- **로그인해야 열리는 탭 전체**: "우리 아이" 탭(일기·캘린더·진료기록) — 게스트는 `GuestFeatureNotice` 안내 하나만 보고, 세 세그먼트 중 어느 것도 미리보기로 보여주지 않는다.
- **반려동물 등록은 선택**(가입 때 "나중에 등록할게요" 가능, 0마리 회원 허용): 0마리 회원의 "우리 아이" 탭은 세그먼트 없이 등록 안내 + [반려동물 등록]만, 홈 일기 줄은 등록 안내 한 줄, 일기·진료기록·예약을 쓰려는 진입은 먼저 등록 화면을 거친다(`lib/utils/pet_guard.dart`). 쇼핑 추천은 일반 추천, 진료비 체중 구간은 기본값. 가입의 성별·연령대도 선택(비우면 null, 내 정보 > 기본 정보에서 수정).
- 반려동물 체중은 **구간**(`PetWeightBand`: 5kg 미만 / 5~10 / 10~20 / 20kg 이상, `weightBand` 필드)만 저장하고 가짜 kg을 만들지 않는다. 옛 데이터의 `weightKg`는 지우지 않고 구간을 계산해 보인다. 진료기록의 체중은 그대로 숫자 입력.
- 관심 병원 저장 자체는 지금도 계정·서버와 무관한 **기기 로컬(SharedPreferences)** 데이터다 — 로그인은 그 기능을 쓸 수 있게 하는 문턱일 뿐, 저장 목록을 Firestore로 동기화하지 않는다.
- 위치 권한은 여전히 앱 시작 시 한꺼번에 요청하지 않는다 — "병원" 탭 지도 보기, 진료비 시세, 예약 알림 각각 그 기능에 처음 들어갈 때만 요청한다. "병원" 탭(지도)은 `MainShell`의 `IndexedStack`에서 처음 열 때 만든다 — 미리 만들면 그 화면의 권한 요청이 앱 시작(온보딩 직후 홈)에 떠 버린다. 앱 시작 시 위치는 권한이 이미 있을 때만 조용히 확인한다(`LocationNotifier.build`). 지도 마커는 보이는 화면 영역 기준으로, 지도가 멈출 때마다 다시 고른다(줌이 멀면 클러스터 — 화면에서 그룹 중심끼리 `kMarkerMinSeparationPx`(60px) 이상 떨어지게 묶어 클러스터 원·개별 마커가 겹치지 않는다). 지도를 위치 모름(서울시청)으로 띄운 뒤 위치가 확인되면, 사용자가 지도를 만지기 전이라면 한 번만 그 위치(줌 15)로 옮긴다(`FirstFixCentering`).

## 쇼핑 런타임 스위치 (config/shop)
- 이중 스위치: 빌드 타임 `kEnableShopCode`(`lib/config/feature_flags.dart`, 코드 자체를 빌드에 넣을지)와, 런타임 `shopEnabledProvider`가 Firestore `config/shop` 문서의 `enabled` 필드를 구독해 탭을 보일지 결정한다.
- **fail-closed가 기본**: 문서가 없거나, 필드가 없거나, 읽기 자체가 실패해도(오프라인·권한 오류 등) 항상 "닫힘"으로 떨어진다 — 쇼핑을 보여줘야 할 이유가 확실할 때만 켜진 것으로 본다.
- 쇼핑 추천은 **진료기록·일기 내용을 절대 보지 않는다** — `Pet` 프로필(종·생애단계, 생일에서 계산)만 근거로 한다(`lib/shop/recommend.dart`, `lib/shop/providers/shop_providers.dart`).
- **쇼핑은 직판형**: 판매자는 아깽이상점 한 곳(`sellers/aggaeng`)이고, 상품은 공급사(후회없개B2B 등)가 고객에게 직접 발송(위탁배송)한다 — 펫클은 통신판매중개자가 아니다. 상품 상세 하단은 직판 고지("판매자는 아깽이상점… 공급업체에서 직접 발송…").
- `supplier_items`(공급사 원가·링크)는 **관리자 전용** — `firestore.rules`에서 클라이언트 읽기·쓰기를 전면 거부하고, 앱 코드는 이 컬렉션을 참조하지 않는다(원가를 앱에 노출하지 않는다).
- 상품 등록·갱신은 `tool/shop_import/`로 한다(수집 → `build_catalog.py` → `import_to_firestore.js`, 사용자가 PC에서 실행). 가격 규칙·상품정보제공고시 원본은 그 폴더 README. 정가 취소선·할인율 연출은 하지 않는다(`price`만 쓴다).
- 따로 배송(`shippingClass: bulky`, 배변판·켄넬 등): 서로 다른 상품 1종마다 `ShippingPolicy.bulkyFee`(4,000원)를 무료배송 기준과 무관하게 더하고, 무료배송(`freeOver`) 판정은 일반 상품 소계만으로 한다. 제주 추가 배송비는 판매자 묶음당 1회(단순화, `lib/shop/pricing.dart`).
- **결제(8차, 1.0.0+10) — 토스페이먼츠 결제위젯. 금액은 서버가 정하고 승인도 서버가 한다**(앱이 보낸 금액은 믿지 않는다).
  - 결제 스위치(fail-closed, `shopPaymentSwitchProvider`): Firestore `config/shop.paymentEnabled == true`일 때만 결제가 열린다 — 문서·필드 없음·오류·로딩은 닫힘. 운영자가 토스 승인 뒤 앱 업데이트 없이 연다. `paymentGatewayProvider`는 ① `TOSS_CLIENT_KEY` 있음 ② `paymentEnabled` ③ Firebase 초기화 ④ 릴리스 빌드에 테스트 키(`test_`)면 `config/shop.allowTestKey == true`일 때만 — 넷 다 참이고 로그인했을 때만 `TossPaymentGateway`, 아니면 null → 주문서 "결제 준비 중이에요"(`shouldOpenPayment`, `lib/shop/payment/payment_gateway.dart`). 테스트 키 결제 화면엔 회색 칩 "테스트 결제 · 실제로 청구되지 않아요".
  - 흐름: 주문서 → `createShopOrder`(서버가 products·sellers를 다시 읽어 계산, `orders/{id}` `pendingPayment` 생성) → 서버 금액이 화면 합계와 다르면 담담한 확인("가격이 바뀌어 {금액}원이에요…") → `TossPaymentScreen`(결제수단·약관·하단 "{금액}원 결제하기", `customerKey` = uid의 SHA-256 앞 40자, 이름·이메일은 넣지 않음) → 성공이면 `confirmShopPayment` → 장바구니에서 산 줄만 빼고 주문 완료 화면. 사용자 취소·실패는 "청구된 금액은 없어요" + 회색 코드(토스 메시지를 그대로 쓰지 않는다, `payment_messages.dart`), 주문서에 남는다. **앱은 `orders`에 직접 쓰지 않는다**(`firestore.rules`: 클라이언트 create·update·delete 금지).
  - 서버 가격 계산(`functions/src/pricing.js`)은 `lib/shop/pricing.dart`를 그대로 옮긴 것 — 공용 픽스처 `functions/test/fixtures/pricing_cases.json`을 Dart·JS 테스트가 같이 읽는다. 가격 규칙을 바꾸면 두 구현과 픽스처를 같이 고친다. 서버는 살 수 없는 줄(품절·비공개·옵션 품절·옵션 누락·최소 수량 미달)이 있으면 주문을 거부한다. 제주 판정은 양쪽 다 `address1`에 "제주" 또는 우편번호 63으로 시작.
  - 함수(전부 2세대·`asia-northeast3`, Node 22, `functions/README.md`): `createShopOrder`·`confirmShopPayment`(주인·상태·금액이 틀리면 토스를 부르지 않음, `Idempotency-Key: confirm-{orderId}`, 응답 없으면 1회 재시도 후 결제 조회)·`cancelShopOrder`(`paid`만, 전액, `cancel-{orderId}`)·`requestOrderCancel`(준비 시작 이후 → `cancelRequested`) + `tossWebhook`(본문을 믿지 않고 결제를 다시 조회해 맞춤, 멱등, 항상 200) + `expirePendingOrders`(매일, 24시간 지난 `pendingPayment` → `expired`) + `redactOrdersOnAccountDelete`(1세대 Auth 삭제 트리거). 시크릿은 `TOSS_SECRET_KEY`(Secret Manager, `firebase functions:secrets:set`) — 앱·저장소·로그 어디에도 두지 않는다. 함수 로그엔 주문 id·상태·이유만. 앱은 `cloud_functions` 패키지 없이 callable 프로토콜을 `http`로 부른다(`lib/shop/data/shop_functions.dart`).
  - 가상계좌는 쓰지 않는다(입금 대기·입금 웹훅 필요) — 운영자가 상점관리자 결제수단에서 끄고, 혹시 `WAITING_FOR_DEPOSIT`이 와도 승인 처리하지 않고 "입금 대기"로만 알린다.
  - 주문 상태: `pendingPayment → paid → preparing → shipped → delivered`, 취소 `cancelRequested`·`cancelled`, 환불 `refunded`, 만료 `expired`(알 수 없는 값은 `pendingPayment` — 목록에서 빠지는 안전한 기본값). 주문 내역은 `pendingPayment`·`expired`를 빼고, 배지는 진행 중 = 네이비·끝남 = 회색(빨강·주황 없음). 상세: `paid`만 [주문 취소], `preparing` 이후는 [취소·반품 문의](판매자 고객센터 + 취소 요청), 송장 있으면 [배송 조회], 영수증 주소 있으면 [영수증 보기].
  - 운영자 관리 도구 `tool/shop_admin/`(PC에서 실행, `functions/`의 firebase-admin 재사용, 서비스 계정은 저장소 밖 + `GOOGLE_APPLICATION_CREDENTIALS`, 환불은 `TOSS_SECRET_KEY` 환경 변수): `list`·`show`·`prepare`·`ship`·`deliver`·`refund`(책·쿠폰·책 가격표 명령은 "그림일기 책 주문" 절) — 상태는 정해진 순서로만.
  - 주소 검색(T-7): 카카오 로컬 주소 검색(`KAKAO_REST_KEY`, 새 패키지 없음) → 우편번호·기본 주소 채움, 키 없음·실패면 직접 입력. 검색어·결과는 저장하지 않는다. 우편번호가 비면 결제 버튼 비활성.
  - 회원 탈퇴: 주문 문서는 지우지 않는다(전자상거래법 계약·결제 기록 5년). 진행 중 주문이 있으면 탈퇴 전에 "진행 중인 주문이 있어요. 배송이 끝난 뒤 탈퇴할 수 있어요"로 멈추고, 탈퇴 뒤 서버가 배송이 끝난 주문의 배송지만 줄인다(이름 가운데 가림·전화 뒤 4자리·주소 시군구까지).
  - 주문서 두 번째 필수 체크는 "배송을 위한 개인정보 처리 위탁 안내 (상품 공급업체·택배사)" — [보기]는 개인정보처리방침 5항의 공급업체·택배사 줄과 같은 내용.
- `minQty`: 최소 주문 수량 — 상세·장바구니 수량은 그 아래로 줄일 수 없고, 모자란 줄은 결제 대상에서 빠진다.
- `tags: ["discontinuing"]`(재고 소진 후 판매 종료 예정): 상품 상세에서만 회색 칩 "재고 소진 시 판매 종료"로 알린다 — 카드에는 표시하지 않고, 빨강·주황이나 "마감 임박" 같은 압박 문구를 쓰지 않는다.
- 스토어 홈 카테고리 칩은 상품이 1개 이상 있는 카테고리만 보인다(옷 `apparel`은 간식 다음).

## 그림일기(일기책) — PDF 미리보기 + 일기 한 장 보기·공유(1.0.0+5), 양식(1.0.0+7), 책 주문(1.0.0+11)
- 일기를 어린이 그림일기 공책처럼 꾸민 **PDF를 앱 안에서 직접 만들고**, 미리보기는 그 PDF를 그대로 보여준다(미리보기 = 인쇄할 파일과 같은 렌더러). 책 주문은 9차(1.0.0+11, 아래 "책 주문" 절) — 주문이 닫혀 있으면 미리보기의 [책으로 주문하기]는 비활성 + "곧 주문할 수 있어요". AI 문장 생성·책 PDF 저장·공유·PDF 판매(디지털 상품)는 없다. 일기 한 편의 그림일기 장 이미지 공유만 있다(공유 이미지에만 하단 '펫클로 만든 그림일기').
- **스위치(fail-closed, 쇼핑과 같은 패턴)**: 빌드 플래그 `kEnableDiaryBookCode` + Firestore `config/book.enabled` → `diaryBookEnabledProvider`/`diaryBookVisibleProvider`(`lib/diary_book/providers/diary_book_switch.dart`). `enabled == true`일 때만 열리고, 문서 없음·필드 없음·오류·오프라인·로딩 중은 닫힘 — 닫히면 진입점(우리 아이 탭 일기 보기 상단 "그림일기 만들기", 내 정보 "내 그림일기")이 전부 숨는다.
- **판형은 파라미터**: `BookSpec { widthMm, heightMm, bleedMm, safeMm, minPages, maxPages, minPhotoDpi }`, 기본 A5 세로 148×210mm·재단 3mm·안전 10mm·4~120쪽·150dpi(인쇄업체 규격이 정해지면 숫자만 바꾼다). 미리보기 PDF는 재단 여백 없이 완성 크기로 만든다(인쇄용은 도련 3mm를 더한다 — "그림일기 책 주문" 절).
- **레이아웃 엔진**(`lib/diary_book/` 최상위 파일들)은 Flutter·Firebase에 의존하지 않는 순수 Dart다 — `Diary` 모델을 직접 보지 않고 `diary_book_source.dart`가 `BookInput`으로 옮겨 담는다. 렌더러(`render/book_pdf_renderer.dart`)는 엔진이 정한 mm 좌표를 그대로 그리기만 하고 배치를 다시 계산하지 않는다.
  - 원고지 12칸, 한 칸 한 글자(공백 = 빈 칸, 줄바꿈 반영, 영문·숫자 연속은 2자까지 한 칸, 첫 줄 들여쓰기 없음). 넘치면 다음 쪽에 원고지만 이어서("(이어서)" + 날짜).
  - 사진 1~5장 배치(가운데 기준 cover로 잘라냄), 0장이면 그림 칸 대신 원고지 줄 증가. 6장 이상 옛 일기는 앞 5장만 쓰고 일기 원본은 건드리지 않는다.
  - 총 쪽수는 짝수(모자라면 "메모" 쪽), 최대 쪽수를 넘으면 **오류로 알리고 일기를 자동으로 빼거나 자르지 않는다**. 150dpi 미만 사진이 들어간 쪽은 미리보기 썸네일에 중립색 안내 아이콘(빨강 금지).
  - 마지막 쪽 "함께한 날들"은 기간·일기 수·많이 기록된 활동 3개 **집계만**(평가 문구 없음), 하단에 작게 "펫클로 만든 그림일기". 그 외 표지·내지에 "펫클" 표기 없음.
  - 쪽 번호: 표지는 번호 없음, 첫 일기 쪽이 "— 1 —"이고 이어지는 쪽·메모·함께한 날들까지 연속(`BookPage.displayNumber`; `pageNumber`는 표지 = 1인 물리 위치).
  - 다른 기기에서 아직 올라가는 중이라 이 기기에 파일이 없는 사진은 빼고, 미리보기 상단에 "사진 n장은 아직 올라가는 중이라 이번 미리보기에서 빠졌어요"(회색 정보 톤, 0장이면 숨김).
- **마스코트(장구름)는 책에 자동으로 넣지 않는다**(사용자의 책).
- **강아지 한마디(AI) 자리는 비활성**: 말풍선 구조(`DogSpeechSlot`)와 고지 문구 상수(`kDogSpeechAiNotice`)만 있고 `kDogSpeechEnabled = false`로 렌더하지 않는다. 켤 때는 그 고지 문구를 반드시 함께 보여준다.
- 폰트: 손글씨 **나눔손글씨 펜**(Nanum Pen Script, SIL OFL 1.1 — `assets/fonts/nanum_pen_script/`에 `OFL.txt` 동봉, 폰트와 함께 배포해야 한다), 칸 제목 라벨은 IBM Plex Sans KR. 날씨 아이콘·테두리·원고지는 벡터 도형으로 직접 그리고 이모지 글꼴은 쓰지 않는다.
- 생성: 쓰이는 사진만 순차 준비(올라간 사진은 이미지 디스크 캐시 재사용, 업로드 대기 중은 로컬 파일), 그리기는 별도 isolate(`renderDiaryBookInIsolate`)에서 "그림일기 만드는 중 (n/m쪽)". 결과는 **앱 캐시 폴더**(`diary_book_preview/`)에 임시 저장 — 같은 내용(일기 글·사진·제목·표지·판형·렌더러 버전 해시)이면 재사용, 새로 만들면 이전 파일 삭제, **로그아웃·회원 탈퇴 시 전부 삭제**(`clearDiaryBookCache`). 그리는 방식이 바뀌면 `kBookRendererVersion`을 올린다(지금 10 — 사진관형 양식 추가).
- 일기는 **읽기만** 한다 — 기존 월 단위 조회를 달마다 불러 모으며, 일기·사진 원본을 고치거나 사진을 다시 올리지 않는다.
- **일기 한 장 보기**(4차 K-1·K-2): 엔진 `layoutSingleDiary(entry, spec)`가 책과 같은 규칙으로 일기 쪽·"(이어서)" 쪽만 배치(표지·메모·함께한 날들·쪽 번호 없음). `DiaryPageImageService`가 isolate 렌더 → `printing` 래스터(화면 110dpi, 공유 1080×1440 — 3:4판)로 PNG를 만들어 앱 캐시 `diary_page_preview/`에 내용 해시로 재사용하고, `clearDiaryBookCache`가 로그아웃·탈퇴 때 함께 지운다. 일기 상세 [그림일기 장으로 보기] → `DiaryPageScreen`(워터마크 없음).
- **공유**(K-4): `shareDiaryPage` — 버튼을 눌렀을 때만 `share_plus`로, 지금 보고 있는 양식으로, `adSuppressionProvider.during()`으로 감싼다. 날씨 칸 선택 동그라미는 네이비. 공유 이미지(1080×1440, 아래 "양식")에만 안쪽 하단(공책형은 쪽 안 원고지 아래 쪽 번호 자리, 폴라로이드·네컷은 판 안전 영역 안 맨 아래)에 "펫클로 만든 그림일기"를 작고 옅게(공책·폴라로이드는 textSecondary 60%를 종이색에 섞은 색, 네컷은 네이비 위 옅은 네이비, `renderBookPdf(shareFooter:)`) 넣고, 화면 보기·책 PDF·책 미리보기에는 넣지 않는다.
- **양식**(6차, 1.0.0+7): 일기 한 장 보기·공유에만 양식 4종 — `DiaryPageTemplate { notebook, polaroid, fourCut, photoStrip }`(`lib/diary_book/page_templates.dart`, 순수 Dart). **책(PDF 미리보기·인쇄 파일)은 계속 공책형만**.
  - 판: 일기 한 장 보기·공유 이미지는 전부 **3:4**(`kDiaryPageCanvas` 168×224mm, 안전 10mm) — 공유는 1080×1440(인스타그램 그리드에서 잘리지 않게), 화면 보기는 110dpi 그대로. 세 양식 모두 처음부터 판 좌표로 배치한다(6차-2부터 공책형도 — 아래). `layoutSingleDiary`의 기본값(`NotebookLayout.book`)은 책 쪽 배치 그대로라 책·이전 테스트에 회귀가 없고, 이미지 서비스만 `NotebookLayout.sheet`를 쓴다.
  - 사진 수 조건: 공책 0장~, 폴라로이드 1장~, 네컷·사진관 2장~(`diaryPageTemplateAvailable`) — 못 쓰는 양식은 엔진이 공책형으로 배치하고, 화면 칩은 회색 + 누르면 회색 안내("사진이 1장/2장 이상 있을 때 쓸 수 있어요").
  - "진짜 그림일기"처럼(6차-2): 손글씨는 한 글자씩 아주 조금씩 다르게 그린다(위치 ±0.8mm·기울기 ±4°·크기 ±7%, `handJitter` — 씨앗값은 일기 id + 글 자리 + 글자 순번으로 고정해 같은 일기는 항상 같은 그림, 캐시 해시 그대로 유효). 흔들림은 렌더러에서만(엔진 좌표는 그대로), 일기 한 장 양식에서만 — 책 PDF는 그대로. 글씨 색은 공책 = 연필색 `pencil`, 사진 아래 캡션 = 마커색 `marker`, 인쇄된 라벨은 IBM Plex Sans KR 네이비. 이 양식들 안에서만 사진·카드·스티커 아래 아주 옅은 그림자 허용(투명도 20% 이하, `kTemplateShadowOpacity`) — 앱 화면 카드의 "그림자 없음" 규칙과는 별개. 장식은 사진·글을 가리지 않는다(마스킹테이프가 사진 모서리를 살짝 덮는 것만 예외).
  - 공책형(공유·화면, `layoutNotebookSheet`, 6차-2 P-1): 판 전체가 크림 종이. 각진 얇은 네이비 머리 칸 — 왼쪽 "□년 □월 □일 □요일"(년·월·일·요일 인쇄체, 숫자·요일 글자 손글씨), 오른쪽 "날씨" + 선으로 그린 아이콘 5개, 고른 날씨에 손으로 그린 동그라미(살짝 기울고 끝이 겹치는 타원). 오늘 한 일 = 인쇄체 라벨 + 손글씨 + 점선 밑줄. 그림 칸 = 얇은 네이비 사각 테두리, 사진 1장이면 흰 테두리 인화 사진처럼 +1.2° + 위 두 모서리 버터색 마스킹테이프(찢은 끝), 2장 이상은 칸 나눔 그대로, 0장이면 원고지 줄 증가. **원고지 8칸**(칸 = 내용 폭 ÷ 8, 줄 수는 남는 높이에 맞춰 — 사진 있으면 5줄), 칸선 연한 파랑·바깥 테두리 네이비·칸마다 십자 점선, 글자는 칸의 약 65%. 넘치면 "(이어서)" 장(원고지만, 8칸).
  - 사진카드형(화면 이름 "사진카드", 코드 `polaroid`, 6차-2 P-2): 크림 종이 + 모눈(약 5.5mm, 아주 옅은 파랑). 즉석사진 카드(틀 54:86, 사진 칸 46:62 — 세로 약 3:4, 위·양옆 여백 같고 아래가 넓다) −3°, 옅은 그림자, **사진은 첫 장 1장만**(가운데 cover 크롭, 크기 모르면 자르지 않음). 캡션은 아래 여백 가운데 마커색 손글씨 **1줄**(넘치면 "…", 글이 없으면 활동 라벨, 그것도 없으면 비움). 장식: 카드 위 버터색 마스킹테이프(반투명·찢은 끝), 오른쪽 아래 모서리 연파랑 줄무늬 테이프, 흰 테두리 스티커(그날 날씨 1 + 발자국·별), 오른쪽 아래 고무도장 날짜(이중 원 "2026 / 11.29", 잉크가 군데군데 빠진 모양 — 빠짐 무늬도 씨앗값 고정).
  - 네컷형: 네이비 프레임, 사진(칸 가로 4:3, **각진 모서리**, 사진 순서 그대로)·버터색 손글씨 제목 "{이름}의 {첫 번째 활동} 네컷"(활동 없으면 "하루", 이름 없으면 "오늘") + 양옆 손으로 그린 반짝이(+ 모양, 버터·흰색)·작은 정보 줄(IBM Plex Sans KR, onNavyCaption) "2026.11.29 · 맑음 · 산책"·흰 손글씨 글 묶음을 **판 세로 가운데**에 둔다. 4장 이상은 2×2(앞 4장) → 제목·정보 → 글 1줄, 3장은 2×2의 넷째 칸이 크림 날짜 카드(+날씨) → 제목·정보 → 글 1줄, 2장은 사진 한 줄 → 제목·정보 → 크림 글 카드(2줄, 글이 없으면 날짜 카드).
  - 사진관형(화면 이름 "사진관", 코드 `photoStrip`, `layoutPhotoStrip` — 셀프사진관 네컷 인화지): 판 바탕 따뜻한 미색 종이(`stripPaper` #F3EEE4), 가운데 흰 인화지(판 폭 74% × 높이 86%, 하단 공유 표시 자리를 피해 2.5mm 위) 시계 방향 2.5°(참고 이미지처럼 오른쪽이 내려감) + 오른쪽 아래 옅은 그림자. 인화지 = **같은 세로 띠 2줄**(오른쪽 = 왼쪽을 띠 폭만큼 옮긴 것) + 가운데 옅은 회색 자르는 점선. 띠마다 컷 4개(가로 10:7, 좌우 여백 같음·간격 일정·각진 모서리·가운데 cover 크롭), 컷 바탕 버터·연파랑·크림·연초록. 4장 이상 = 앞 4장 순서대로, 3장 = 넷째 컷이 크림 날짜 카드(+날씨), 2장 = 셋째 컷 크림 글 카드(손글씨 최대 2줄·넘치면 "…"·글이 없으면 활동 라벨) + 넷째 날짜 카드. 컷 아래 손글씨 제목 "{이름}의 {첫 번째 활동} 네컷"(네컷형과 같은 규칙, 1줄·넘치면 "…") + 작은 회색 날짜 "2026.12.03"(IBM Plex Sans KR) — 띠 안에 "펫클"·상표명 없음. 인화지 위 가운데 버터색 마스킹테이프(위 여백에만). 컷마다 모서리 18% 안에 낙서 1~2개(하트·+ 반짝이, 네이비·진한 버터 `butterDeep`·연파랑, 씨앗값 = 일기 id + 컷 번호 — 두 띠 같음). 엔진이 기울기·테이프·낙서 좌표까지 정하고 렌더러는 그리기만(같은 사진은 PDF에 한 번만). 제목은 이름을 쓰므로 캐시 키에 이름이 들어가고(`diaryPageTemplateUsesPetName` — 네컷·사진관), 화면은 반려동물 목록을 불러온 뒤에 그린다(빈 이름으로 한 번 그렸다 다시 그리지 않게).
  - 글 자르기: 엔진은 글꼴을 못 보므로 손글씨 실측보다 넉넉한 글자 폭 추정(`handGlyphEm`)으로 낱말 경계에서 줄을 나누고(`wrapHandText`), 넘치면 끊고 "…". 그 양식을 보고 있을 때만 이미지 아래 회색 안내 "글이 길어서 앞부분만 들어가요"(공책형은 자르지 않음).
  - 고르기: `DiaryPageScreen` 위쪽 칩 4개, 왼쪽부터 **사진관 / 네컷 / 사진카드 / 공책**(`kDiaryPageTemplateChipOrder`, 작은 미리보기 그림 + 이름 — 폴라로이드형은 화면 이름만 "사진카드", 코드 이름은 `polaroid` 그대로, 고른 칩 네이비 테두리). 저장값이 없으면 기본 **사진관**(`kDefaultDiaryPageTemplate`, 기본값으로 보여 준 것만으로는 저장하지 않음), 고른 양식을 기기에 기억(SharedPreferences `diary_page_template_v1`, 계정 무관 — 예전 저장값 그대로 유지), 이 일기에서 못 쓰면(사진관·네컷은 사진 1장 이하) 공책형. 첫 장 시트(K-3)의 썸네일·공유는 공책형 그대로.
  - 캐시: 캐시 키·파일 접두어에 양식 이름(네컷형은 이름도)을 넣어 양식마다 따로 재사용(`diary_page_preview/`, 로그아웃·탈퇴 때 삭제 그대로).
  - 양식 장식·글씨 색은 `BookPalette.templateColors`(네이비·버터·크림·모래·파랑 계열 — 연필색·마커색·칸선 파랑·십자 점선·스티커 모래(#D9C8A8 — 7차 S-0에서 #D6BE96에서 바꿈, 렌더러 버전 8)/연파랑·도장 잉크 포함)만 — 빨강·주황·분홍 계열 금지(테스트로 확인). 상표명("인생네컷" 등)을 쓰지 않는다. 마스코트는 사용자 장에 넣지 않는다(견본만 예외).
- **첫 장 시트**(K-3): 일기 쓰기 화면이 저장 신호(`diarySavedEventProvider`)를 올리고 메인 화면의 `DiarySavedListener`가 화면이 닫힌 뒤 처리 — 계정 첫 일기이고 `users/{uid}.firstDiaryPageShownAt`이 없을 때만 "{이름}의 그림일기 첫 장이 생겼어요" 시트(보여 준 시각 기록), 두 번째부터는 스낵바 "그림일기 장으로 볼 수 있어요 · 보기". 시트를 띄운 저장에서는 일기 알림 권유를 미룬다.
- **홈 캡션·견본**(K-5·K-6): 홈 일기 띠 "그림일기 {n}장이 모였어요 · 나만 볼 수 있어요"(그 반려동물 일기 수를 Firestore count() 집계로 — `DiaryRepository.countDiariesForPet`/`diaryCountForPetProvider`, 로딩·실패면 기존 캡션, 개수만). 빈 일기 화면의 견본 그림일기 장은 `assets/diary/sample_page.png`(공책형 공유판 — 3:4·원고지 8칸, 1x·2x, `tool/diary_sample/make_sample_page.dart`로 실제 엔진·렌더러 + pdftoppm으로 생성, 앱 실행 중에는 그리지 않음 — 같은 도구가 사진카드(폴라로이드형)·사진관 견본 PNG(사진관은 공유판 1080×1440, 견본이라 사진 자리에 구름이 그림)도 `build/diary_samples/`에 만든다, 앱 에셋 아님 — 네컷형 견본은 같은 그림 반복이라 만들지 않는다) — 견본에만 구름이 그림.
- **주문 오픈 알림 신청**(K-7): 책 미리보기의 토글이 `users/{uid}.bookOrderInterest = {on, updatedAt}`만 기록(푸시·이메일 없음, 탈퇴 시 users 문서와 함께 삭제). (K-8 온보딩 그림일기 줄은 7차 S-1에서 온보딩 3줄과 함께 빠졌고, 스위치에 따른 그림일기 문구는 시작 고르기 카드가 맡는다.)
- 위 표시·버튼은 전부 `diaryBookVisibleProvider`(fail-closed)를 따른다 — 닫히면 일기 기능은 이전과 똑같다.
- 미리보기 화면에만 워터마크 오버레이(하단 '미리보기 · 인쇄본에는 표시되지 않아요' + 가운데 옅은 대각선 '미리보기')와 110dpi 래스터 상한 — PDF(인쇄 파일)에는 그리지 않는다. 캡처 차단(FLAG_SECURE)은 하지 않는다.

## 그림일기 책 주문 (9차, 1.0.0+11)
- **흐름**: 미리보기 [책으로 주문하기](로그인 `requireLogin()`) → `BookOrderScreen`(`AppOpenAdSuppressor`): 제본 고르기(중철 "그림일기 공책 · 중철 — 가볍게 펼쳐 보는 공책" / 무선 "그림일기 책 · 무선 — 책꽂이에 꽂는 책", 카드마다 이 일기의 그 제본 쪽수·서버 가격, 고른 카드 네이비 테두리, 못 고르면 회색 + 이유) → 같은 책 한 권 더(최대 5, `extraCopyPrice`가 null이면 숨김) → 배송지(쇼핑 주문서와 같은 `ShippingAddressForm`) → 쿠폰(서버 확인 결과만) → 금액(`AppTextStyles.mono`, 취소선·할인율 없음) → 필수 동의 2개(주문 제작 상품 청약철회 제한 / 인쇄·배송 처리 위탁 — 개인정보처리방침 5항 인쇄 업체·택배사 줄과 같은 내용) → [{금액}원 결제하기](0원이면 "무료 제작권으로 주문하기"). 압박·이벤트 홍보 문구 없음.
- **인쇄는 운영자가**: 중철 = 북토리(한국학술정보(주)), 무선 = 와우프레스(와우프레스(주)). 운영자가 관리 도구로 인쇄용 PDF를 받아 인쇄소 사이트에 주문하고 수령지를 고객 주소로 적는다 — 인쇄소 자동 연동·스크래핑·개인정보 자동 전송은 만들지 않는다.
- **스위치(fail-closed)**: `config/book.enabled == true` + `config/book.orderEnabled == true` + `config/book_pricing`을 읽어 형식이 맞을 때만(`bookOrderOpenProvider`) — 하나라도 없음·false·오류·로딩이면 지금처럼 비활성 + "곧 주문할 수 있어요"와 주문 알림 신청 토글(K-7, 주문이 열리면 숨김). 결제는 8차 `paymentGatewayProvider` 규칙 그대로(결제 스위치 하나로 쇼핑·책 둘 다), 쿠폰으로 0원이면 결제를 부르지 않아 결제 스위치와 무관. 함수도 스위치를 다시 확인한다(`order-closed`).
- **제본·쪽수**(엔진, `BookSpec.binding`): 중철 4의 배수·64쪽까지, 무선 짝수·120쪽까지(미리보기 기본값은 무선 그대로). 모자라면 메모 쪽, 넘치면 오류 — 일기를 빼거나 자르지 않고 주문 화면에서 그 제본만 회색 "64쪽까지(120쪽까지) 만들 수 있어요", 둘 다 넘으면 "기간을 나눠서 만들어 주세요".
- **인쇄용 PDF**(`DiaryBookPrintService`, isolate, "인쇄용 파일 만드는 중 (n/m쪽)"): 미리보기와 같은 레이아웃·렌더러(배치를 다시 계산하지 않는다) + 도련 3mm(154×216mm, 배경색을 도련까지), 워터마크 없음(미리보기 화면 오버레이일 뿐), 사진 원본(2048px). `interior.pdf` = 레이아웃 전체 쪽(표지 포함, 주문 쪽수 그대로 — 무선은 앞표지 그림이 첫 내지 쪽), 무선은 `cover.pdf` 펼침면(도련 + 뒤표지 크림만 + 책등 + 앞표지 + 도련, 책등 = `print.perfect.spineMmPerPage × 쪽수 + spineMmBase`, 6mm 미만이면 책등 글자 없음), 중철 `print.saddle.separateCover`면 앞표지 따로. 업로드 전 임시본은 앱 캐시 `book_print/` — 업로드 뒤·로그아웃·탈퇴 때 삭제. 견본 인쇄 PDF는 `tool/diary_sample/make_print_samples.dart`.
- **가격은 앱에 박지 않는다**: `config/book_pricing`(운영자가 `tool/shop_admin` `book-pricing-set`으로) — 쪽수에 맞는 첫 구간 가격, 한 권 더, 배송비 주문당 1회, 제주·도서 `remoteExtraFee` 1회(8차와 같은 판정), `leadTimeText`(완료 화면, 없으면 문장 빼기). 서버 `functions/src/book_pricing.js` = 앱 `lib/diary_book/order/book_pricing.dart`(화면용) — 공용 픽스처 `functions/test/fixtures/book_pricing_cases.json`. 형식이 틀리면 주문 닫힘. 예시 숫자를 코드·테스트에 상수로 박지 않는다.
- **쿠폰** `book_coupons/{code}`(무료 제작권, 대문자·숫자 10자리, 0/O/1/I 없음, 클라이언트 읽기·쓰기 전면 거부): 책 1권 값(+`includesShipping`이면 배송비·도서 추가)을 뺀다, 한 권 더는 결제. 주문 만들 때 트랜잭션으로 30분 예약, 사용 확정은 결제 승인·0원 확정 때, 취소하면 되돌림, 만료되면 예약 해제. 조건을 넘으면(제본·쪽수) 적용하지 않고 이유만(차액 결제 없음).
- **서버**(2세대·asia-northeast3): `quoteBookOrder`·`createBookOrder`(→ `awaitingFile` + 업로드 경로 `book_print/{uid}/{orderId}/`)·`markBookFileUploaded`(pdf-lib로 interior 쪽수를 서버가 셈 → `pendingPayment` 또는 0원 `paid`(`paidBy: coupon`))·`confirmBookPayment`(`confirm-book-{id}`)·`cancelBookOrder`(`paid`만, `cancel-book-{id}`) + `purgeBookPrintFiles`(배송 완료 30일·취소·환불 7일, `filesPurgedAt`), `tossWebhook`(`book_` 주문 id는 book_orders), `expirePendingOrders`(책 `awaitingFile`·`pendingPayment` 24시간 → `expired` + 파일 삭제 + 쿠폰 예약 해제), 탈퇴 트리거(책 배송지 줄이기 + `book_print/{uid}/` 즉시 삭제). 앱은 인쇄 파일을 Storage에 올리고(백오프 6회, 실패면 "다시 시도") `markBookFileUploaded`를 부른다.
- **주문 데이터** `book_orders/{id}`(본인 읽기만, 클라이언트 create·update·delete 금지 — 쇼핑 `orders`와 같게): 상태 `awaitingFile → pendingPayment → paid → printing → shipped → delivered`, 그 밖 `cancelled`·`refunded`·`expired`·`reprint`, 알 수 없는 값은 `pendingPayment`. Storage `book_print/{uid}/{orderId}/`: 본인·그 주문이 `awaitingFile`일 때만·PDF·200MB 이하 쓰기, 읽기 본인.
- **주문 내역**(내 정보 > 내 그림일기 > 책 주문 내역, 쇼핑과 따로): `awaitingFile`·`pendingPayment`·`expired` 숨김, 배지 네이비 = 진행 중(제작 준비 중·제작 중·배송 중·다시 만드는 중) / 회색 = 끝남. 상세: 표지 썸네일(미리보기 캐시), `paid`일 때만 [주문 취소]("제작 전이라 전액 취소돼요"), 그 뒤로는 [불량·파손 문의](메일, 주문 번호 자동). 진행 중 책 주문이 있으면 회원 탈퇴를 쇼핑과 같은 문구로 멈춘다.
- **관리 도구** `tool/shop_admin/`: `book list|show|download|printing|ship|deliver|reprint|refund`, `coupon-create|coupon-list|coupon-show`, `book-pricing-set` — 상태는 정해진 순서로만.
- 공유할 때 `config/event.hashtag`가 있으면 클립보드에 복사 + 회색 스낵바 "해시태그를 복사했어요"(없으면 그대로, 팝업·자동 게시 없음). 사용자 책에 마스코트·"펫클"을 더하지 않는다(마지막 쪽 한 줄 그대로).

## 일기 사진 파이프라인
- 원본: 네이티브 압축(`flutter_image_compress`)으로 **긴 변 2048px, JPEG 품질 82**. 썸네일: **긴 변 480px, 품질 75**. 둘 다 EXIF 제거(위치 정보 포함). 긴 변 계산은 짧은 변 기준으로 동작하는 네이티브 압축기의 실제 동작을 보정한 값이라, `minWidth`/`minHeight`에 긴 변 값을 그대로 넣지 않는다(`lib/diary/diary_photo_processor.dart`의 `targetDiaryPhotoSize`).
- 한 일기당 **최대 사진 5장**(`kDiaryMaxPhotos`). 이 값을 낮추는 건 기존 6장 이상짜리 옛 일기를 지우거나 자르면 안 되고, 추가만 막는다.
- 저장을 누르면 사진 업로드(네트워크)를 기다리지 않고 바로 닫힌다 — 일기 문서를 먼저 만들고(`pendingPhotoCount`), 압축된 사진은 로컬 파일 + 대기열(SharedPreferences)에 기록한 뒤 백그라운드에서 동시 3장씩 올린다(`DiaryPhotoUploadQueueService`). 실패하면 지수 백오프로 자동 재시도(최대 6회)하고, 포기하면 "다시 시도" 버튼을 보여준다.
- 사진이 보이는 순서는 Storage 배열에 쌓이는 순서가 아니라 `DiaryPhoto.order` 필드로 정한다 — 동시 업로드·재시도로 완료 순서가 뒤섞여도 사용자가 고른 순서가 항상 유지된다.

## 알림 구조
- 예약 알림(`appointment_reminders`)과 일기 알림(`diary_reminders`)은 **완전히 다른 Android 알림 채널**이다. 한쪽을 손보다가 다른 쪽 채널 설정을 건드리지 않는다. iOS에서도 같은 이름의 카테고리·스레드 id로 따로 묶는다(`NotificationService.appointmentNotificationDetails`/`diaryNotificationDetails`).
- 알림 권한·정확한 시각 알람 권한이 없거나 요청이 실패해도 예외를 앱 밖으로 던지지 않는다 — 그 알림 기능만 조용히(그러나 로그는 남기고) 비활성화되고 나머지 앱은 정상 동작해야 한다.

## 빌드/환경 변수 (--dart-define)
- `KAKAO_NATIVE_KEY`, `KAKAO_REST_KEY`(지도 SDK·역지오코딩), `ADMOB_BANNER_UNIT_ID`, `ADMOB_APP_OPEN_UNIT_ID`(안드로이드), `ADMOB_BANNER_UNIT_ID_IOS`, `ADMOB_APP_OPEN_UNIT_ID_IOS`(iOS — 플랫폼마다 자기 값만 쓰고 없으면 그 플랫폼의 테스트 ID, `lib/config/admob_config.dart`). 값이 없으면 각각 "준비 중" 대체 화면 또는 구글 공개 테스트 광고 ID로 안전하게 대체된다 — 키 누락이 빌드·실행 자체를 막아선 안 된다.
- `TOSS_CLIENT_KEY`(토스페이먼츠 결제위젯 클라이언트 키, `lib/config/toss_config.dart`) — 없으면 빈 문자열이고 결제는 "결제 준비 중이에요"로 막힌다. 테스트 키(`test_gck_…`) 빌드는 폰 설치용으로만, 스토어 빌드엔 반드시 라이브 키(릴리스 빌드의 테스트 키는 `config/shop.allowTestKey` 없이는 결제가 열리지 않는다). 시크릿 키는 앱에 두지 않는다(서버 `TOSS_SECRET_KEY`).
- `ADMOB_APP_ID`는 dart-define이 아니라 `android/secrets.properties`(로컬 전용, 커밋 금지)에서 네이티브 매니페스트로 주입한다. iOS 네이티브 값은 `ios/Flutter/Secrets.xcconfig`(아래 "iOS" 절).

## iOS (1.0.0+6 — 맥 없이 Codemagic → TestFlight)
- **아이폰 전용**(`TARGETED_DEVICE_FAMILY = 1`), 최소 iOS **15.0**(Firebase 플러그인 요구 — 낮추면 빌드 실패). 아이패드·카카오 로그인·푸시(FCM)·인앱결제·심사 제출은 범위 밖. 플러그인은 전부 Swift Package Manager라 Podfile이 없다.
- **iOS 작업이 안드로이드 동작을 바꾸면 안 된다**: 플랫폼 분기는 `defaultTargetPlatform`으로(테스트에서 `debugDefaultTargetPlatformOverride`로 바꿀 수 있게), 안드로이드 경로는 원래 코드 그대로 둔다.
- **빌드**: `codemagic.yaml`의 `ios-testflight`(비밀값 없음, 직접 시작할 때만) → TestFlight에만 올린다. Flutter 버전 고정(지금 3.47.8). 환경 변수 그룹 `petcli_ios`의 이름·만드는 법·처음 할 일은 `tool/ios/README.md`.
- **비밀값 주입**: Info.plist의 `$(ADMOB_APP_ID_IOS)`·`$(GOOGLE_IOS_CLIENT_ID)`·`$(GOOGLE_REVERSED_CLIENT_ID)`는 `ios/Flutter/Secrets.xcconfig`(`.gitignore`, Codemagic이 환경 변수로 값 있는 줄만 써서 만든다)에서 온다. `Debug/Release.xcconfig`가 기본값(구글 공개 iOS 테스트 앱 ID 등) 뒤에 `#include? "Secrets.xcconfig"`로 읽어 파일이 없어도 빌드·실행된다(구글 로그인 버튼만 실패 안내). 예시는 `Secrets.xcconfig.example`(값 없음). dart-define 값은 Codemagic이 저장소 밖 임시 JSON으로 만들어 `--dart-define-from-file`로 넘긴다.
- **`GoogleService-Info.plist`는 절대 커밋하지 않는다**(`.gitignore`). Codemagic이 base64 환경 변수로 만들고, Xcode 빌드 단계 "Copy GoogleService-Info.plist"가 파일이 있을 때만 앱에 넣는다(없으면 경고만, Firebase 없이 빌드).
- 권한 문구(위치·사진 보관함·카메라·추적)는 1.0.0+6 지시서 문구 그대로다 — 바꿀 일이 있으면 테스트(`test/update_1_0_0_6_test.dart`)도 같이 고친다. `ITSAppUsesNonExemptEncryption = false`.
- **애플 로그인**: iOS에서만, 구글 버튼과 같은 54dp 알약(검정·공식 로고 `AppleLogoPainter`·시스템 글꼴). entitlements `com.apple.developer.applesignin`(App ID에도 Sign In with Apple을 켜야 서명된다). 이름은 처음 승인 때만 오므로 받으면 `displayName`으로 저장하고, 없으면 지금까지의 흐름 그대로. **회원 탈퇴**: 애플 계정은 무엇이든 지우기 전에 재인증으로 `authorizationCode`를 받아 `revokeTokenWithAuthorizationCode`로 철회한 뒤 기존 삭제 흐름 — 승인 창을 닫으면 아무것도 지우지 않고, 철회 실패는 로그만 남기고 탈퇴는 계속.
- **앱 추적 투명성(ATT)**: iOS에서만, 온보딩을 마친 뒤 처음 메인 화면에 들어왔을 때 **한 번**(`TrackingConsent.requestIfNeeded`, AppDelegate의 `petcli/tracking` 통로 — 패키지 없음). 이미 답했으면 다시 묻지 않고, 미리 설명하는 화면·보상 문구는 만들지 않는다. 묻는 동안 `adSuppressionProvider.during()`. **첫 광고 요청 전에** 묻는다 — iOS의 배너·앱 오프닝 광고 로드는 답이 정해질 때까지 기다리고, 허용이 아니면 비맞춤(`nonPersonalizedAds: true`). 안드로이드 광고 요청은 그대로 `const AdRequest()`.
- **iOS 알림 권한**: 앱 시작·초기화 때 묻지 않는다(`DarwinInitializationSettings` 요청 값 전부 false). 예약 알림 저장·일기 알림 켜기(시트, 설정 토글은 iOS에서만) 순간에만 `requestPermission`. iOS 예약 알림 64개 한도 — 지금 최대치는 일기 14 + 앞으로의 예약당 1 + 테스트 1(예약 49건까지 안), iOS에서만 걸린 수를 로그로 남긴다.
- iOS는 앱 업데이트마다 앱 폴더 경로가 바뀐다 — 파일 **절대 경로**를 SharedPreferences 등에 저장하면 iOS에서는 다시 찾아야 한다(사진 업로드 대기열은 `DiaryPhotoUploadQueueStore.load`가 지금 폴더의 같은 이름 파일로 옮겨 읽는다).
- 아이콘은 `flutter_launcher_icons`(`ios: true`, `remove_alpha_ios: true`). 이 도구는 iOS 생성 때 `project.pbxproj`의 `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`를 `AppIcon`으로 잘못 바꾸니 다시 돌리면 `YES`로 되돌린다. 런치 스크린 배경은 네이비 `#1B4D8C`.

## 작업 규칙
- 모든 커밋은 브랜치 **`claude/new-session-b97g5o`** 에만 쌓는다. 다른 브랜치로 푸시하지 않는다.
- `intl`은 **0.20.3 고정** — `pubspec.yaml`을 건드리는 모든 작업에서 이 줄이 그대로인지 확인한다.
- 커밋 전에 항상 `flutter analyze` 0건, `flutter test` 전부 통과를 확인한다. `functions/`나 `tool/shop_admin/`을 고치면 `npm test`(functions)·`node --test`(shop_admin)도 통과시킨다.
- 다음은 절대 커밋하지 않는다: `android/key.properties`, `*.jks`/`*.keystore`, `android/secrets.properties`, `google-services.json`, `GoogleService-Info.plist`, `ios/Flutter/Secrets.xcconfig`, App Store Connect API 키(`*.p8`)·인증서(`*.p12`)·프로비저닝 프로필(`*.mobileprovision`), Firebase 서비스 계정 JSON·토스 시크릿 키, 그 안의 키 값을 코드·커밋 메시지에 평문으로 남기는 것. (`android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, `ios/Flutter/Secrets.xcconfig`, `*.p8`/`*.p12`/`*.mobileprovision`은 루트 `.gitignore`의 무시 목록에 등록됨 — 저장소에 존재하지 않으며, 다른 경로에 두게 되면 그 경로도 무시 목록에 추가할 것.)

## 하지 말 것
- 사용자 리뷰·제보·평점·커뮤니티 기능, 앱 자체 병원 평점/별점.
- 병원으로부터 어떤 형태의 돈도 받지 않는다(광고·상단노출·추천·제휴·입점·예약수수료 모두 금지).
- 일반 제3자 광고(AdMob)는 아래 자리에만 허용하고, 배너는 "광고"로 표시한다.
  - 화면 하단 고정 배너(검색결과·병원 상세의 `bottomNavigationBar` 자리), 정해진 홈 영역(홈 목록 맨 끝).
  - 병원과 무관한 화면(내 정보, 쇼핑 등)의 스크롤 목록 끝 인라인 배너.
  - 스크롤 목록 맨 끝 인라인 배너 5곳(광고 자리 추가, 1.0.0+11 — 전부 `GlobalBannerAd(inline: true)` 하나, 위 간격 `AppSpacing.section`, 목록 중간에 끼우지 않음): 우리 아이 > 일기(일기 1편 이상, 마지막 카드 다음 — `ListView.builder`의 `itemCount + 1` 마지막 칸, 아래 여백 96은 배너 아래), 우리 아이 > 캘린더(바깥 목록 맨 끝, 항상), 우리 아이 > 진료기록(기록 1건 이상), 쇼핑 주문 내역(주문 1건 이상, 상세 없음), 그림일기 책 주문 내역(주문 1건 이상, 상세 없음). `test/ad_placement_test.dart`가 지킨다. 애드몹 `app-ads.txt`는 `legal_site/public/app-ads.txt`(구글 한 줄, 게시자 ID는 공개 값) — 호스팅 `https://petclinic-1353c.web.app/app-ads.txt`, 플레이 콘솔 웹사이트 칸이 이 주소여야 한다.
  - 앱 오프닝 광고: 기존 `AppOpenAdGate`/`AppOpenAdManager` 규칙 유지 — 콜드 스타트에는 띄우지 않고, 백그라운드 복귀 시에만 쿨다운(4시간)을 지나야 뜬다. 진행 중인 흐름 위에는 뜨지 않는다(`lib/ads/app_open_ad_gate.dart`의 `shouldTryAppOpenAd`):
    - 메인 탭 화면(MainShell)의 라우트가 최상단일 때만 시도한다. 그 위에 다른 화면·시트·다이얼로그가 떠 있으면 이번 복귀는 건너뛰고, 광고가 안 떴으니 쿨다운도 소모하지 않는다.
    - `adSuppressionProvider`(`lib/ads/app_open_ad_suppression.dart`) 카운터가 0보다 크면 건너뛴다. 화면은 `AppOpenAdSuppressor`로 감싸 마운트 동안 올리고 dispose에서 반드시 내리며, 화면이 아닌 흐름은 `during()`(try/finally)로 감싼다. 현재 적용: 일기 작성·수정, 진료기록·예약 입력, 반려동물 추가·수정, 로그인·회원가입(이메일·나이/성별·반려동물 단계), 쇼핑 주문서, 사진 선택·카메라, 회원 탈퇴 흐름, 그림일기 장 공유(`shareDiaryPage`), iOS 추적 허용(ATT) 요청, 시작 고르기("무엇부터 해 볼까요?"), 쇼핑 결제(결제위젯 화면 전체 + 결제 요청 중 `during()` — 카드사 앱으로 나갔다 오는 구간), 그림일기 책 주문서·책 결제(같은 결제위젯). 새 입력·결제 흐름을 만들면 여기에 추가한다.
    - 건너뛴 경우에도 지난 예약 확인 시트가 기다리는 흐름 종료 신호(`appOpenAdFlowSettledProvider`)는 올린다.
    - 실제 백그라운드(hidden/paused)를 거친 복귀만 센다 — 위치 권한 창 같은 시스템 창은 앱을 inactive까지만 보내므로 복귀가 아니다. 앱 실행 후 첫 복귀는 건너뛰고, 억제가 풀린 지 2초(`AppOpenAdSuppression.releaseGrace`) 안의 복귀도 건너뛴다(권한·사진 선택 결과가 복귀 알림보다 먼저 끝나는 경우). 위치 권한 요청(`LocationNotifier.requestAndFetch`)은 `during()`으로 감싸 있다.
  - 금지(그대로): 검색창 위, 병원 데이터 카드 안·사이·바로 인접, 병원 상세의 데이터 영역에는 광고·제휴 카드를 넣지 않는다.
  - 그 밖에 넣지 않는 곳: 입력·흐름 화면(일기·진료기록·예약·반려동물 입력, 사진 선택, 로그인·가입, 시작 고르기, 장바구니, 쇼핑·책 주문서·결제, 주문 완료, 회원 탈퇴), 일기 상세, 그림일기 장 보기·공유, 그림일기 책 미리보기, 상품 상세, 병원 데이터 화면(저장한 병원·비교·진료비 시세·지도 — 검색결과·병원 상세 하단 고정 배너는 그대로), 내용 없이 광고만 남는 빈 화면.
- 펫보험 등 제휴(CPA)와 쇼핑 추천은 "제휴"/"판매" 표시를 하고 병원 데이터와 떨어진 위치에만 둔다.
- 쇼핑 추천 로직이 진료기록·일기 내용을 들여다보는 것(Pet 프로필만 허용).
- 일기에 "연속 ○일" 같은 압박형 장치를 넣는 것.
- 진료기록·예약에 미래 날짜를 저장하는 것.
- 위치 권한을 앱 시작 시 한꺼번에 강제 요청하는 것(해당 기능 진입 시에만).
- localStorage 등 브라우저 스토리지(네이티브 앱이라 의미 없음).
- 예약 알림 채널과 일기 알림 채널을 섞어 쓰는 것.
- `intl` 버전을 임의로 올리거나 되돌리는 것.
