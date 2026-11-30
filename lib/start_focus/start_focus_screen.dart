import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ads/app_open_ad_suppression.dart';
import '../data/app_analytics.dart';
import '../data/start_focus_prefs.dart';
import '../providers/start_focus_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimens.dart';
import '../utils/keep_words.dart';
import '../widgets/mascot_image.dart';
import 'start_focus_cards.dart';

/// "무엇부터 해 볼까요?"(7차 S-2) — 온보딩 바로 뒤, 첫 실행 한 번만. 카드를 누르면
/// 저장하고 [onDone](메인 화면 홈 탭으로). [건너뛰기]는 동물병원 홈.
class StartFocusScreen extends ConsumerStatefulWidget {
  final VoidCallback onDone;

  const StartFocusScreen({super.key, required this.onDone});

  @override
  ConsumerState<StartFocusScreen> createState() => _StartFocusScreenState();
}

class _StartFocusScreenState extends ConsumerState<StartFocusScreen> {
  StartFocus? _pressed;
  bool _busy = false;

  Future<void> _finish(StartFocus focus, {required String event}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _pressed = event == 'skipped' ? null : focus;
    });
    await ref.read(startFocusProvider.notifier).select(focus);
    await ref.read(appAnalyticsProvider).logEvent('start_focus_selected', {'focus': event});
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return AppOpenAdSuppressor(
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.page),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 40),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              keepWords('무엇부터 해 볼까요?'),
                              style: const TextStyle(
                                fontSize: 28,
                                height: 1.35,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.5,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const MascotImage(size: 64),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '나중에 내 정보 > 설정에서 바꿀 수 있어요',
                        style: TextStyle(fontSize: 14.5, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 28),
                      StartFocusCardList(
                        selected: _pressed,
                        onTap: (focus) => _finish(focus, event: focus.name),
                      ),
                      const Spacer(),
                      const SizedBox(height: 24),
                      Center(
                        child: TextButton(
                          onPressed: () => _finish(StartFocus.hospital, event: 'skipped'),
                          child: const Text(
                            '건너뛰기',
                            style: TextStyle(
                              fontSize: 15,
                              color: AppColors.textSecondary,
                              decoration: TextDecoration.underline,
                              decorationColor: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
