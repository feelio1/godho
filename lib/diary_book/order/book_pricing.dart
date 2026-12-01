import '../book_print_settings.dart';
import '../book_spec.dart';

/// 그림일기 책 가격표(9차) — Firestore `config/book_pricing`. 서버(functions/src/book_pricing.js)와
/// 같은 규칙으로 읽고 계산한다. 앱 계산은 화면 미리보기용이고 **최종 금액은 늘 서버**가 정한다.
/// 두 구현이 같은 값을 내는지는 공용 픽스처 functions/test/fixtures/book_pricing_cases.json으로 확인한다.
/// 이 파일은 순수 Dart다(Flutter·Firebase 없음).
class BookPriceTier {
  final int maxPages;
  final int price;

  const BookPriceTier(this.maxPages, this.price);
}

class BookBindingPricing {
  final bool enabled;
  final String label;
  final String printer;
  final List<BookPriceTier> tiers;

  /// 한 권 더 가격 — null이면 1권만.
  final int? extraCopyPrice;

  const BookBindingPricing({
    required this.enabled,
    required this.label,
    required this.printer,
    required this.tiers,
    required this.extraCopyPrice,
  });

  /// 쪽수에 맞는 첫 구간 가격(없으면 null — 그 제본은 주문 불가).
  int? priceFor(int pageCount) {
    for (final t in tiers) {
      if (pageCount <= t.maxPages) return t.price;
    }
    return null;
  }
}

class BookPricing {
  final int shippingFee;
  final int remoteExtraFee;
  final String? leadTimeText;
  final Map<BookBinding, BookBindingPricing> bindings;
  final BookPrintSettings print;

  const BookPricing({
    required this.shippingFee,
    required this.remoteExtraFee,
    required this.leadTimeText,
    required this.bindings,
    required this.print,
  });

  /// 형식 검사 — 틀리면 null(주문 닫힘). 서버 parsePricing과 같은 규칙.
  static BookPricing? parse(Map<String, dynamic>? raw) {
    if (raw == null || raw['currency'] != 'KRW') return null;
    bool nonNegInt(Object? v) => v is int && v >= 0;
    if (!nonNegInt(raw['shippingFee']) || !nonNegInt(raw['remoteExtraFee'])) return null;
    final bindingsRaw = raw['bindings'];
    if (bindingsRaw is! Map) return null;
    final bindings = <BookBinding, BookBindingPricing>{};
    for (final binding in BookBinding.values) {
      final b = bindingsRaw[binding.name];
      if (b is! Map) return null;
      if (b['enabled'] is! bool || b['label'] is! String || b['printer'] is! String) return null;
      final tiersRaw = b['tiers'];
      if (tiersRaw is! List || tiersRaw.isEmpty) return null;
      final tiers = <BookPriceTier>[];
      var prev = 0;
      for (final t in tiersRaw) {
        if (t is! Map) return null;
        final maxPages = t['maxPages'];
        final price = t['price'];
        if (maxPages is! int || maxPages <= prev || price is! int || price <= 0) return null;
        prev = maxPages;
        tiers.add(BookPriceTier(maxPages, price));
      }
      final extra = b['extraCopyPrice'];
      if (extra != null && (extra is! int || extra <= 0)) return null;
      bindings[binding] = BookBindingPricing(
        enabled: b['enabled'] as bool,
        label: b['label'] as String,
        printer: b['printer'] as String,
        tiers: tiers,
        extraCopyPrice: extra as int?,
      );
    }
    final print = raw['print'] is Map ? raw['print'] as Map : const {};
    final perfect = print['perfect'] is Map ? print['perfect'] as Map : const {};
    final perPage = perfect['spineMmPerPage'];
    final base = perfect['spineMmBase'];
    if (perPage is! num || perPage <= 0 || base is! num || base < 0) return null;
    final saddle = print['saddle'] is Map ? print['saddle'] as Map : const {};
    final separate = saddle['separateCover'];
    if (separate != null && separate is! bool) return null;
    final lead = raw['leadTimeText'];
    return BookPricing(
      shippingFee: raw['shippingFee'] as int,
      remoteExtraFee: raw['remoteExtraFee'] as int,
      leadTimeText: lead is String && lead.trim().isNotEmpty ? lead.trim() : null,
      bindings: bindings,
      print: BookPrintSettings(
        saddleSeparateCover: separate == true,
        spineMmPerPage: perPage.toDouble(),
        spineMmBase: base.toDouble(),
      ),
    );
  }
}

