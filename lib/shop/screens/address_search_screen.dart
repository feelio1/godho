import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import '../data/address_search.dart';

/// 주소 검색 화면(8차 T-7) — 검색칸 → 결과(도로명 주소 + 회색 지번 주소 + 우편번호) →
/// 고르면 그 결과를 돌려준다. 검색이 실패하면 [AddressSearchScreen.unavailable]을
/// 돌려줘 주문서가 직접 입력으로 연다. 검색어·결과는 저장하지 않는다.
class AddressSearchScreen extends ConsumerStatefulWidget {
  const AddressSearchScreen({super.key});

  /// 검색을 쓸 수 없어 직접 입력으로 돌아갈 때 돌려주는 표시.
  static const unavailable = AddressResult(roadAddress: '', jibunAddress: '', zip: '');

  @override
  ConsumerState<AddressSearchScreen> createState() => _AddressSearchScreenState();
}

class _AddressSearchScreenState extends ConsumerState<AddressSearchScreen> {
  final _controller = TextEditingController();
  List<AddressResult>? _results;
  bool _loading = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    setState(() => _loading = true);
    try {
      final results = await ref.read(addressSearchProvider).search(q);
      if (mounted) setState(() => _results = results);
    } on AddressSearchUnavailable {
      if (mounted) Navigator.of(context).pop(AddressSearchScreen.unavailable);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = _results;
    return Scaffold(
      appBar: AppBar(title: const Text('주소 검색')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.page, 12, AppSpacing.page, 8),
            child: TextField(
              key: const ValueKey('address_query'),
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: '도로명·지번 주소 (예: 월드컵로 1)',
                suffixIcon: IconButton(icon: const Icon(Icons.search), tooltip: '검색', onPressed: _search),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: results == null
                ? const SizedBox.shrink()
                : results.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(AppSpacing.page),
                        child: Text(
                          '찾은 주소가 없어요. 도로명과 건물 번호를 함께 적어 보세요.',
                          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 12),
                        itemCount: results.length,
                        separatorBuilder: (context, i) => const Divider(height: 1, color: AppColors.borderMuted),
                        itemBuilder: (context, i) {
                          final r = results[i];
                          return ListTile(
                            onTap: () => Navigator.of(context).pop(r),
                            title: Text(r.roadAddress, style: const TextStyle(fontSize: 15)),
                            subtitle: r.jibunAddress.isEmpty
                                ? null
                                : Text(r.jibunAddress, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                            trailing: Text(r.zip, style: AppTextStyles.mono(size: 14, color: AppColors.textSecondary)),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
