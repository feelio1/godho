/// 토스페이먼츠 결제위젯 클라이언트 키 — `--dart-define=TOSS_CLIENT_KEY=...`로만
/// 넣는다(8차 T-11). 값이 없으면 빈 문자열이고, 결제 버튼은 "결제 준비 중이에요"로
/// 막힌다. 시크릿 키는 앱에 두지 않는다(서버 Secret Manager `TOSS_SECRET_KEY`).
const String tossClientKey = String.fromEnvironment('TOSS_CLIENT_KEY', defaultValue: '');

/// 테스트 키(`test_`로 시작)인지 — 결제 화면에 "테스트 결제" 칩을 띄우고, 릴리스
/// 빌드에서는 `config/shop.allowTestKey == true`일 때만 결제를 연다.
bool isTossTestKey(String key) => key.startsWith('test_');
