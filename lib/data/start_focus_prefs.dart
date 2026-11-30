import 'package:shared_preferences/shared_preferences.dart';

/// 첫 실행에 고른 "무엇부터 해 볼까요?"(7차 S-2) — 홈 화면을 어느 주제로 보일지.
enum StartFocus { diary, hospital, shop }

/// 고른 적이 없으면(기존 사용자 포함) 동물병원 홈.
const StartFocus kDefaultStartFocus = StartFocus.hospital;

/// `start_focus_v1` = `diary | hospital | shop` — 기기 로컬(SharedPreferences,
/// 계정·서버 무관). 읽기·쓰기가 실패해도 예외를 던지지 않는다.
class StartFocusPrefs {
  const StartFocusPrefs();

  static const key = 'start_focus_v1';

  /// 저장된 값 — 없거나 알 수 없는 값이면 null(= 아직 고르지 않음).
  Future<StartFocus?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(key);
      for (final f in StartFocus.values) {
        if (f.name == name) return f;
      }
    } catch (_) {}
    return null;
  }

  Future<void> save(StartFocus focus) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, focus.name);
    } catch (_) {}
  }
}