/// 무료 제작권 쿠폰 조건(서버가 확인한 결과를 화면에 옮길 때도 쓴다).
class BookCouponTerms {
  /// 'saddle' | 'perfect' | 'any'.
  final String binding;
  final int? maxPages;
  final bool includesShipping;

  const BookCouponTerms({required this.binding, this.maxPages, required this.includesShipping});
}

/// 금액 내역 — coupon은 0 또는 음수.
class BookAmounts {
  final int book;
  final int extraCopies;
  final int shipping;
  final int remote;
  final int coupon;
  final int total;

  const BookAmounts({
    required this.book,
    required this.extraCopies,
    required this.shipping,
    required this.remote,
    required this.coupon,
    required this.total,
  });

  factory BookAmounts.fromMap(Map<String, dynamic> m) => BookAmounts(
        book: (m['book'] as num).toInt(),
        extraCopies: (m['extraCopies'] as num).toInt(),
        shipping: (m['shipping'] as num).toInt(),
        remote: (m['remote'] as num).toInt(),
        coupon: (m['coupon'] as num).toInt(),
        total: (m['total'] as num).toInt(),
      );

  Map<String, int> toMap() => {
        'book': book,
        'extraCopies': extraCopies,
        'shipping': shipping,
        'remote': remote,
        'coupon': coupon,
        'total': total,
      };
}

const int kBookMaxCopies = 5;

/// 제본 쪽수 규칙 — 서버 pageRuleProblem과 같다. 문제 없으면 null.
String? bookPageRuleProblem(BookBinding binding, int pageCount) {
  if (pageCount < 4) return 'page-count';
  if (pageCount % binding.pageMultiple != 0 || pageCount > binding.maxPages) return 'page-count';
  return null;
}

/// 금액 계산 — 주문할 수 없으면 (problem, null).
(String?, BookAmounts?) quoteBook(
  BookPricing pricing, {
  required BookBinding binding,
  required int pageCount,
  required int copies,
  required bool isRemote,
  BookCouponTerms? coupon,
}) {
  final pageProblem = bookPageRuleProblem(binding, pageCount);
  if (pageProblem != null) return (pageProblem, null);
  final b = pricing.bindings[binding]!;
  if (!b.enabled) return ('binding-disabled', null);
  final book = b.priceFor(pageCount);
  if (book == null) return ('page-count', null);
  if (copies < 1 || copies > kBookMaxCopies) return ('copies', null);
  if (copies > 1 && b.extraCopyPrice == null) return ('copies', null);
  final extraCopies = copies > 1 ? b.extraCopyPrice! * (copies - 1) : 0;
  final shipping = pricing.shippingFee;
  final remote = isRemote ? pricing.remoteExtraFee : 0;
  var couponAmount = 0;
  if (coupon != null) {
    if (coupon.binding != 'any' && coupon.binding != binding.name) return ('coupon-binding', null);
    if (coupon.maxPages != null && pageCount > coupon.maxPages!) return ('coupon-pages', null);
    couponAmount = -(book + (coupon.includesShipping ? shipping + remote : 0));
  }
  return (
    null,
    BookAmounts(
      book: book,
      extraCopies: extraCopies,
      shipping: shipping,
      remote: remote,
      coupon: couponAmount,
      total: book + extraCopies + shipping + remote + couponAmount,
    ),
  );
}
