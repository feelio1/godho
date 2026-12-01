import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ads/global_banner_ad.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../widgets/inline_error_message.dart';
import '../data/shop_functions.dart';
import '../models/shop_order.dart';
import '../payment/payment_messages.dart';
import '../providers/shop_providers.dart';

/// 주문 상태 문구(8차 T-10).
String orderStatusLabel(OrderStatus status) => switch (status) {
      OrderStatus.pendingPayment => '입금 대기',
      OrderStatus.paid => '결제 완료',
      OrderStatus.preparing => '상품 준비 중',
      OrderStatus.shipped => '배송 중',
      OrderStatus.delivered => '배송 완료',
      OrderStatus.cancelRequested => '취소 요청',
      OrderStatus.cancelled => '취소됨',
      OrderStatus.returnRequested => '반품 요청',
      OrderStatus.returned => '반품됨',
      OrderStatus.refunded => '환불됨',
      OrderStatus.expired => '만료됨',
    };

/// 배지 색 — 진행 중은 네이비, 끝난 주문(배송 완료·취소·환불 등)은 회색. 빨강·주황 없음
/// (CLAUDE.md "평가처럼 보이는 색 금지"를 주문 상태에도 그대로).
({Color background, Color foreground}) orderStatusColors(OrderStatus status) => switch (status) {
      OrderStatus.paid ||
      OrderStatus.preparing ||
      OrderStatus.shipped ||
      OrderStatus.cancelRequested ||
      OrderStatus.returnRequested => (background: AppColors.primarySoft, foreground: AppColors.primaryTextTone),
      _ => (background: AppColors.closedBg, foreground: AppColors.closedText),
    };

class OrderStatusBadge extends StatelessWidget {
  final OrderStatus status;
  final double fontSize;

  const OrderStatusBadge({super.key, required this.status, this.fontSize = 11.5});

  @override
  Widget build(BuildContext context) {
    final colors = orderStatusColors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: colors.background, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Text(
        orderStatusLabel(status),
        style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w700, color: colors.foreground),
      ),
    );
  }
}

/// 택배사 배송 조회 페이지(외부 링크) — 모르는 택배사면 null(버튼 없음).
Uri? trackingUri(String? carrier, String? trackingNo) {
  if (carrier == null || trackingNo == null || trackingNo.isEmpty) return null;
  final no = Uri.encodeQueryComponent(trackingNo.replaceAll(RegExp(r'[^0-9A-Za-z]'), ''));
  final c = carrier.replaceAll(' ', '');
  if (c.contains('CJ') || c.contains('대한통운')) return Uri.parse('https://trace.cjlogistics.com/next/tracking.html?wblNo=$no');
  if (c.contains('우체국')) return Uri.parse('https://service.epost.go.kr/trace.RetrieveDomRigiTraceList.comm?sid1=$no');
  if (c.contains('한진')) return Uri.parse('https://www.hanjin.com/kor/CMS/DeliveryMgr/WaybillResult.do?mCode=MN038&wblnum=$no');
  if (c.contains('롯데')) return Uri.parse('https://www.lotteglogis.com/home/reservation/tracking/linkView?InvNo=$no');
  if (c.contains('로젠')) return Uri.parse('https://www.ilogen.com/web/personal/trace/$no');
  return null;
}

/// 주문내역("쇼핑 기초" 지시서 5-5, 8차 T-10) — 결제 전(pendingPayment)·만료(expired)
/// 주문은 목록에서 뺀다.
class OrderHistoryScreen extends ConsumerWidget {
  const OrderHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(myOrdersProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('주문내역')),
      body: ordersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => InlineErrorMessage(
          error: error,
          onRetry: () => ref.invalidate(myOrdersProvider),
        ),
        data: (all) {
          final orders = all.where((o) => o.status.isVisibleInHistory).toList();
          return orders.isEmpty
              ? const Center(child: Text('아직 주문 내역이 없어요', style: TextStyle(color: AppColors.textSecondary)))
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.page,
                    AppSpacing.page,
                    AppSpacing.page,
                    AppSpacing.page + MediaQuery.paddingOf(context).bottom,
                  ),
                  // 맨 끝 한 칸은 인라인 광고(광고 자리 A-1) — 마지막 주문과는
                  // 섹션 간격만큼 띄운다. 상세 화면에는 넣지 않는다.
                  itemCount: orders.length + 1,
                  separatorBuilder: (context, i) =>
                      SizedBox(height: i == orders.length - 1 ? AppSpacing.section : 10),
                  itemBuilder: (context, i) =>
                      i == orders.length ? const GlobalBannerAd(inline: true) : _OrderTile(order: orders[i]),
                );
        },
      ),
    );
  }
}

