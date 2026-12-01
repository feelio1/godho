import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../ads/app_open_ad_suppression.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/unsaved_changes_guard.dart';
import '../data/shop_functions.dart';
import '../models/seller.dart';
import '../models/shop_order.dart';
import '../payment/payment_gateway.dart';
import '../payment/payment_messages.dart';
import '../pricing.dart';
import '../providers/shop_providers.dart';
import 'order_complete_screen.dart';
import '../widgets/shipping_address_form.dart';

/// 주문서(체크아웃, "쇼핑 기초" 지시서 5-4, 8차 T-3) — 배송지 입력 + 주문 요약 +
/// 필수 동의 → [결제하기]:
/// 1. 서버 `createShopOrder`가 가격을 다시 계산해 주문을 만든다(앱은 orders에 쓰지 않는다).
/// 2. 서버 금액이 화면 합계와 다르면 담담한 확인 대화상자.
/// 3. 결제위젯 화면([PaymentGateway.pay]) → 4. 성공이면 서버 `confirmShopPayment` 승인 →
///    장바구니에서 산 줄 빼기 → 주문 완료 화면. 취소·실패면 "청구된 금액은 없어요"로
///    알리고 주문서에 남아 다시 시도할 수 있다.
/// [PaymentGateway]가 없으면(결제 스위치 닫힘 등) 결제 버튼은 "결제 준비 중이에요"로 막힌다.
class CheckoutScreen extends ConsumerStatefulWidget {
  final List<CartLine> lines;

  /// 장바구니에서 왔으면 그 줄들의 id — 결제가 끝나면 장바구니에서 뺀다("바로 구매"는 비어 있음).
  final List<String> cartItemIds;

  const CheckoutScreen({super.key, required this.lines, this.cartItemIds = const []});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _address = ShippingAddressFormController();

  bool _agreeOrder = false;

  /// 결제가 끝나 주문 완료 화면으로 넘어가는 중 — 작성 중 확인을 띄우지 않는다.
  bool _completed = false;
  bool _agreeDataShare = false;
  bool _submitting = false;

  /// 뒤로가기 확인용 — 배송지·요청사항을 하나라도 적었거나 동의를
  /// 체크했으면 "작성 중"으로 본다(2차 업데이트 H). 결제 성공 후 닫기는
  /// 막지 않는다.
  bool get _isDirty => !_completed && (_address.hasAnyText || _agreeOrder || _agreeDataShare);

  @override
  void initState() {
    super.initState();
    _address.addListener(_onAddressChanged);
  }

