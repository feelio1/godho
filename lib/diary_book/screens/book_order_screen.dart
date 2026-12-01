import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../ads/app_open_ad_suppression.dart';
import '../../shop/data/shop_functions.dart';
import '../../shop/payment/payment_gateway.dart';
import '../../shop/payment/payment_messages.dart';
import '../../shop/widgets/shipping_address_form.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import '../../widgets/unsaved_changes_guard.dart';
import '../book_input.dart';
import '../book_layout.dart';
import '../book_layout_engine.dart';
import '../book_spec.dart';
import '../diary_book_pdf_service.dart';
import '../diary_book_print_service.dart';
import '../diary_book_source.dart' show diaryBookCacheKey;
import '../order/book_order_messages.dart';
import '../order/book_order_service.dart';
import '../order/book_pricing.dart';
import '../order/book_print_maker.dart';
import '../render/book_pdf_renderer.dart' show kBookRendererVersion;
import 'book_order_complete_screen.dart';

final _won = NumberFormat('#,###');

/// 그림일기 책 주문서(9차) — 제본 고르기 → 수량 → 배송지 → 쿠폰 → 금액 → 동의 2개 → 결제.
/// 금액은 서버(quoteBookOrder·createBookOrder)가 정하고, 앱은 그 결과만 보여 준다. 결제는 8차 토스
/// 결제위젯을 그대로 쓰고(0원 쿠폰 주문은 결제를 부르지 않는다), 앱은 book_orders에 직접 쓰지 않는다.
/// 화면 전체를 [AppOpenAdSuppressor]로 감싼다. 압박·홍보 문구 없음.
class BookOrderScreen extends ConsumerStatefulWidget {
  final BookInput input;
  final String petId;
  final BookSpec baseSpec;

  const BookOrderScreen({super.key, required this.input, required this.petId, this.baseSpec = BookSpec.a5});

  @override
  ConsumerState<BookOrderScreen> createState() => _BookOrderScreenState();
}

class _BookOrderScreenState extends ConsumerState<BookOrderScreen> {
  late final Map<BookBinding, BookLayoutResult> _layouts = {
    for (final b in BookBinding.values) b: layoutBook(widget.input, spec: widget.baseSpec.withBinding(b)),
  };
  final _cardQuotes = <BookBinding, BookQuote>{};
  final _cardQuoteErrors = <BookBinding>{};
  final _address = ShippingAddressFormController();
  final _couponController = TextEditingController();

  BookBinding? _selected;
  int _copies = 1;
  String? _appliedCoupon;
  String? _couponMessage;
  bool _couponOk = false;
  BookQuote? _quote;
  bool _quoting = false;
  Timer? _requote;
  String _lastZipKey = '';
  bool _agreeCustom = false;
  bool _agreePrint = false;