String _orderTitle(ShopOrder order) {
  if (order.orderName.isNotEmpty) return order.orderName;
  if (order.items.isEmpty) return '상품 정보 없음';
  return '${order.items.first.nameSnapshot}${order.items.length > 1 ? ' 외 ${order.items.length - 1}건' : ''}';
}

class _OrderTile extends StatelessWidget {
  final ShopOrder order;

  const _OrderTile({required this.order});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.card),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: order.id)),
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.card),
        decoration: BoxDecoration(
          color: AppColors.surfaceLight,
          border: Border.all(color: AppColors.borderCard),
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    DateFormat('yyyy.MM.dd').format(order.createdAt),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(_orderTitle(order), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    '${NumberFormat('#,###').format(order.grandTotal)}원',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            OrderStatusBadge(status: order.status),
          ],
        ),
      ),
    );
  }
}

/// 주문 상세 — 상품·결제·배송지·배송 조회, 그리고 상태에 따라
/// [주문 취소](결제 완료, 아직 준비 전) 또는 [취소·반품 문의](상품 준비 시작 이후).
class OrderDetailScreen extends ConsumerWidget {
  final String orderId;

  const OrderDetailScreen({super.key, required this.orderId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orderAsync = ref.watch(orderProvider(orderId));

    return Scaffold(
      appBar: AppBar(title: const Text('주문 상세')),
      body: orderAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => InlineErrorMessage(
          error: error,
          onRetry: () => ref.invalidate(orderProvider(orderId)),
        ),
        data: (order) => order == null ? const Center(child: Text('주문을 찾을 수 없어요')) : _OrderDetailBody(order: order),
      ),
    );
  }
}

/// 주문 상세에서 고를 수 있는 동작(8차 T-6).
enum OrderAction { cancel, inquire, none }

OrderAction orderActionFor(OrderStatus status) => switch (status) {
      OrderStatus.paid => OrderAction.cancel,
      OrderStatus.preparing || OrderStatus.shipped || OrderStatus.delivered => OrderAction.inquire,
      _ => OrderAction.none,
    };

class _OrderDetailBody extends ConsumerStatefulWidget {
  final ShopOrder order;

  const _OrderDetailBody({required this.order});

  @override
  ConsumerState<_OrderDetailBody> createState() => _OrderDetailBodyState();
}

class _OrderDetailBodyState extends ConsumerState<_OrderDetailBody> {
  bool _busy = false;

