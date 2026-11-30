import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';

/// 견본 그림일기 장(앱 에셋 `assets/diary/sample_page.png`) + 왼쪽 위 회색 "견본"
/// 칩 — 빈 일기 화면과 그림일기 홈(게스트·반려동물 0마리)이 같이 쓴다. 앱
/// 에셋이라 게스트에게 보여 줘도 된다(사용자 데이터 아님).
class SampleDiaryPageImage extends StatelessWidget {
  final double width;

  const SampleDiaryPageImage({super.key, this.width = 240});

  static const assetPath = 'assets/diary/sample_page.png';

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.borderCard),
            borderRadius: BorderRadius.circular(6),
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(assetPath, width: width, semanticLabel: '견본 그림일기 장'),
        ),
        Positioned(
          left: 8,
          top: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.closedBg, borderRadius: BorderRadius.circular(AppRadius.pill)),
            child: const Text(
              '견본',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.closedText),
            ),
          ),
        ),
      ],
    );
  }
}
