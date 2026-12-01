import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:tosspayments_widget_sdk_flutter/model/payment_info.dart' as toss;
import 'package:tosspayments_widget_sdk_flutter/model/payment_widget_options.dart' as toss;
import 'package:tosspayments_widget_sdk_flutter/payment_widget.dart' as toss;
import 'package:tosspayments_widget_sdk_flutter/widgets/agreement.dart' as toss;
import 'package:tosspayments_widget_sdk_flutter/widgets/payment_method.dart' as toss;

import '../../ads/app_open_ad_suppression.dart';
import '../../config/toss_config.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import 'payment_gateway.dart';
import 'payment_messages.dart';

/// 토스페이먼츠 결제위젯 게이트웨이(8차 T-3) — [TossPaymentScreen]을 띄워 결제창 결과만
/// 돌려준다. 승인은 서버(confirmShopPayment)가 한다.
class TossPaymentGateway implements PaymentGateway {
  final String clientKey;
  final String customerKey;

  const TossPaymentGateway({required this.clientKey, required this.customerKey});

  @override
  bool get isTestMode => isTossTestKey(clientKey);

  @override
  Future<PaymentOutcome> pay(BuildContext context, ServerOrder order) async {
    final outcome = await Navigator.of(context).push<PaymentOutcome>(
      MaterialPageRoute(
        builder: (_) => TossPaymentScreen(clientKey: clientKey, customerKey: customerKey, order: order),
      ),
    );
    return outcome ?? const PaymentCancelledByUser();
  }
}

/// 테스트 키일 때 결제 화면 위 회색 칩.
class TestPaymentChip extends StatelessWidget {
  const TestPaymentChip({super.key});

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('test_payment_chip'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: AppColors.closedBg, borderRadius: BorderRadius.circular(AppRadius.pill)),
        child: const Text(
          '테스트 결제 · 실제로 청구되지 않아요',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.closedText),
        ),
      );
}

/// 결제위젯 화면 — 결제수단 영역 + 약관 영역 + 하단 고정 "{금액}원 결제하기". 이름·이메일
/// 등 개인정보는 결제 요청에 넣지 않는다. 카드사 앱 이동처럼 밖으로 나갔다 오는 구간은
/// 화면 전체를 감싼 [AppOpenAdSuppressor] + 요청 중 [AppOpenAdSuppression.during]으로
/// 앱 오프닝 광고를 막는다.
class TossPaymentScreen extends ConsumerStatefulWidget {
  final String clientKey;
  final String customerKey;
  final ServerOrder order;

  const TossPaymentScreen({super.key, required this.clientKey, required this.customerKey, required this.order});

  @override
  ConsumerState<TossPaymentScreen> createState() => _TossPaymentScreenState();
}

class _TossPaymentScreenState extends ConsumerState<TossPaymentScreen> {
  late final toss.PaymentWidget _widget;
  bool _methodsReady = false;
  bool _requesting = false;

  static const _methodsSelector = 'methods';
  static const _agreementSelector = 'agreement';

  @override
  void initState() {
    super.initState();
    _widget = toss.PaymentWidget(clientKey: widget.clientKey, customerKey: widget.customerKey);
    _widget
        .renderPaymentMethods(
          selector: _methodsSelector,
          amount: toss.Amount(value: widget.order.amount, currency: toss.Currency.KRW, country: 'KR'),
        )
        .then((_) {
      if (mounted) setState(() => _methodsReady = true);
    });
    _widget.renderAgreement(selector: _agreementSelector);
  }

  Future<void> _requestPayment() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      final result = await ref.read(adSuppressionProvider).during(
            () => _widget.requestPayment(
              paymentInfo: toss.PaymentInfo(orderId: widget.order.orderId, orderName: widget.order.orderName),
            ),
          );
      if (!mounted) return;
      final success = result.success;
      final fail = result.fail;
      final PaymentOutcome outcome;
      if (success != null) {
        outcome = PaymentSucceeded(
          paymentKey: success.paymentKey,
          orderId: success.orderId,
          amount: success.amount.toInt(),
        );
      } else if (fail != null) {
        outcome = fail.errorCode == kTossUserCancelCode ? const PaymentCancelledByUser() : PaymentFailed(fail.errorCode);
      } else {
        // pending(해외 간편결제 승인 대기)은 쓰지 않는다 — 실패로 다룬다(서버는 승인하지 않음).
        outcome = const PaymentFailed('PENDING');
      }
      Navigator.of(context).pop(outcome);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = NumberFormat('#,###').format(widget.order.amount);
    return AppOpenAdSuppressor(
      child: Scaffold(
        appBar: AppBar(title: const Text('결제')),
        body: Column(
          children: [
            if (isTossTestKey(widget.clientKey))
              const Padding(padding: EdgeInsets.only(top: 8), child: Center(child: TestPaymentChip())),
            Expanded(
              child: ListView(
                children: [
                  toss.PaymentMethodWidget(paymentWidget: _widget, selector: _methodsSelector),
                  toss.AgreementWidget(paymentWidget: _widget, selector: _agreementSelector),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(AppSpacing.page, 10, AppSpacing.page, 14),
                decoration: const BoxDecoration(
                  color: AppColors.surfaceLight,
                  border: Border(top: BorderSide(color: AppColors.borderCard)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('toss_pay'),
                    onPressed: _methodsReady && !_requesting ? _requestPayment : null,
                    child: Text('$amount원 결제하기'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
