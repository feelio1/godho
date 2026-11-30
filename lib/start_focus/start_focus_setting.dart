import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/start_focus_prefs.dart';
import '../diary_book/providers/diary_book_switch.dart';
import '../providers/start_focus_provider.dart';
import '../shop/providers/shop_providers.dart';
import '../theme/app_colors.dart';
import '../widgets/picker_sheet_chrome.dart';
import 'start_focus_cards.dart';

/// 설정 > "홈 화면"(7차 S-5) — 지금 홈 주제를 보여 주고, 누르면 시작 고르기와 같은
/// 카드 시트(용품 카드는 쇼핑 스위치가 열렸을 때만). 고르면 홈이 바로 바뀐다.
class StartFocusSettingTile extends ConsumerWidget {
  const StartFocusSettingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(startFocusProvider).value ?? kDefaultStartFocus;
    // 쇼핑이 닫혀 있으면 홈은 실제로 동물병원 홈이다 — 보이는 그대로 적는다.
    final shown = saved == StartFocus.shop && ref.watch(shopEnabledProvider).value != true ? StartFocus.hospital : saved;
    return ListTile(
      key: const ValueKey('settings_home_focus'),
      contentPadding: EdgeInsets.zero,
      title: const Text('홈 화면'),
      subtitle: const Text('홈 탭에서 먼저 보여 줄 내용을 정해요.'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            startFocusShortLabel(shown, diaryBookOpen: ref.watch(diaryBookVisibleProvider)),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.primary),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textSecondary),
        ],
      ),
      onTap: () => showStartFocusSheet(context, current: shown),
    );
  }
}

Future<void> showStartFocusSheet(BuildContext context, {required StartFocus current}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => PickerSheetChrome(
      title: '홈 화면',
      heightFactor: 0.62,
      child: Consumer(
        builder: (context, ref, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: StartFocusCardList(
            selected: current,
            onTap: (focus) async {
              await ref.read(startFocusProvider.notifier).select(focus);
              if (sheetContext.mounted) Navigator.of(sheetContext).pop();
            },
          ),
        ),
      ),
    ),
  );
}
