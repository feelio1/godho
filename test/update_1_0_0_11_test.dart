import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/book_print_settings.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';
import 'package:pdf/pdf.dart';

BookDiaryEntry _entry(int i) => BookDiaryEntry(
      id: 'd$i',
      date: DateTime(2026, 1, 1).add(Duration(days: i)),
      weather: null,
      activities: const [],
      text: '',
      photos: const [],
    );

BookInput _input(int diaries) => BookInput(
      petName: '구름이',
      title: '',
      periodStart: DateTime(2026, 1, 1),
      periodEnd: DateTime(2026, 12, 31),
      entries: [for (var i = 0; i < diaries; i++) _entry(i)],
    );

void main() {
  group('9차 V-1 제본별 쪽수 규칙', () {
    test('버전 1.0.0+11, intl 0.20.3 그대로', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('\nversion: 1.0.0+11\n'));
      expect(pubspec, contains('\n  intl: 0.20.3\n'));
    });

    test('미리보기 기본값은 무선(짝수, 120쪽) 그대로', () {
      expect(BookSpec.a5.binding, BookBinding.perfect);
      expect(BookSpec.a5.maxPages, 120);
      expect(BookSpec.a5.withBinding(BookBinding.saddle).maxPages, 64);
      expect(BookSpec.a5.withBinding(BookBinding.perfect).maxPages, 120);
      expect(BookSpec.a5.printWidthMm, 154);
      expect(BookSpec.a5.printHeightMm, 216);
    });

    test('중철은 4의 배수까지 메모로 채우고, 무선은 짝수', () {
      // 표지 + 일기 n쪽 + 함께한 날들 = n + 2쪽.
      for (final n in [1, 2, 3, 4, 5, 9, 37]) {
        final saddle = layoutBook(_input(n), spec: BookSpec.a5.withBinding(BookBinding.saddle));
        final perfect = layoutBook(_input(n), spec: BookSpec.a5.withBinding(BookBinding.perfect));
        final s = (saddle as BookLayoutOk).layout;
        final p = (perfect as BookLayoutOk).layout;
        expect(s.pageCount % 4, 0, reason: 'n=$n');
        expect(p.pageCount.isEven, isTrue, reason: 'n=$n');
        expect(s.pageCount, greaterThanOrEqualTo(n + 2));
        expect(s.pageCount - (n + 2), lessThan(4));
        // 일기는 하나도 빠지지 않는다.
        expect(s.pages.whereType<DiaryEntryPage>().length, n);
        expect(p.pages.whereType<DiaryEntryPage>().length, n);
        expect(s.pages.last, isA<SummaryPage>());
      }
    });

    test('중철 64쪽·무선 120쪽을 넘으면 일기를 빼지 않고 오류', () {
      // 62편 → 64쪽: 중철 가능. 63편 → 65 → 68쪽: 중철 불가, 무선(66쪽) 가능.
      expect(layoutBook(_input(62), spec: BookSpec.a5.withBinding(BookBinding.saddle)), isA<BookLayoutOk>());
      final over = layoutBook(_input(63), spec: BookSpec.a5.withBinding(BookBinding.saddle));
      expect(over, isA<BookLayoutTooManyPages>());
      expect((over as BookLayoutTooManyPages).pageCount, 68);
      expect(over.maxPages, 64);
      expect(layoutBook(_input(63), spec: BookSpec.a5.withBinding(BookBinding.perfect)), isA<BookLayoutOk>());
      final both = layoutBook(_input(119), spec: BookSpec.a5.withBinding(BookBinding.perfect));
      expect(both, isA<BookLayoutTooManyPages>());
      expect((both as BookLayoutTooManyPages).maxPages, 120);
    });
  });

  group('9차 V-2 인쇄용 PDF', () {
    BookRenderFonts fonts() => BookRenderFonts(
          handwriting: File('assets/fonts/nanum_pen_script/NanumPenScript-Regular.ttf').readAsBytesSync(),
          label: File('assets/fonts/IBMPlexSansKR-Regular.ttf').readAsBytesSync(),
        );

    /// PDF의 쪽 크기(mm) 목록.
    List<(double, double)> mediaBoxesMm(List<int> pdf) => [
          for (final m in RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]').allMatches(String.fromCharCodes(pdf)))
            (double.parse(m.group(1)!) / PdfPageFormat.mm, double.parse(m.group(2)!) / PdfPageFormat.mm),
        ];

    BookLayout layoutOf(int diaries, BookBinding binding) =>
        (layoutBook(_input(diaries), spec: BookSpec.a5.withBinding(binding)) as BookLayoutOk).layout;

    test('렌더러 버전을 올렸다(인쇄용 출력 추가)', () => expect(kBookRendererVersion, greaterThanOrEqualTo(9)));

    test('interior.pdf: 도련 포함 154×216mm, 쪽 수 = 주문 쪽수(표지 포함), 미리보기는 148×210 그대로', () async {
      final layout = layoutOf(5, BookBinding.saddle); // 1 + 5 + 1 = 7 → 8쪽
      final spec = BookSpec.a5.withBinding(BookBinding.saddle);
      final print = await renderBookPdf(layout, spec: spec, fonts: fonts(), loadPhoto: (_) => null, printBleedMm: spec.bleedMm);
      final boxes = mediaBoxesMm(print);
      expect(boxes, hasLength(layout.pageCount));
      expect(layout.pageCount, 8);
      for (final (w, h) in boxes) {
        expect(w, closeTo(154, 0.05));
        expect(h, closeTo(216, 0.05));
      }
      final preview = await renderBookPdf(layout, spec: spec, fonts: fonts(), loadPhoto: (_) => null);
      for (final (w, h) in mediaBoxesMm(preview)) {
        expect(w, closeTo(148, 0.05));
        expect(h, closeTo(210, 0.05));
      }
    });

    test('무선 cover.pdf: 펼침면 폭 = 도련 3 + 뒤표지 148 + 책등 + 앞표지 148 + 도련 3, 높이 216', () async {
      final spec = BookSpec.a5.withBinding(BookBinding.perfect);
      final layout = layoutOf(38, BookBinding.perfect); // 40쪽
      // 책등 계산은 설정값으로(숫자를 앱에 박지 않는다) — 테스트 값.
      const settings = BookPrintSettings(spineMmPerPage: 0.1, spineMmBase: 1);
      final spine = settings.spineMm(layout.pageCount)!;
      expect(spine, closeTo(0.1 * 40 + 1, 1e-9));
      final cover = layout.pages.whereType<CoverPage>().first;
      final pdf = await renderBookCoverSpreadPdf(cover, spec: spec, fonts: fonts(), loadPhoto: (_) => null, spineMm: spine);
      final boxes = mediaBoxesMm(pdf);
      expect(boxes, hasLength(1));
      expect(boxes.single.$1, closeTo(3 + 148 + spine + 148 + 3, 0.05));
      expect(boxes.single.$2, closeTo(216, 0.05));
      final g = coverSpreadGeometry(spec, bleedMm: 3, spineMm: spine);
      expect(g.spineX, 151);
      expect(g.frontX, closeTo(151 + spine, 1e-9));
      expect(kSpineTextMinMm, 6);
    });

    test('표지 파일이 필요한지 — 무선은 늘, 중철은 별도 표지 설정일 때만, 책등 설정 없으면 null', () {
      const none = BookPrintSettings();
      expect(none.needsCover(BookBinding.perfect), isTrue);
      expect(none.needsCover(BookBinding.saddle), isFalse);
      expect(const BookPrintSettings(saddleSeparateCover: true).needsCover(BookBinding.saddle), isTrue);
      expect(none.spineMm(40), isNull);
    });
  });
}
