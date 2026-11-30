import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/onboarding_prefs.dart';
import '../data/start_focus_prefs.dart';
import '../providers/nav_provider.dart';
import '../start_focus/start_focus_screen.dart';
import '../theme/app_colors.dart';
import 'onboarding_screen.dart';

enum _GateStage { loading, onboarding, chooser, app }

/// 앱 시작 시 온보딩을 이미 봤는지 확인해, 처음이면 온보딩 한 장 → 시작 고르기
/// ("무엇부터 해 볼까요?", 7차 S-1·S-2)를, 이미 봤으면 [child](앱 본편)를
/// 보여준다 — 최초 1회만, 로그인 여부와 무관하다.
///
/// 온보딩을 이미 본 기존 사용자에게는 시작 고르기를 보여주지 않는다(홈은 기본
/// 동물병원). 온보딩을 다 봤다는 표시는 시작 고르기를 마친 뒤에 남긴다 — 고르기
/// 도중 앱을 닫으면 다음 실행에 온보딩부터 다시.
class OnboardingGate extends ConsumerStatefulWidget {
  final Widget child;

  const OnboardingGate({super.key, required this.child});

  @override
  ConsumerState<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends ConsumerState<OnboardingGate> {
  static const _prefs = OnboardingPrefs();
  static const _focusPrefs = StartFocusPrefs();

  _GateStage _stage = _GateStage.loading;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seen = await _prefs.hasSeenOnboarding();
    if (mounted) setState(() => _stage = seen ? _GateStage.app : _GateStage.onboarding);
  }

  /// 로그인 화면에서 돌아오면 — 아직 고르지 않았으면 시작 고르기, 골랐으면 본편.
  Future<void> _afterLogin() async {
    final chosen = await _focusPrefs.load();
    if (chosen != null) {
      await _complete();
    } else if (mounted) {
      setState(() => _stage = _GateStage.chooser);
    }
  }

  Future<void> _complete() async {
    await _prefs.markOnboardingSeen();
    // 앱은 늘 홈 탭에서 시작한다(S-3).
    ref.read(selectedTabProvider.notifier).state = AppTab.home.index;
    if (mounted) setState(() => _stage = _GateStage.app);
  }

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      // SharedPreferences를 읽는 아주 짧은 순간 — 흰 화면 깜빡임 대신 앱
      // 배경색만 깔아둔다.
      _GateStage.loading => const ColoredBox(color: AppColors.backgroundLight),
      _GateStage.onboarding => OnboardingScreen(
          onStart: () => setState(() => _stage = _GateStage.chooser),
          onLoginReturned: _afterLogin,
        ),
      _GateStage.chooser => StartFocusScreen(onDone: _complete),
      _GateStage.app => widget.child,
    };
  }
}