  /// 진행 중 단계 문구(주문 만들기·인쇄용 파일·올리기·결제) — null이면 진행 중 아님.
  String? _stage;
  CreatedBookOrder? _created;
  BookPrintFiles? _files;
  bool _uploadFailed = false;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _address.addListener(_onAddressChanged);
    // 가격표(config/book_pricing)를 처음 받으면 그때 제본을 고르고 서버 금액을 받는다.
    ref.listenManual<AsyncValue<BookPricing?>>(bookPricingProvider, (previous, next) {
      if (_pricingReady || next.value == null) return;
      _pricingReady = true;
      setState(() => _selected = _firstAvailable());
      _loadCardQuotes();
      _scheduleQuote(immediate: true);
    }, fireImmediately: true);
  }

  bool _pricingReady = false;

  @override
  void dispose() {
    _requote?.cancel();
    _address.removeListener(_onAddressChanged);
    _address.dispose();
    _couponController.dispose();
    super.dispose();
  }

  BookPricing? get _pricing => ref.read(bookPricingProvider).value;

  int? _pages(BookBinding b) => switch (_layouts[b]) {
    BookLayoutOk(:final layout) => layout.pageCount,
    _ => null,
  };

  bool _tooMany(BookBinding b) => _layouts[b] is BookLayoutTooManyPages;

  /// 이 제본을 지금 고를 수 있는지(문제 없으면 null, 있으면 회색 이유).
  String? _unavailableReason(BookBinding b) {
    if (_tooMany(b)) return bindingTooManyPagesText(b);
    final pages = _pages(b);
    final pricing = _pricing;
    if (pages == null || pricing == null) return '만들 수 없어요';
    if (pricing.bindings[b]!.priceFor(pages) == null) return '이 쪽수는 주문할 수 없어요';
    if (_cardQuoteErrors.contains(b)) return '가격을 불러오지 못했어요';
    return null;
  }

  List<BookBinding> get _visibleBindings {
    final pricing = _pricing;
    return [
      for (final b in BookBinding.values)
        if (pricing != null && pricing.bindings[b]!.enabled) b,
    ];
  }

  BookBinding? _firstAvailable() {
    for (final b in _visibleBindings) {
      if (_unavailableReason(b) == null) return b;
    }
    return null;
  }

  bool get _extraCopyAvailable => _selected != null && _pricing?.bindings[_selected!]!.extraCopyPrice != null;

  Future<void> _loadCardQuotes() async {
    final functions = ref.read(bookOrderFunctionsProvider);
    for (final b in _visibleBindings) {
      final pages = _pages(b);
      if (pages == null || _tooMany(b)) continue;
      try {
        final q = await functions.quote(binding: b, pageCount: pages);
        if (mounted) setState(() => _cardQuotes[b] = q);
      } catch (e) {
        if (mounted) setState(() => _cardQuoteErrors.add(b));
      }
    }
  }

  void _onAddressChanged() {
    final key = '${_address.zip.text.trim()}|${_address.address1.text.trim()}';
    if (key != _lastZipKey) {
      _lastZipKey = key;
      _scheduleQuote();
    }
    if (mounted) setState(() {});
  }

  void _scheduleQuote({bool immediate = false}) {
    _requote?.cancel();
    _requote = Timer(immediate ? Duration.zero : const Duration(milliseconds: 400), _refreshQuote);
  }

  /// 고른 제본·권수·주소·쿠폰으로 서버 금액을 다시 받는다.
  Future<void> _refreshQuote({bool showCouponResult = false}) async {
    final b = _selected;
    final pages = b == null ? null : _pages(b);
    if (b == null || pages == null) {
      setState(() => _quote = null);
      return;
    }
    setState(() => _quoting = true);
    try {
      final q = await ref
          .read(bookOrderFunctionsProvider)
          .quote(
            binding: b,
            pageCount: pages,
            copies: _copies,
            zip: _address.zip.text.trim().isEmpty ? null : _address.zip.text.trim(),
            address1: _address.address1.text.trim().isEmpty ? null : _address.address1.text.trim(),
            couponCode: _appliedCoupon,
          );
      if (!mounted) return;
      setState(() {
        _quote = q;
        if (_appliedCoupon != null) {
          _couponOk = q.couponApplied;
          _couponMessage = q.couponApplied && q.coupon != null
              ? couponAppliedText(q.coupon!)
              : '쓸 수 없는 쿠폰이에요 (${couponReasonText(q.couponReason ?? '')})';
          if (!q.couponApplied) _appliedCoupon = null;
        }
      });
      // 쿠폰을 못 쓰면 쿠폰 없이 금액을 다시 받는다.
      if (_appliedCoupon == null && q.amounts.coupon != 0) _scheduleQuote(immediate: true);
    } on ShopFunctionsException catch (e) {
      if (mounted) {
        setState(() {
          _quote = null;
          if (_appliedCoupon != null && e.reason.startsWith('coupon-')) {
            _couponOk = false;
            _couponMessage = '쓸 수 없는 쿠폰이에요 (${couponReasonText(e.reason)})';
            _appliedCoupon = null;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _quoting = false);
    }
  }

  void _applyCoupon() {
    final code = _couponController.text.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (code.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _appliedCoupon = code;
      _couponMessage = null;
    });
    _scheduleQuote(immediate: true);
  }

  void _select(BookBinding b) {
    if (_unavailableReason(b) != null || _stage != null) return;
    setState(() {
      _selected = b;
      if (_pricing?.bindings[b]!.extraCopyPrice == null) _copies = 1;
    });
    _scheduleQuote(immediate: true);
  }

  bool get _isDirty => !_completed && (_address.hasAnyText || _agreeCustom || _agreePrint);

  bool _canSubmit(PaymentGateway? gateway) {
    final q = _quote;
    if (_stage != null || _quoting || q == null || _selected == null) return false;
    if (!_address.isFilled || !_agreeCustom || !_agreePrint) return false;
    if (q.amounts.total > 0 && gateway == null) return false;
    return true;
  }

  Future<void> _showAgreement(String title, String body) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(body, style: const TextStyle(height: 1.5)),
      actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('확인'))],
    ),
  );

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

  Future<bool?> _confirmChangedPrice(int amount) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(
        '가격이 바뀌어 ${_won.format(amount)}원이에요. 이 금액으로 주문할까요?',
        style: const TextStyle(fontSize: 15.5, height: 1.5),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('취소')),
        TextButton(
          key: const ValueKey('book_price_changed_ok'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('주문하기'),
        ),
      ],
    ),
  );

  /// [결제하기] — 주문 만들기 → 인쇄용 파일 → 올리기 → 업로드 확인 → (0원이면 끝, 아니면) 결제 → 승인.
  Future<void> _submit() async {
    final binding = _selected!;
    final pages = _pages(binding)!;
    final quoteTotal = _quote!.amounts.total;
    final functions = ref.read(bookOrderFunctionsProvider);
    setState(() => _stage = '주문을 만드는 중');
    try {
      final CreatedBookOrder created;
      try {
        created = await functions.create(
          petId: widget.petId,
          petName: widget.input.petName,
          binding: binding,
          pageCount: pages,
          copies: _copies,
          shipping: _address.address,
          couponCode: _appliedCoupon,
          from: widget.input.periodStart,
          to: widget.input.periodEnd,
          contentHash: diaryBookCacheKey(widget.input, widget.baseSpec.withBinding(binding)),
          rendererVersion: kBookRendererVersion,
        );
      } on ShopFunctionsException catch (e) {
        if (mounted) await _showProblem(bookServerMessage(e.reason), e.reason);
        return;
      }
      if (!mounted) return;
      if (created.total != quoteTotal) {
        setState(() => _stage = null);
        final ok = await _confirmChangedPrice(created.total);
        if (ok != true || !mounted) return;
      }
      _created = created;
      _files = null;
      await _makeUploadAndPay();
    } finally {
      if (mounted) setState(() => _stage = null);
    }
  }

  /// 인쇄용 파일 → 올리기 → 확인 → 결제. 올리기에 실패하면 "다시 시도"로 여기부터 다시.
  Future<void> _makeUploadAndPay() async {
    final created = _created!;
    final binding = _selected!;
    final spec = widget.baseSpec.withBinding(binding);
    final layout = (_layouts[binding] as BookLayoutOk).layout;
    final maker = ref.read(bookPrintFileMakerProvider);
    setState(() {
      _uploadFailed = false;
      _stage = '인쇄용 파일 만드는 중';
    });
    try {
      _files ??= await maker.make(
        layout,
        spec: spec,
        settings: _pricing!.print,
        orderId: created.orderId,
        onProgress: (p) {
          if (mounted && p.phase == DiaryBookPhase.printPages) setState(() => _stage = p.message);
        },
      );
      final uploader = ref.read(bookPrintUploaderProvider);
      if (!mounted) return;
      setState(() => _stage = '인쇄용 파일 올리는 중');
      await uploader.upload(
        '${created.uploadPath}interior.pdf',
        _files!.interior,
        onProgress: (f) {
          if (mounted) setState(() => _stage = '인쇄용 파일 올리는 중 (${(f * 100).round()}%)');
        },
      );
      if (_files!.cover != null) await uploader.upload('${created.uploadPath}cover.pdf', _files!.cover!);
    } catch (e) {
      debugPrint('[BookOrder] 인쇄용 파일 준비·업로드 실패: $e');
      if (mounted) setState(() => _uploadFailed = true);
      return;
    }
    if (!mounted) return;
    setState(() => _stage = '인쇄용 파일 확인 중');
    final BookUploadResult uploaded;
    try {
      uploaded = await ref.read(bookOrderFunctionsProvider).markUploaded(created.orderId);
    } on ShopFunctionsException catch (e) {
      if (mounted) {
        setState(() => _uploadFailed = true);
        await _showProblem(bookServerMessage(e.reason), e.reason);
      }
      return;
    }
    await maker.clear(created.orderId);
    if (!mounted) return;
    if (uploaded.isPaid) {
      _finish(orderId: created.orderId, amount: 0, method: null, receiptUrl: null, byCoupon: true);
      return;
    }
    setState(() => _stage = '결제 화면 여는 중');
    final gateway = ref.read(paymentGatewayProvider);
    if (gateway == null) {
      await _showProblem('결제 준비 중이에요. 잠시 뒤 다시 시도해 주세요.', null);
      return;
    }
    final outcome = await gateway.pay(
      context,
      ServerOrder(orderId: created.orderId, amount: uploaded.amount, orderName: created.orderName),
    );
    if (!mounted) return;
    switch (outcome) {
      case PaymentCancelledByUser():
        await _showProblem(kPaymentCancelledMessage, null);
      case PaymentFailed(:final code):
        await _showProblem(paymentFailMessage(code), code);
      case PaymentSucceeded():
        setState(() => _stage = '결제 확인 중');
        try {
          final c = await ref
              .read(bookOrderFunctionsProvider)
              .confirmPayment(paymentKey: outcome.paymentKey, orderId: outcome.orderId, amount: outcome.amount);
          if (!mounted) return;
          if (!c.isPaid) {
            await _showProblem('입금 대기 중인 주문이에요. 입금이 확인되면 주문 내역에 보여요.', null);
            return;
          }
          _finish(orderId: c.orderId, amount: c.amount, method: c.method, receiptUrl: c.receiptUrl, byCoupon: false);
        } on ShopFunctionsException catch (e) {
          if (mounted) await _showProblem(bookServerMessage(e.reason), e.reason);
        }
    }
  }

  void _finish({
    required String orderId,
    required int amount,
    String? method,
    String? receiptUrl,
    required bool byCoupon,
  }) {
    _completed = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => BookOrderCompleteScreen(
          orderId: orderId,
          amount: amount,
          method: method,
          receiptUrl: receiptUrl,
          byCoupon: byCoupon,
          leadTimeText: _pricing?.leadTimeText,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AppOpenAdSuppressor(
    child: UnsavedChangesGuard(isDirty: () => _isDirty, child: _buildScreen(context)),
  );

  Widget _buildScreen(BuildContext context) {
    final open = ref.watch(bookOrderOpenProvider);
    final gateway = ref.watch(paymentGatewayProvider);
    if (!open) {
      return Scaffold(
        appBar: AppBar(title: const Text('책으로 주문하기')),
        body: const Center(
          child: Text('곧 주문할 수 있어요', style: TextStyle(color: AppColors.textSecondary)),
        ),
      );
    }
    final q = _quote;
    final total = q?.amounts.total;
    final bothTooMany = BookBinding.values.every(_tooMany);
    return Scaffold(
      appBar: AppBar(title: const Text('책으로 주문하기')),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.page),
                  children: [
                    _card(
                      title: '제본',
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final (i, b) in _visibleBindings.indexed) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(child: _bindingCard(b)),
                            ],
                          ],
                        ),
                        if (bothTooMany) ...[
                          const SizedBox(height: 10),
                          const Text(
                            kBookSplitPeriodText,
                            style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                          ),
                        ],
                        const SizedBox(height: 10),
                        const Text(kBookMakerLine, style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ),
                    if (_extraCopyAvailable) ...[
                      const SizedBox(height: 14),
                      _card(children: [_copiesRow()]),
                    ],
                    const SizedBox(height: 14),
                    _card(
                      title: '받는 곳',
                      children: [ShippingAddressForm(controller: _address)],
                    ),
                    const SizedBox(height: 14),
                    _card(title: '쿠폰', children: [_couponRow()]),
                    const SizedBox(height: 14),
                    _card(title: '금액', children: _amountRows(q)),
                    const SizedBox(height: 14),
                    _card(
                      children: [
                        _consent(
                          key: const ValueKey('book_consent_custom'),
                          value: _agreeCustom,
                          title: kBookCustomConsentTitle,
                          body: kBookCustomConsentBody,
                          onChanged: (v) => setState(() => _agreeCustom = v),
                        ),
                        _consent(
                          key: const ValueKey('book_consent_print'),
                          value: _agreePrint,
                          title: kBookPrintConsentTitle,
                          body: kBookPrintConsentBody,
                          onChanged: (v) => setState(() => _agreePrint = v),
                        ),
                      ],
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
                      if (_uploadFailed) ...[
                        const Text(
                          '인쇄용 파일을 올리지 못했어요. 청구된 금액은 없어요.',
                          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton(
                            key: const ValueKey('book_upload_retry'),
                            onPressed: _stage == null ? _makeUploadAndPay : null,
                            child: const Text('다시 시도'),
                          ),
                        ),
                      ] else ...[
                        if (total != null && total > 0 && gateway == null)
                          const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: Text('결제 준비 중이에요', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                          ),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const ValueKey('book_order_pay'),
                            onPressed: _canSubmit(gateway) ? _submit : null,
                            child: Text(
                              total == null
                                  ? '결제하기'
                                  : total == 0
                                  ? '무료 제작권으로 주문하기'
                                  : '${_won.format(total)}원 결제하기',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_stage != null) ...[
            const ModalBarrier(dismissible: false, color: Color(0x33000000)),
            Center(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.cardLarge),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                      const SizedBox(width: 14),
                      Text(_stage!, key: const ValueKey('book_order_stage'), style: const TextStyle(fontSize: 15)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _card({String? title, required List<Widget> children}) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.cardLarge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 14),
          ],
          ...children,
        ],
      ),
    ),
  );

  Widget _bindingCard(BookBinding b) {
    final reason = _unavailableReason(b);
    final selected = _selected == b && reason == null;
    final pricing = _pricing!;
    final pages = _pages(b);
    final price = _cardQuotes[b]?.amounts.book;
    final fg = reason == null ? AppColors.textPrimary : AppColors.textPlaceholder;
    return Semantics(
      button: true,
      selected: selected,
      enabled: reason == null,
      child: InkWell(
        key: ValueKey('book_binding_${b.name}'),
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: reason == null ? () => _select(b) : null,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: reason == null ? AppColors.surfaceLight : AppColors.closedBg,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: selected ? AppColors.primary : AppColors.borderCard, width: selected ? 2 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${pricing.bindings[b]!.label} · ${bindingKindLabel(b)}',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg),
              ),
              const SizedBox(height: 2),
              Text(bindingDescription(b), style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              const SizedBox(height: 10),
              Text(
                pages == null ? '—' : '$pages쪽',
                style: AppTextStyles.mono(size: 22, weight: FontWeight.w700, color: fg),
              ),
              const SizedBox(height: 2),
              if (reason != null)
                Text(reason, style: const TextStyle(fontSize: 12.5, color: AppColors.closedText))
              else
                Text(
                  price == null ? '가격 확인 중' : '${_won.format(price)}원',
                  style: AppTextStyles.mono(size: 15, weight: FontWeight.w700, color: AppColors.textPrimary),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _copiesRow() => Row(
    children: [
      const Expanded(
        child: Text('같은 책 한 권 더', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      ),
      IconButton(
        key: const ValueKey('book_copies_minus'),
        onPressed: _copies > 1 && _stage == null
            ? () {
                setState(() => _copies--);
                _scheduleQuote(immediate: true);
              }
            : null,
        icon: const Icon(Icons.remove),
      ),
      Text(
        '$_copies권',
        style: AppTextStyles.mono(size: 16, weight: FontWeight.w700, color: AppColors.textPrimary),
      ),
      IconButton(
        key: const ValueKey('book_copies_plus'),
        onPressed: _copies < kBookMaxCopies && _stage == null
            ? () {
                setState(() => _copies++);
                _scheduleQuote(immediate: true);
              }
            : null,
        icon: const Icon(Icons.add),
      ),
    ],
  );

  Widget _couponRow() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('book_coupon_field'),
              controller: _couponController,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(hintText: '쿠폰 코드'),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: const ValueKey('book_coupon_apply'),
            onPressed: _stage == null ? _applyCoupon : null,
            child: const Text('적용'),
          ),
        ],
      ),
      if (_couponMessage != null) ...[
        const SizedBox(height: 8),
        Text(
          _couponMessage!,
          key: const ValueKey('book_coupon_message'),
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: _couponOk ? FontWeight.w600 : FontWeight.w400,
            color: _couponOk ? AppColors.primary : AppColors.textSecondary,
          ),
        ),
      ],
    ],
  );

  List<Widget> _amountRows(BookQuote? q) {
    if (q == null) {
      return [
        Text(
          _quoting ? '금액 확인 중' : '금액을 불러오지 못했어요',
          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      ];
    }
    final a = q.amounts;
    Widget row(String label, int value, {bool strong = false, Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: strong ? 16 : 14.5,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
              color: strong ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          Text(
            '${value < 0 ? '−' : ''}${_won.format(value.abs())}원',
            key: key,
            style: AppTextStyles.mono(
              size: strong ? 22 : 14.5,
              weight: strong ? FontWeight.w700 : FontWeight.w400,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
    return [
      row('책 값', a.book),
      if (a.extraCopies > 0) row('한 권 더', a.extraCopies),
      row('배송비', a.shipping),
      if (a.remote > 0) row('제주·도서 추가', a.remote),
      if (a.coupon != 0) row('쿠폰', a.coupon),
      const Divider(height: 20, color: AppColors.borderMuted),
      row('합계', a.total, strong: true, key: const ValueKey('book_total')),
    ];
  }

  Widget _consent({
    required Key key,
    required bool value,
    required String title,
    required String body,
    required ValueChanged<bool> onChanged,
  }) => CheckboxListTile(
    key: key,
    value: value,
    onChanged: _stage == null ? (v) => onChanged(v ?? false) : null,
    controlAffinity: ListTileControlAffinity.leading,
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: const TextStyle(fontSize: 14.5)),
    subtitle: const Text('필수', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
    secondary: TextButton(onPressed: () => _showAgreement(title, body), child: const Text('보기')),
  );
}
