import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/diary_book_source.dart';
import 'package:petcliniccheck/diary_book/diary_page_image_service.dart';
import 'package:petcliniccheck/diary_book/page_templates.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';

BookRenderFonts _fonts() => BookRenderFonts(
  handwriting: File('assets/fonts/nanum_pen_script/NanumPenScript-Regular.ttf').readAsBytesSync(),
  label: File('assets/fonts/IBMPlexSansKR-Regular.ttf').readAsBytesSync(),
);

BookPhoto _photo(int i, {int w = 1600, int h = 1200}) => BookPhoto(id: 'p$i', widthPx: w, heightPx: h);

BookDiaryEntry _entry({
  int photos = 0,
  String text = '오늘은 공원에서 낙엽을 밟았다.',
  List<String> activities = const ['산책', '간식'],
  BookWeather? weather = BookWeather.sunny,
  int photoW = 1600,
  int photoH = 1200,
}) => BookDiaryEntry(
  id: 'd1',
  date: DateTime(2026, 11, 29),
  weather: weather,
  activities: activities,
  text: text,
  photos: [for (var i = 0; i < photos; i++) _photo(i, w: photoW, h: photoH)],
);

String _r(MmRect r) =>
    '${r.x.toStringAsFixed(4)},${r.y.toStringAsFixed(4)},${r.width.toStringAsFixed(4)},${r.height.toStringAsFixed(4)}';

/// 공책형 쪽의 배치 지문 — 머리 칸·사진 칸·원고지·글자.
String _notebookFingerprint(BookPage page) => switch (page) {
  DiaryEntryPage() => [
    'diary',
    _r(page.headerRect),
    page.pictureBox == null ? '-' : _r(page.pictureBox!),
    for (final s in page.photos) '${s.photo.id}@${_r(s.rect)}',
    _r(page.grid.rect),
    page.grid.cells.map((r) => r.join()).join('|'),
  ].join(';'),
  ContinuationPage() => ['cont', _r(page.grid.rect), page.grid.cells.map((r) => r.join()).join('|')].join(';'),
  _ => page.runtimeType.toString(),
};

/// 책 속 그 일기의 쪽들(표지 다음부터, 메모·함께한 날들 앞까지).
List<BookPage> _bookPagesFor(BookDiaryEntry entry) {
  final layout =
      (layoutBook(
                BookInput(
                  petName: '구름이',
                  title: '',
                  periodStart: DateTime(2026, 11, 1),
                  periodEnd: DateTime(2026, 11, 30),
                  entries: [entry],
                ),
              )
              as BookLayoutOk)
          .layout;
  return [
    for (final p in layout.pages)
      if (p is DiaryEntryPage || p is ContinuationPage) p,
  ];
}

/// PDF 첫 쪽 MediaBox (가로, 세로) pt.
(double, double) _mediaBox(Uint8List pdf) {
  final m = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]').firstMatch(String.fromCharCodes(pdf))!;
  return (double.parse(m.group(1)!), double.parse(m.group(2)!));
}

const _mmPt = 72 / 25.4;

void main() {
  group('M-1 양식 파라미터 · 3:4 판', () {
    for (final (label, entry) in [
      ('사진 0장', _entry()),
      ('사진 2장', _entry(photos: 2)),
      ('사진 5장', _entry(photos: 5)),
      ('긴 글', _entry(photos: 1, text: '바스락 소리가 좋아서 계속 뛰었다. ' * 40)),
    ]) {
      test('$label: 공책형(기본값) = 지금 좌표 그대로 = 책 속 일기 쪽(회귀 없음)', () {
        final byDefault = layoutSingleDiary(entry);
        final notebook = layoutSingleDiary(entry, template: DiaryPageTemplate.notebook);
        final book = _bookPagesFor(entry);
        expect([for (final p in notebook) _notebookFingerprint(p)], [for (final p in byDefault) _notebookFingerprint(p)]);
        expect([for (final p in notebook) _notebookFingerprint(p)], [for (final p in book) _notebookFingerprint(p)]);
      });
    }

    test('양식을 쓸 수 있는 사진 수: 공책 0장~, 폴라로이드 1장~, 네컷 2장~', () {
      expect(diaryPageTemplateAvailable(DiaryPageTemplate.notebook, 0), isTrue);
      expect(diaryPageTemplateAvailable(DiaryPageTemplate.polaroid, 0), isFalse);
      expect(diaryPageTemplateAvailable(DiaryPageTemplate.polaroid, 1), isTrue);
      expect(diaryPageTemplateAvailable(DiaryPageTemplate.fourCut, 1), isFalse);
      expect(diaryPageTemplateAvailable(DiaryPageTemplate.fourCut, 2), isTrue);
    });

    test('판은 3:4, 공책형 A5 쪽은 판 가운데(안전 영역 안)', () {
      const c = kDiaryPageCanvas;
      expect(c.widthMm / c.heightMm, closeTo(3 / 4, 1e-9));
      final place = notebookPageRect(BookSpec.a5, c);
      expect(place.width, BookSpec.a5.widthMm);
      expect(place.height, BookSpec.a5.heightMm);
      expect(place.x, closeTo(c.widthMm - place.right, 1e-9));
      expect(place.y, closeTo(c.heightMm - place.bottom, 1e-9));
      // 쪽 안의 글·사진(쪽 안전 영역)은 판의 안전 영역 안.
      expect(place.x + BookSpec.a5.safeMm, greaterThanOrEqualTo(c.safeMm));
      expect(place.y + BookSpec.a5.safeMm, greaterThanOrEqualTo(c.safeMm));
    });

    test('공유 이미지는 1080×1440 — 판 크기 PDF를 공유 dpi로', () async {
      final pages = layoutSingleDiary(_entry(photos: 1));
      final pdf = await renderBookPdf(
        BookLayout(pages),
        spec: BookSpec.a5,
        fonts: _fonts(),
        loadPhoto: (_) => null,
        pageNumbers: false,
        shareFooter: kShareFooterText,
        canvas: kDiaryPageCanvas,
      );
      final (w, h) = _mediaBox(pdf);
      expect(w, closeTo(kDiaryPageCanvas.widthMm * _mmPt, 0.5));
      expect(h, closeTo(kDiaryPageCanvas.heightMm * _mmPt, 0.5));
      final dpi = DiaryPageImageService.shareDpi();
      expect((w / 72 * dpi).round(), 1080);
      expect((h / 72 * dpi).round(), 1440);
    });

    test('캐시 키에 양식이 들어간다(양식마다 따로 재사용)', () {
      final e = _entry(photos: 2);
      final keys = {
        for (final t in DiaryPageTemplate.values) diaryPageCacheKey(e, BookSpec.a5, share: false, template: t),
      };
      expect(keys, hasLength(3));
      expect(
        diaryPageCacheKey(e, BookSpec.a5, share: true),
        isNot(diaryPageCacheKey(e, BookSpec.a5, share: false)),
      );
    });

    test('렌더러 버전을 올렸다(캐시된 옛 판 무효화)', () {
      expect(kBookRendererVersion, greaterThanOrEqualTo(5));
    });
  });
}
