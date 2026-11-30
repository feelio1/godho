import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/start_focus_prefs.dart';
import '../diary_book/providers/diary_book_switch.dart';
import '../shop/providers/shop_providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimens.dart';
import '../utils/keep_words.dart';

/// 시작 고르기 카드 문구(7차 S-2) — 혜택·이벤트·"무료"·압박 문구 없음.
({String title, String subtitle}) startFocusCardText(StartFocus focus, {required bool diaryBookOpen}) => switch (focus) {
      StartFocus.diary => diaryBookOpen
          ? (title: '우리 아이 그림일기', subtitle: '사진 한 장으로 그림일기 한 장')
          : (title: '우리 아이 일기 · 진료기록', subtitle: '일기와 진료기록을 한곳에'),
      StartFocus.hospital => (title: '동물병원 확인', subtitle: '운영 기록 · 동네 진료비를 공공데이터로'),
      StartFocus.shop => (title: '우리 아이 용품', subtitle: '필요한 용품을 한곳에서'),
    };

/// 설정의 "홈 화면" 줄에 보일 짧은 이름.
String startFocusShortLabel(StartFocus focus, {required bool diaryBookOpen}) => switch (focus) {
      StartFocus.diary => diaryBookOpen ? '그림일기' : '일기 · 진료기록',
      StartFocus.hospital => '동물병원',
      StartFocus.shop => '용품',
    };

/// 지금 보여 줄 카드들 — 용품 카드는 쇼핑 스위치가 확실히 열렸을 때만(닫힘·로딩·
/// 오류는 카드 없음, fail-closed).
List<StartFocus> visibleStartFocusCards(WidgetRef ref) => [
      StartFocus.diary,
      StartFocus.hospital,
      if (ref.watch(shopEnabledProvider).value == true) StartFocus.shop,
    ];

/// 카드 목록(시작 고르기 화면과 설정 시트가 같이 쓴다). [selected] 카드는
/// 네이비로 채운다.
class StartFocusCardList extends ConsumerWidget {
  final StartFocus? selected;
  final ValueChanged<StartFocus> onTap;

  const StartFocusCardList({super.key, this.selected, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(diaryBookVisibleProvider);
    final cards = visibleStartFocusCards(ref);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, focus) in cards.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          StartFocusCard(
            focus: focus,
            diaryBookOpen: book,
            selected: focus == selected,
            onTap: () => onTap(focus),
          ),
        ],
      ],
    );
  }
}

class StartFocusCard extends StatelessWidget {
  final StartFocus focus;
  final bool diaryBookOpen;
  final bool selected;
  final VoidCallback onTap;

  const StartFocusCard({
    super.key,
    required this.focus,
    required this.diaryBookOpen,
    required this.selected,
    required this.onTap,
  });

  static IconData iconFor(StartFocus focus) => switch (focus) {
        StartFocus.diary => Icons.sticky_note_2_outlined,
        StartFocus.hospital => Icons.add_box_outlined,
        StartFocus.shop => Icons.shopping_bag_outlined,
      };

  @override
  Widget build(BuildContext context) {
    final text = startFocusCardText(focus, diaryBookOpen: diaryBookOpen);
    final fg = selected ? Colors.white : AppColors.textPrimary;
    final radius = BorderRadius.circular(AppRadius.card);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        key: ValueKey('start_focus_card_${focus.name}'),
        color: selected ? AppColors.primary : AppColors.surfaceLight,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 14, 18),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(iconFor(focus), size: 26, color: AppColors.primary),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(keepWords(text.title), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg)),
                      const SizedBox(height: 4),
                      Text(
                        keepWords(text.subtitle),
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: selected ? Colors.white.withValues(alpha: 0.85) : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
