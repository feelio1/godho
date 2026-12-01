import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import '../data/shop_functions.dart';
import 'order_history_screen.dart';

/// "주문이 완료됐어요"(8차 T-3) — 서버 승인(confirmShopPayment)이 끝난 뒤에만 온다.
/// 주문 번호·결제 금액·결제 수단, [영수증 보기](토스 영수증 주소가 있을 때), [주문 내역 보기].
class OrderCompleteScreen extends StatelessWidget {
  final PaymentConfirmation confirmation;

  const OrderCompleteScreen({super.key, required this.confirmation});

  @override
  Widget build(BuildContext context) {
    Widget row(String label, String value, {bool mono = false}) => Padding(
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
                  style: mono
                      ? AppTextStyles.mono(size: 15, weight: FontWeight.w700, color: AppColors.textPrimary)
                      : const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        );
    final receiptUrl = confirmation.receiptUrl;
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
            '주문이 완료됐어요',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          const Text(
            '상품은 공급업체에서 직접 보내요. 배송이 시작되면 주문 내역에서 볼 수 있어요.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.cardLarge),
              child: Column(
                children: [
                  row('주문 번호', confirmation.orderId, mono: true),
                  row('결제 금액', '${NumberFormat('#,###').format(confirmation.amount)}원', mono: true),
                  row('결제 수단', confirmation.method ?? '확인 중'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (receiptUrl != null) ...[
            OutlinedButton(
              key: const ValueKey('order_receipt'),
              onPressed: () => launchUrl(Uri.parse(receiptUrl), mode: LaunchMode.externalApplication),
              child: const Text('영수증 보기'),
            ),
            const SizedBox(height: 10),
          ],
          FilledButton(
            key: const ValueKey('order_history'),
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const OrderHistoryScreen()),
            ),
            child: const Text('주문 내역 보기'),
          ),
          const SizedBox(height: 4),
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('쇼핑 계속하기')),
        ],
      ),
    );
  }
}
