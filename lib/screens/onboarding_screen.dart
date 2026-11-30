import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimens.dart';
import '../utils/keep_words.dart';
import '../widgets/brand_mark.dart';
import '../widgets/mascot_image.dart';
import 'login_screen.dart';

/// 첫 실행 온보딩 — 한 장(7차 S-1): 위 버터색 바탕에 구름이 그림, "펫클"과 한 줄,
/// 아래 공공데이터 안내 + [시작하기] + 로그인. "할 수 있는 것 3줄"은 뺐다.
///
/// [시작하기]는 [onStart](시작 고르기로), 로그인은 로그인 화면을 거쳐
/// [onLoginReturned](아직 고르지 않았으면 시작 고르기로). 과장·혜택 미끼·평가
/// 표현은 쓰지 않는다(CLAUDE.md 원칙 1·워딩 규칙).
class OnboardingScreen extends StatelessWidget {
  final VoidCallback onStart;
  final VoidCallback onLoginReturned;

  const OnboardingScreen({super.key, required this.onStart, required this.onLoginReturned});

  Future<void> _login(BuildContext context) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoginScreen()));
    if (context.mounted) onLoginReturned();
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 340 + padding.top,
                    padding: EdgeInsets.only(top: padding.top + 24, bottom: 16, left: 24, right: 24),
                    decoration: const BoxDecoration(
                      color: AppColors.warmBackground,
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
                    ),
                    child: Image.asset(
                      'assets/mascot/home_banner.png',
                      fit: BoxFit.contain,
                      alignment: Alignment.bottomCenter,
                      semanticLabel: '구름이와 고양이',
                      errorBuilder: (context, error, stackTrace) => const Center(child: MascotImage(size: 140)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.page + 8, 36, AppSpacing.page + 8, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const BrandMark(fontSize: 34, showIcon: false, color: AppColors.primary),
                        const SizedBox(height: 16),
                        Text(
                          keepWords('우리 아이 기록과\n동물병원 정보를 한곳에'),
                          style: const TextStyle(
                            fontSize: 22,
                            height: 1.45,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Padding(
                    padding: EdgeInsets.fromLTRB(AppSpacing.page + 4, 32, AppSpacing.page + 4, padding.bottom + 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          '공공데이터 기반 · 병원으로부터 비용을 받지 않아요',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: onStart, child: const Text('시작하기')),
                        const SizedBox(height: 4),
                        TextButton(
                          onPressed: () => _login(context),
                          child: const Text(
                            '이미 계정이 있어요 · 로그인',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