  void _onAddressChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _address.removeListener(_onAddressChanged);
    _address.dispose();
    super.dispose();
  }

  bool get _addressFilled => _address.isFilled;

  ShippingAddress get _shippingAddress => _address.address;

  Future<void> _submit(CartSummary summary) async {
    final gateway = ref.read(paymentGatewayProvider);
    if (gateway == null) return;
    final functions = ref.read(shopFunctionsProvider);

    setState(() => _submitting = true);
    try {
      final items = [
        for (final group in summary.sellerGroups)
          for (final line in group.lines)
            OrderLineRequest(productId: line.product.id, optionId: line.option?.id, quantity: line.quantity),
      ];
      final ServerOrder order;
      try {
        order = await functions.createShopOrder(items: items, address: _shippingAddress);
      } on ShopFunctionsException catch (e) {
        if (mounted) await _showProblem(shopServerMessage(e.reason), e.reason);
        return;
      }
      if (!mounted) return;
      if (order.amount != summary.grandTotal) {
        final proceed = await _confirmChangedPrice(order.amount);
        if (proceed != true || !mounted) return;
      }

      final outcome = await gateway.pay(context, order);
      if (!mounted) return;
      switch (outcome) {
        case PaymentCancelledByUser():
          await _showProblem(kPaymentCancelledMessage, null);
        case PaymentFailed(:final code):
          await _showProblem(paymentFailMessage(code), code);
        case PaymentSucceeded():
          await _confirmPayment(outcome);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 서버 승인 → 성공이면 장바구니에서 산 줄을 빼고 주문 완료 화면으로.
  Future<void> _confirmPayment(PaymentSucceeded outcome) async {
    final PaymentConfirmation confirmation;
    try {
      confirmation = await ref
          .read(shopFunctionsProvider)
          .confirmShopPayment(paymentKey: outcome.paymentKey, orderId: outcome.orderId, amount: outcome.amount);
    } on ShopFunctionsException catch (e) {
      if (mounted) await _showProblem(shopServerMessage(e.reason), e.reason);
      return;
    }
    if (!mounted) return;
    if (!confirmation.isPaid) {
      // 가상계좌(입금 대기)는 쓰지 않는다 — 혹시 와도 승인 처리하지 않고 알리기만.
      await _showProblem('입금 대기 중인 주문이에요. 입금이 확인되면 주문 내역에 보여요.', null);
      return;
    }
    await _removePurchasedFromCart();
    if (!mounted) return;
    _completed = true;
    await Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => OrderCompleteScreen(confirmation: confirmation)));
  }

  Future<void> _removePurchasedFromCart() async {
    if (widget.cartItemIds.isEmpty) return;
    final uid = ref.read(authStateProvider).value?.uid;
    if (uid == null) return;
    final repo = ref.read(shopRepositoryProvider);
    for (final id in widget.cartItemIds) {
      try {
        await repo.removeFromCart(uid, id);
      } catch (_) {
        // 장바구니 정리 실패는 결제 완료를 막지 않는다(다음에 사용자가 지울 수 있다).
      }
    }
  }

  Future<bool?> _confirmChangedPrice(int amount) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(
        '가격이 바뀌어 ${NumberFormat('#,###').format(amount)}원이에요. 이 금액으로 결제할까요?',
        style: const TextStyle(fontSize: 15.5, height: 1.5),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('취소')),
        TextButton(
          key: const ValueKey('price_changed_pay'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('결제하기'),
        ),
      ],
    ),
  );

  /// 결제·주문 문제 안내 — 담담한 문구 + (있으면) 회색 작은 글씨 코드.
  Future<void> _showProblem(String message, String? code) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: const TextStyle(fontSize: 15.5, height: 1.5)),
          if (code != null) ...[
            const SizedBox(height: 8),
            Text(code, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('확인'))],
    ),
  );

  // 주문서 작성·결제 중에는 앱 오프닝 광고를 띄우지 않는다 — 화면이 사라지면
  // (어떤 경로든) 억제도 같이 풀린다.
  @override
  Widget build(BuildContext context) => AppOpenAdSuppressor(
    child: UnsavedChangesGuard(isDirty: () => _isDirty, child: _buildScreen(context)),
  );

  Future<void> _showAgreement(String title, String body) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(body, style: const TextStyle(height: 1.5)),
      actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('확인'))],
    ),
  );

  Widget _buildScreen(BuildContext context) {
    // 결제 뒤 장바구니 정리에 쓰는 로그인 상태를 계속 구독해 둔다(Riverpod 3는 아무도 듣지
    // 않는 provider를 멈춰 두므로, 읽기만 하면 아직 값이 없을 수 있다).
    ref.watch(authStateProvider);
    final sellerIds = widget.lines.map((l) => l.product.sellerId).toSet().toList();
    final sellerAsyncs = [for (final id in sellerIds) ref.watch(sellerProvider(id))];
    final loading = sellerAsyncs.any((a) => a.isLoading);
    final hasError = sellerAsyncs.any((a) => a.hasError);

    return Scaffold(
      appBar: AppBar(title: const Text('주문서')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : hasError
          ? const Center(
              child: Text('판매자 정보를 불러오지 못했어요', style: TextStyle(color: AppColors.textSecondary)),
            )
          : _buildBody(context, sellerIds, sellerAsyncs),
    );
  }

  Widget _buildBody(BuildContext context, List<String> sellerIds, List<AsyncValue<Seller?>> sellerAsyncs) {
    final sellersById = <String, Seller>{};
    for (var i = 0; i < sellerIds.length; i++) {
      final seller = sellerAsyncs[i].value;
      if (seller != null) sellersById[sellerIds[i]] = seller;
    }
    // 제주 추가 배송비도 서버(createShopOrder)와 같은 규칙으로 — 그래야 화면 합계가 서버 금액과 같다.
    final summary = summarizeCart(widget.lines, sellersById: sellersById, isJeju: _shippingAddress.isJeju);
    final gateway = ref.watch(paymentGatewayProvider);
    final canSubmit =
        !_submitting && gateway != null && _addressFilled && _agreeOrder && _agreeDataShare && summary.grandTotal > 0;

    final itemCount = summary.sellerGroups.fold<int>(0, (sum, g) => sum + g.lines.length);

    // "장구름의 수첩"(3차 업데이트 J-6): 받는 곳 카드(라벨 있는 입력칸) → 주문 상품
    // 카드 → 동의 카드 → 결제대행 안내 → 하단 고정 "{금액}원 결제하기".
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.page),
            children: [
              _CheckoutCard(
                title: '받는 곳',
                children: [ShippingAddressForm(controller: _address)],
              ),
              const SizedBox(height: 14),
              _CheckoutCard(
                title: '주문 상품 $itemCount개',
                children: [
                  for (final group in summary.sellerGroups) _OrderSummaryGroup(group: group),
                  const Divider(height: 24, color: AppColors.borderMuted),
                  _TotalsRow(label: '상품 합계', value: summary.itemsTotal),
                  _TotalsRow(label: '배송비 합계', value: summary.shippingTotal),
                  ..._bulkyFeeNote(summary),
                  const SizedBox(height: 6),
                  _TotalsRow(label: '총 결제금액', value: summary.grandTotal, emphasize: true),
                ],
              ),
              const SizedBox(height: 14),
              _CheckoutCard(
                children: [
                  CheckboxListTile(
                    value: _agreeOrder,
                    onChanged: (v) => setState(() => _agreeOrder = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('주문 내용 확인 및 결제 진행 동의', style: TextStyle(fontSize: 14.5)),
                    subtitle: const Text('필수', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    secondary: TextButton(
                      onPressed: () => _showAgreement(
                        '주문 내용 확인 및 결제 진행 동의',
                        '주문할 상품·옵션·수량·결제금액(배송비 포함)을 확인했고, 이 내용으로 결제를 진행하는 데 동의합니다.',
                      ),
                      child: const Text('보기'),
                    ),
                  ),
                  CheckboxListTile(
                    value: _agreeDataShare,
                    onChanged: (v) => setState(() => _agreeDataShare = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    // 개인정보처리방침 5항(처리 위탁)의 공급업체·택배사 줄과 같은 내용(8차 T-12).
                    title: const Text(kShippingConsentTitle, style: TextStyle(fontSize: 14.5)),
                    subtitle: const Text('필수', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    secondary: TextButton(
                      onPressed: () => _showAgreement(kShippingConsentTitle, kShippingConsentBody),
                      child: const Text('보기'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                '판매자 아깽이상점 · 상품은 공급업체에서 직접 발송해요. 카드 정보는 결제대행사가 처리하고 펫클에는 저장되지 않아요.',
                style: TextStyle(fontSize: 13, height: 1.5, color: AppColors.textSecondary),
              ),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (gateway == null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('결제 준비 중이에요', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const ValueKey('checkout_pay'),
                    onPressed: canSubmit ? () => _submit(summary) : null,
                    child: _submitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : Text('${NumberFormat('#,###').format(summary.grandTotal)}원 결제하기'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 주문서 두 번째 필수 체크(8차 T-12) — 개인정보처리방침 5항과 같은 내용.
const String kShippingConsentTitle = '배송을 위한 개인정보 처리 위탁 안내 (상품 공급업체·택배사)';
const String kShippingConsentBody =
    '받는 곳: 상품 공급업체, 공급업체가 지정한 택배사\n'
    '전달 항목: 받는 분 이름·연락처·주소·배송 메모·주문 상품 정보\n'
    '목적: 주문 상품의 포장·발송(위탁배송), 교환·반품 처리, 상품 배송';

class _CheckoutCard extends StatelessWidget {
  final String? title;
  final List<Widget> children;

  const _CheckoutCard({this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.cardLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[
              Text(title!, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

class _OrderSummaryGroup extends StatelessWidget {
  final SellerCartGroup group;

  const _OrderSummaryGroup({required this.group});

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => Container(
      color: AppColors.surfaceMutedLight,
      alignment: Alignment.center,
      child: const Icon(Icons.pets, size: 20, color: AppColors.textPlaceholder),
    );
    return Column(
      children: [
        for (final line in group.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: line.product.images.isEmpty
                        ? placeholder()
                        : Image.network(
                            line.product.images.first,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) => placeholder(),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.product.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        [
                          if (line.option != null) line.option!.name.replaceAll(' / ', ' · '),
                          '${line.quantity}개',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${NumberFormat('#,###').format(line.lineTotal)}원',
                  style: AppTextStyles.mono(size: 15, weight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TotalsRow extends StatelessWidget {
  final String label;
  final int value;
  final bool emphasize;

  const _TotalsRow({required this.label, required this.value, this.emphasize = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: emphasize ? 16 : 14.5,
              fontWeight: emphasize ? FontWeight.w700 : FontWeight.w400,
              color: emphasize ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          Text(
            '${NumberFormat('#,###').format(value)}원',
            style: AppTextStyles.mono(
              size: emphasize ? 22 : 14.5,
              weight: emphasize ? FontWeight.w700 : FontWeight.w400,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// 배송비 합계 아래 회색 작은 글씨 — 따로 배송(bulky) 상품 몫을 보여줘 합계가
/// 어떻게 나왔는지 알 수 있게 한다. 없으면 아무것도 그리지 않는다.
List<Widget> _bulkyFeeNote(CartSummary summary) {
  final kinds = summary.sellerGroups.fold<int>(0, (sum, g) => sum + g.bulkyKinds);
  final fee = summary.sellerGroups.fold<int>(0, (sum, g) => sum + g.bulkyFee);
  if (kinds == 0) return const [];
  return [
    Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 3),
      child: Text(
        '· 따로 배송 상품 $kinds종 ${NumberFormat('#,###').format(fee)}원',
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    ),
  ];
}
