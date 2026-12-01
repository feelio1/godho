import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ads/global_banner_ad.dart';
import '../../shop/data/shop_functions.dart';
import '../../shop/providers/shop_providers.dart' show sellerProvider;
import '../../shop/screens/order_history_screen.dart' show trackingUri;
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/inline_error_message.dart';
import '../diary_book_pdf_service.dart';
import '../order/book_order.dart';
import '../order/book_order_messages.dart';
import '../order/book_order_service.dart';

final _won = NumberFormat('#,###');

/// 책 주문 상태 문구(9차).
String bookOrderStatusLabel(BookOrderStatus s) => switch (s) {
  BookOrderStatus.awaitingFile => '파일 준비 중',
  BookOrderStatus.pendingPayment => '결제 대기',
  BookOrderStatus.paid => '제작 준비 중',
  BookOrderStatus.printing => '제작 중',
  BookOrderStatus.shipped => '배송 중',
  BookOrderStatus.delivered => '배송 완료',
  BookOrderStatus.reprint => '다시 만드는 중',
  BookOrderStatus.cancelled => '취소됨',
  BookOrderStatus.refunded => '환불됨',
  BookOrderStatus.expired => '만료됨',
};

/// 배지 색 — 진행 중 네이비, 끝남 회색(빨강·주황 없음).
({Color background, Color foreground}) bookOrderStatusColors(BookOrderStatus s) => s.isInProgress
    ? (background: AppColors.primarySoft, foreground: AppColors.primaryTextTone)
    : (background: AppColors.closedBg, foreground: AppColors.closedText);

class BookOrderStatusBadge extends StatelessWidget {
  final BookOrderStatus status;

  const BookOrderStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final c = bookOrderStatusColors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: c.background, borderRadius: BorderRadius.circular(AppRadius.pill)),
      child: Text(
        bookOrderStatusLabel(status),
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.foreground),
      ),
    );
  }
}

String _title(BookOrder o) =>
    '${o.binding.name == 'saddle' ? '그림일기 공책' : '그림일기 책'} · ${bindingKindLabel(o.binding)} ${o.pageCount}쪽${o.copies > 1 ? ' × ${o.copies}권' : ''}';

