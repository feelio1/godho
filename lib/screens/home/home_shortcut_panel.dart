import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';

/// 홈 아래쪽 바로가기 묶음(7차 S-3) — 옅은 바탕 한 장에 줄마다 아이콘 · 이름 ·
/// (보조 한 줄) · 꺾쇠, 줄 사이 얇은 선.
class HomeShortcutPanel extends StatelessWidget {
  final List<HomeShortcut> items;

  const HomeShortcutPanel({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('home_shortcut_panel'),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: AppColors.softPanel, borderRadius: BorderRadius.circular(AppRadius.card)),
      child: Column(
        children: [
          for (final (i, item) in items.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14, color: AppColors.borderCard),
            _Row(item: item),
          ],
        ],
      ),
    );
  }
}

class HomeShortcut {
  final IconData icon;
  final String label;
  final String? caption;
  final VoidCallback onTap;

  const HomeShortcut({required this.icon, required this.label, this.caption, required this.onTap});
}

class _Row extends StatelessWidget {
  final HomeShortcut item;

  const _Row({required this.item});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: item.onTap,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(item.icon, size: 24, color: AppColors.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: item.label,
                    children: [
                      if (item.caption != null)
                        TextSpan(
                          text: ' · ${item.caption}',
                          style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 16, color: AppColors.textPrimary),
                ),
              ),
              const Icon(Icons.chevron_right, size: 20, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}
