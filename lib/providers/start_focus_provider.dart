import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/start_focus_prefs.dart';

/// 홈 화면 주제(7차 S-3) — 저장값이 없으면 동물병원 홈. 설정에서 바꾸면 홈이
/// 바로 바뀐다(S-5).
class StartFocusNotifier extends AsyncNotifier<StartFocus> {
  static const _prefs = StartFocusPrefs();

  @override
  Future<StartFocus> build() async => await _prefs.load() ?? kDefaultStartFocus;

  /// 고른 주제를 저장하고 홈을 바꾼다. 첫 로드([build], SharedPreferences 읽기)가 끝나기
  /// 전에 불리면(첫 실행 시작 고르기 — provider를 처음 읽는 게 이 호출) 늦게 끝난 첫 로드가
  /// "저장값 없음 → hospital"로 고른 값을 덮어쓰므로, 먼저 첫 로드를 기다린 뒤 저장·반영한다.
  Future<void> select(StartFocus focus) async {
    try {
      await future;
    } catch (_) {
      // 첫 로드가 실패해도 고른 값은 그대로 반영한다.
    }
    await _prefs.save(focus);
    state = AsyncValue.data(focus);
  }
}

final startFocusProvider = AsyncNotifierProvider<StartFocusNotifier, StartFocus>(StartFocusNotifier.new);