/// 책 주문 내역(내 정보 > 내 그림일기, 쇼핑 주문 내역과 따로) — 파일 준비·결제 대기·만료는 숨긴다.
class BookOrderHistoryScreen extends ConsumerWidget {
  const BookOrderHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myBookOrdersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('책 주문 내역')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => InlineErrorMessage(error: e, onRetry: () => ref.invalidate(myBookOrdersProvider)),
        data: (all) {
          final orders = all.where((o) => o.status.isVisibleInHistory).toList();
          if (orders.isEmpty) {
            return const Center(
              child: Text('아직 책 주문 내역이 없어요', style: TextStyle(color: AppColors.textSecondary)),
            );
          }
          return ListView.separated(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.page,
              AppSpacing.page,
              AppSpacing.page + MediaQuery.paddingOf(context).bottom,
            ),
            // 맨 끝 한 칸은 인라인 광고(광고 자리 A-1) — 마지막 주문과는
            // 섹션 간격만큼 띄운다. 상세 화면에는 넣지 않는다.
            itemCount: orders.length + 1,
            separatorBuilder: (context, i) => SizedBox(height: i == orders.length - 1 ? AppSpacing.section : 10),
            itemBuilder: (context, i) {
              if (i == orders.length) return const GlobalBannerAd(inline: true);
              final o = orders[i];
              return InkWell(
                borderRadius: BorderRadius.circular(AppRadius.card),
                onTap: () =>
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => BookOrderDetailScreen(orderId: o.id))),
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
                              DateFormat('yyyy.MM.dd').format(o.createdAt),
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 4),
                            Text(_title(o), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                              '${_won.format(o.amounts.total)}원',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                      BookOrderStatusBadge(status: o.status),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// 책 주문에서 고를 수 있는 동작 — 제작 준비 중(paid)만 취소, 그 뒤로는 불량·파손 문의.
enum BookOrderAction { cancel, inquire, none }

BookOrderAction bookOrderActionFor(BookOrderStatus s) => switch (s) {
  BookOrderStatus.paid => BookOrderAction.cancel,
  BookOrderStatus.printing ||
  BookOrderStatus.shipped ||
  BookOrderStatus.delivered ||
  BookOrderStatus.reprint => BookOrderAction.inquire,
  _ => BookOrderAction.none,
};

/// 불량·파손 문의 메일(주문 번호 자동 포함).
Uri bookOrderInquiryMail(String email, String orderId) => Uri(
  scheme: 'mailto',
  path: email,
  query:
      'subject=${Uri.encodeComponent('그림일기 책 불량·파손 문의 (주문 $orderId)')}'
      '&body=${Uri.encodeComponent('주문 번호: $orderId\n\n불량·파손 내용과 사진을 함께 보내 주세요.')}',
);

/// 판매자 고객센터 메일을 못 읽으면 개인정보처리방침의 문의 메일.
const String kBookOrderFallbackEmail = 'miyaongshop@gmail.com';

class BookOrderDetailScreen extends ConsumerStatefulWidget {
  final String orderId;

  const BookOrderDetailScreen({super.key, required this.orderId});

  @override
  ConsumerState<BookOrderDetailScreen> createState() => _BookOrderDetailScreenState();
}

class _BookOrderDetailScreenState extends ConsumerState<BookOrderDetailScreen> {
  bool _busy = false;

  Future<void> _cancel(BookOrder o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('주문을 취소할까요?'),
        content: const Text('제작 전이라 전액 취소돼요.', style: TextStyle(height: 1.5)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('닫기')),
          TextButton(
            key: const ValueKey('book_cancel_confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('주문 취소'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(bookOrderFunctionsProvider).cancel(orderId: o.id, reason: '고객 요청');
      if (!mounted) return;
      ref.invalidate(bookOrderProvider(o.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            o.paidBy == 'coupon' ? '주문을 취소했어요. 무료 제작권은 다시 쓸 수 있어요.' : '주문을 취소했어요. 카드사에 따라 환불까지 며칠 걸릴 수 있어요.',
          ),
        ),
      );
    } on ShopFunctionsException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bookServerMessage(e.reason))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(bookOrderProvider(widget.orderId));
    return Scaffold(
      appBar: AppBar(title: const Text('책 주문 상세')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => InlineErrorMessage(error: e, onRetry: () => ref.invalidate(bookOrderProvider(widget.orderId))),
        data: (o) => o == null ? const Center(child: Text('주문을 찾을 수 없어요')) : _body(o),
      ),
    );
  }

  Widget _kv(String k, String v, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Text(k, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        const Spacer(),
        Text(
          v,
          style: AppTextStyles.mono(
            size: strong ? 15 : 13,
            weight: strong ? FontWeight.w800 : FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    ),
  );

  Widget _body(BookOrder o) {
    final a = o.amounts;
    final action = bookOrderActionFor(o.status);
    final track = trackingUri(o.carrier, o.trackingNo);
    final sellerEmail = ref.watch(sellerProvider('aggaeng')).value?.csEmail;
    final email = sellerEmail == null || sellerEmail.isEmpty ? kBookOrderFallbackEmail : sellerEmail;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.page,
        AppSpacing.page,
        AppSpacing.page + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCoverThumbnail(contentHash: o.contentHash),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookOrderStatusBadge(status: o.status),
                  const SizedBox(height: 8),
                  Text(_title(o), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    '${o.diaryFrom} ~ ${o.diaryTo}',
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  Text('주문 번호 ${o.id}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 28),
        const Text('금액', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        _kv('책 값', '${_won.format(a.book)}원'),
        if (a.extraCopies > 0) _kv('한 권 더', '${_won.format(a.extraCopies)}원'),
        _kv('배송비', '${_won.format(a.shipping)}원'),
        if (a.remote > 0) _kv('제주·도서 추가', '${_won.format(a.remote)}원'),
        if (a.coupon != 0) _kv('쿠폰', '−${_won.format(-a.coupon)}원'),
        _kv('합계', '${_won.format(a.total)}원', strong: true),
        if (o.paidBy == 'coupon')
          _kv('결제 수단', '무료 제작권')
        else if (o.paymentMethod != null)
          _kv('결제 수단', o.paymentMethod!),
        if (o.receiptUrl != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => launchUrl(Uri.parse(o.receiptUrl!), mode: LaunchMode.externalApplication),
              child: const Text('영수증 보기'),
            ),
          ),
        const Divider(height: 28),
        const Text('배송지', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Text('${o.shipping.name} · ${o.shipping.phone}', style: const TextStyle(fontSize: 13)),
        Text(
          '(${o.shipping.zip}) ${o.shipping.address1} ${o.shipping.address2}'.trim(),
          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        if (o.trackingNo != null) ...[
          const Divider(height: 28),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${o.carrier ?? ''} ${o.trackingNo}'.trim(),
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ),
              if (track != null)
                TextButton(
                  key: const ValueKey('book_tracking'),
                  onPressed: () => launchUrl(track, mode: LaunchMode.externalApplication),
                  child: const Text('배송 조회'),
                ),
            ],
          ),
        ],
        if (action != BookOrderAction.none) ...[
          const SizedBox(height: AppSpacing.section),
          if (action == BookOrderAction.cancel)
            OutlinedButton(
              key: const ValueKey('book_cancel'),
              onPressed: _busy ? null : () => _cancel(o),
              child: const Text('주문 취소'),
            )
          else
            OutlinedButton(
              key: const ValueKey('book_inquire'),
              onPressed: () => launchUrl(bookOrderInquiryMail(email, o.id)),
              child: const Text('불량·파손 문의'),
            ),
        ],
      ],
    );
  }
}

/// 표지 썸네일 — 미리보기 캐시(같은 내용의 미리보기 PDF)가 있으면 첫 쪽을 작게, 없으면 책 그림.
class BookCoverThumbnail extends ConsumerWidget {
  final String contentHash;

  const BookCoverThumbnail({super.key, required this.contentHash});

  static const width = 72.0;

  Future<Uint8List?> _load(WidgetRef ref) async {
    try {
      final dir = await diaryBookCacheDirectory();
      final file = File('${dir.path}/$contentHash.pdf');
      if (!await file.exists()) return null;
      return await ref.read(diaryBookRasterizerProvider)(await file.readAsBytes(), 0, 24);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final placeholder = Container(
      width: width,
      height: width * 210 / 148,
      decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(8)),
      child: const Icon(Icons.menu_book_outlined, color: AppColors.primary),
    );
    return FutureBuilder<Uint8List?>(
      future: _load(ref),
      builder: (context, snap) => snap.data == null
          ? placeholder
          : ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(snap.data!, width: width, fit: BoxFit.cover),
            ),
    );
  }
}
