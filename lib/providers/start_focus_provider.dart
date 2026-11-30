import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/start_focus_prefs.dart';

/// 홈 화면 주제(7차 S-3) — 저장값이 없으면 동물병원 홈. 설정에서 바꾸면 홈이
/// 바로 바뀐다(S-5).
class StartFocusNotifier extends AsyncNotifier<StartFocus> {
  static const _prefs = StartFocusPrefs();

  @override
  Future<StartFocus> build() async => await _prefs.load() ?? kDefaultStartFocus;

  Future<void> select(StartFocus focus) async {
    state = AsyncValue.data(focus);
    await _prefs.save(focus);
  }
}

final startFocusProvider = AsyncNotifierProvider<StartFocusNotifier, StartFocus>(StartFocusNotifier.new);
