/// 씨앗값으로 정해지는 값(같은 입력 → 항상 같은 값) — 엔진(낙서 자리)과 렌더러(손글씨
/// 흔들림·찢은 끝·잉크 빠짐)가 같이 쓴다. 순수 Dart.
library;

/// 문자열의 안정적인 씨앗값(FNV-1a 32비트) — 실행마다 달라지는 hashCode 대신.
int stableTextSeed(String text) {
  var h = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// 씨앗값·순번·종류로 정해지는 0~1 값(같은 입력 → 항상 같은 값).
double seededUnit(int seed, int index, int salt) {
  var x = (seed ^ ((index + 1) * 0x9E3779B1) ^ ((salt + 1) * 0x85EBCA77)) & 0xFFFFFFFF;
  x ^= x >> 16;
  x = (x * 0x7feb352d) & 0xFFFFFFFF;
  x ^= x >> 15;
  x = (x * 0x846ca68b) & 0xFFFFFFFF;
  x ^= x >> 16;
  return x / 0xFFFFFFFF;
}