  ShopOrder get order => widget.order;

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('주문을 취소할까요?'),
        content: const Text('결제한 금액 전부를 취소해요.', style: TextStyle(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('닫기')),
          TextButton(
            key: const ValueKey('order_cancel_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('주문 취소'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      () => ref.read(shopFunctionsProvider).cancelShopOrder(orderId: order.id, reason: '고객 요청'),
      '주문을 취소했어요. 카드사에 따라 환불까지 며칠 걸릴 수 있어요.',
    );
  }

  Future<void> _inquire() async {
    final sellerId = order.items.isNotEmpty ? order.items.first.sellerId : null;
    final send = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.page, 20, AppSpacing.page, 16),
          child: Consumer(
            builder: (context, ref, _) {
              final seller = sellerId == null ? null : ref.watch(sellerProvider(sellerId)).value;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('취소·반품 문의', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  const Text(
                    '상품 준비가 시작돼 바로 취소할 수 없어요. 판매자 고객센터로 문의해 주시면 확인한 뒤 환불해 드려요.',
                    style: TextStyle(fontSize: 14, height: 1.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  if (seller != null) ...[
                    Text('판매자 ${seller.name}', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                    if (seller.csPhone.isNotEmpty)
                      Text('전화 ${seller.csPhone}', style: const TextStyle(fontSize: 14.5)),
                    if (seller.csEmail.isNotEmpty)
                      Text('이메일 ${seller.csEmail}', style: const TextStyle(fontSize: 14.5)),
                    const SizedBox(height: 16),
                  ],
                  FilledButton(
                    key: const ValueKey('order_inquiry_send'),
                    onPressed: () => Navigator.of(sheetContext).pop(true),
                    child: const Text('취소 요청 남기기'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (send != true || !mounted) return;
    await _run(
      () => ref.read(shopFunctionsProvider).requestOrderCancel(orderId: order.id, reason: '고객 문의'),
      '취소 요청을 남겼어요. 판매자가 확인한 뒤 연락드려요.',
    );
  }

  Future<void> _run(Future<void> Function() action, String doneMessage) async {
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ref.invalidate(orderProvider(order.id));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(doneMessage)));
    } on ShopFunctionsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(shopServerMessage(e.reason))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final won = NumberFormat('#,###');
    final payment = order.payment;
    final sellerIds = order.shippingFees.keys.toList();
    final action = orderActionFor(order.status);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.page,
        AppSpacing.page,
        AppSpacing.page + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Align(alignment: Alignment.centerLeft, child: OrderStatusBadge(status: order.status, fontSize: 12)),
        const SizedBox(height: 8),
        Text(
          '주문 번호 ${order.id} · ${DateFormat('yyyy.MM.dd HH:mm').format(order.createdAt)}',
          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.section),
        const Text('상품', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final item in order.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${item.nameSnapshot}${item.optionName != null ? ' · ${item.optionName}' : ''} × ${item.quantity}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                Text('${won.format(item.lineTotal)}원', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        const Divider(height: 24),
        const Text('결제', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        _kv('상품 합계', '${won.format(order.itemsTotal)}원'),
        _kv('배송비', '${won.format(order.shippingTotal)}원'),
        _kv('총 결제금액', '${won.format(order.grandTotal)}원', strong: true),
        if (payment.method != null) _kv('결제 수단', payment.method!),
        if ((payment.canceledAmount ?? 0) > 0) _kv('취소된 금액', '${won.format(payment.canceledAmount)}원'),
        if (payment.receiptUrl != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('order_detail_receipt'),
              onPressed: () => launchUrl(Uri.parse(payment.receiptUrl!), mode: LaunchMode.externalApplication),
              child: const Text('영수증 보기'),
            ),
          ),
        const Divider(height: 24),
        const Text('배송지', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('${order.shippingAddress.name} · ${order.shippingAddress.phone}', style: const TextStyle(fontSize: 13)),
        Text(
          '(${order.shippingAddress.zip}) ${order.shippingAddress.address1} ${order.shippingAddress.address2}'.trim(),
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        const Divider(height: 24),
        const Text('배송 조회', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final sellerId in sellerIds) _ShipmentRow(shipment: order.shipments[sellerId]),
        if (action != OrderAction.none) ...[
          const SizedBox(height: AppSpacing.section),
          if (action == OrderAction.cancel)
            OutlinedButton(
              key: const ValueKey('order_cancel'),
              onPressed: _busy ? null : _cancel,
              child: const Text('주문 취소'),
            )
          else
            OutlinedButton(
              key: const ValueKey('order_inquire'),
              onPressed: _busy ? null : _inquire,
              child: const Text('취소·반품 문의'),
            ),
        ],
      ],
    );
  }

  Widget _kv(String k, String v, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(k, style: TextStyle(fontSize: 13, color: strong ? AppColors.textPrimary : AppColors.textSecondary)),
            const Spacer(),
            Text(
              v,
              style: TextStyle(
                fontSize: strong ? 15 : 13,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                color: strong ? AppColors.primary : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      );
}

class _ShipmentRow extends StatelessWidget {
  final ShipmentInfo? shipment;

  const _ShipmentRow({required this.shipment});

  @override
  Widget build(BuildContext context) {
    final trackingNo = shipment?.trackingNo;
    final uri = trackingUri(shipment?.carrier, trackingNo);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              trackingNo != null ? '${shipment?.carrier ?? ''} $trackingNo'.trim() : '송장 등록 전이에요',
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ),
          if (uri != null)
            TextButton(
              key: const ValueKey('order_tracking'),
              onPressed: () => launchUrl(uri, mode: LaunchMode.externalApplication),
              child: const Text('배송 조회'),
            ),
        ],
      ),
    );
  }
}
