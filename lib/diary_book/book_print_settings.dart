import 'book_spec.dart';

/// 인쇄 파일 구성 설정(9차 N-1) — `config/book_pricing.print`에서 온다. 인쇄소 접수 규격이 확정
/// 전이라 값으로 둔다(코드에 숫자를 박지 않는다).
class BookPrintSettings {
  /// 중철: 표지를 따로 내야 하면 true(기본 false — interior.pdf 하나).
  final bool saddleSeparateCover;

  /// 무선 책등 두께 = [spineMmPerPage] × 내지 쪽수 + [spineMmBase].
  final double? spineMmPerPage;
  final double? spineMmBase;

  const BookPrintSettings({this.saddleSeparateCover = false, this.spineMmPerPage, this.spineMmBase});

  /// 무선 책등 두께(mm) — 값이 없으면 null(주문 불가).
  double? spineMm(int interiorPages) {
    final perPage = spineMmPerPage;
    final base = spineMmBase;
    if (perPage == null || base == null) return null;
    return perPage * interiorPages + base;
  }

  /// cover.pdf가 필요한지 — 무선은 늘, 중철은 [saddleSeparateCover]일 때.
  bool needsCover(BookBinding binding) => binding == BookBinding.perfect || saddleSeparateCover;
}
