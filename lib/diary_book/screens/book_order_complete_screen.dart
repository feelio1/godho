import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import 'book_order_history_screen.dart';

/// "주문이 접수됐어요"(9차) — 서버 승인(또는 0원 쿠폰 확정) 뒤에만 온다. 출발 안내는
/// `config/book_pricing.leadTimeText`가 있을 때만.
class BookOrderCompleteScreen extends StatelessWidget {
  final String orderId;
  final int amount;
  final String? method;
  final String? receiptUrl;
  final bool byCoupon;
  final String? leadTimeText;

  const BookOrderCompleteScreen({
    super.key,
    required this.orderId,
    required this.amount,
    this.method,
    this.receiptUrl,
    required this.byCoupon,
    this.leadTimeText,
  });

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(label, style: const TextStyle(fontSize: 14.5, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(
              value,
              style: AppTextStyles.mono(size: 15, weight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: const Text('주문 완료')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.page,
          24,
          AppSpacing.page,
          AppSpacing.page + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          const Icon(Icons.check_circle_outline, size: 56, color: AppColors.primary),
          const SizedBox(height: 12),
          const Text(
            '주문이 접수됐어요',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          if (leadTimeText != null) ...[
            const SizedBox(height: 6),
            Text(
              leadTimeText!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.cardLarge),
              child: Column(
                children: [
                  row('주문 번호', orderId),
                  row('결제 금액', '${NumberFormat('#,###').format(amount)}원'),
                  row('결제 수단', byCoupon ? '무료 제작권' : (method ?? '확인 중')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (receiptUrl != null) ...[
            OutlinedButton(
              onPressed: () => launchUrl(Uri.parse(receiptUrl!), mode: LaunchMode.externalApplication),
              child: const Text('영수증 보기'),
            ),
            const SizedBox(height: 10),
          ],
          FilledButton(
            key: const ValueKey('book_order_history'),
            onPressed: () => Navigator.of(
              context,
            ).pushReplacement(MaterialPageRoute(builder: (_) => const BookOrderHistoryScreen())),
            child: const Text('책 주문 내역 보기'),
          ),
        ],
      ),
    );
  }
}
