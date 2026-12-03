import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart' show PdfColor;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:petcliniccheck/ads/app_open_ad_suppression.dart';
import 'package:petcliniccheck/diary/models/diary.dart';
import 'package:petcliniccheck/diary_book/diary_page_template_prefs.dart';
import 'package:petcliniccheck/diary_book/screens/diary_page_screen.dart';
import 'package:petcliniccheck/models/pet.dart';
import 'package:petcliniccheck/providers/auth_provider.dart';
import 'package:petcliniccheck/providers/effective_pets_provider.dart';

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

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 그리기 대신 호출만 기록하는 이미지 서비스.
class _FakePageService extends DiaryPageImageService {
  final Directory dir;
  final calls = <(bool, DiaryPageTemplate, String)>[];

  _FakePageService(this.dir);

  @override
  Future<List<File>> generate(
    BookDiaryEntry entry, {
    required bool share,
    BookSpec spec = BookSpec.a5,
    DiaryPageTemplate template = DiaryPageTemplate.notebook,
    String petName = '',
  }) async {
    calls.add((share, template, petName));
    final f = File('${dir.path}/${entry.id}_${share ? 'share' : 'view'}_${template.name}_0.png');
    f.writeAsBytesSync(img.encodePng(img.Image(width: 3, height: 4)));
    return [f];
  }
}

Diary _diary({int photos = 1, String text = '오늘은 공원에서 낙엽을 밟았다.'}) => Diary(
  id: 'd1',
  date: DateTime(2026, 11, 29),
  petIds: const ['account:p1'],
  weather: DiaryWeather.sunny,
  activities: const [DiaryActivity.walk],
  text: text,
  photos: [
    for (var i = 0; i < photos; i++) DiaryPhoto(path: 'https://example.com/p$i.jpg', width: 1600, height: 1200, order: i),
  ],
  createdAt: DateTime(2026, 11, 29, 20),
  updatedAt: DateTime(2026, 11, 29, 20),
);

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
      expect(keys, hasLength(DiaryPageTemplate.values.length));
      expect(
        diaryPageCacheKey(e, BookSpec.a5, share: true),
        isNot(diaryPageCacheKey(e, BookSpec.a5, share: false)),
      );
    });

    test('렌더러 버전을 올렸다(캐시된 옛 판 무효화)', () {
      expect(kBookRendererVersion, greaterThanOrEqualTo(5));
    });
  });

  group('M-2·P-2 사진카드형(코드 이름 polaroid)', () {
    PolaroidPage polaroid(BookDiaryEntry e) =>
        layoutSingleDiary(e, template: DiaryPageTemplate.polaroid).single as PolaroidPage;

    test('사진 0장이면 고를 수 없다 — 공책형으로 배치', () {
      final pages = layoutSingleDiary(_entry(), template: DiaryPageTemplate.polaroid);
      expect(pages.first, isA<DiaryEntryPage>());
    });

    test('사진은 1장만(첫 사진) — 뒤에 겹치는 둘째 장 없음', () {
      for (final n in [1, 2, 5]) {
        final page = polaroid(_entry(photos: n));
        expect(page.photo.photo.id, 'p0', reason: '$n장');
      }
    });

    test('즉석사진 비율: 틀 54:86, 사진 칸 46:62(세로 약 3:4), 위·양옆 여백 같고 아래가 넓다, -3도', () {
      final page = polaroid(_entry(photos: 1, photoW: 3024, photoH: 4032));
      final f = page.frame;
      final p = page.photo.rect;
      expect(f.height / f.width, closeTo(86 / 54, 1e-9));
      expect(p.height / p.width, closeTo(62 / 46, 1e-9));
      expect(p.width / f.width, closeTo(46 / 54, 1e-9));
      final side = p.x - f.x;
      expect(f.right - p.right, closeTo(side, 1e-9));
      expect(p.y - f.y, closeTo(side, 1e-9));
      expect(f.bottom - p.bottom, greaterThan(side * 3));
      expect(page.rotationDeg, -3);
      // 가운데 기준 cover 크롭 — 3:4 세로 사진은 거의 그대로, 크기를 모르면 자르지 않음.
      expect(page.photo.crop.width, closeTo(1, 0.02));
      final unknown = polaroid(_entry(photos: 1, photoW: 0, photoH: 0)).photo.crop;
      expect((unknown.width, unknown.height), (1.0, 1.0));
    });

    test('캡션은 아래 여백 마커 손글씨 1줄 — 넘치면 "…", 글이 비면 활동 라벨, 그것도 없으면 비움', () {
      final long = polaroid(_entry(photos: 1, text: '바스락 소리가 좋아서 계속 뛰었다. ' * 4));
      expect(long.captionLines, hasLength(1));
      expect(long.captionLines.single, endsWith('…'));
      expect(long.textTruncated, isTrue);
      final short = polaroid(_entry(photos: 1, text: '낙엽 밟기'));
      expect(short.captionLines, ['낙엽 밟기']);
      expect(short.textTruncated, isFalse);
      final acts = polaroid(_entry(photos: 1, text: ''));
      expect(acts.captionLines, ['산책 · 간식']);
      expect(acts.captionFromActivities, isTrue);
      final none = polaroid(_entry(photos: 1, text: '', activities: const []));
      expect(none.captionRect, isNull);
      expect(none.captionLines, isEmpty);
    });

    test('장식: 위 버터 테이프·오른쪽 아래 줄무늬 테이프, 스티커(날씨·발자국·별), 고무도장 "2026 / 11.29"', () {
      final page = polaroid(_entry(photos: 1));
      expect(page.tapes.map((t) => t.striped), [false, true]);
      expect(page.stickers.map((s) => s.kind), [StickerKind.weather, StickerKind.paw, StickerKind.star]);
      expect(page.stickers.first.weather, BookWeather.sunny);
      expect(page.stampYear, '2026');
      expect(page.stampDate, '11.29');
      final noWeather = polaroid(_entry(photos: 1, weather: null));
      expect(noWeather.stickers.map((s) => s.kind), [StickerKind.paw, StickerKind.star]);
    });

    test('스티커·도장은 사진·캡션을 가리지 않고 판 안전 영역·하단 표시 띠 안쪽(테이프만 모서리를 덮어도 됨)', () {
      const c = kDiaryPageCanvas;
      for (final e in [_entry(photos: 1), _entry(photos: 1, photoW: 3024, photoH: 4032, text: '가나다 ' * 30)]) {
        final page = polaroid(e);
        final f = page.frame;
        final covered = [
          rotatedBounds(page.photo.rect, page.rotationDeg, f.centerX, f.centerY),
          if (page.captionRect != null) rotatedBounds(page.captionRect!, page.rotationDeg, f.centerX, f.centerY),
        ];
        final decorations = [for (final s in page.stickers) s.bounds, page.stampRect];
        for (final d in decorations) {
          for (final r in covered) {
            expect(rectsOverlap(d, r), isFalse, reason: '$d vs $r');
          }
          expect(d.x, greaterThanOrEqualTo(c.safeMm));
          expect(d.y, greaterThanOrEqualTo(c.safeMm));
          expect(d.right, lessThanOrEqualTo(c.widthMm - c.safeMm));
          expect(d.bottom, lessThanOrEqualTo(c.heightMm - c.safeMm - 5));
        }
        final card = rotatedBounds(f, page.rotationDeg, f.centerX, f.centerY);
        expect(card.y, greaterThanOrEqualTo(c.safeMm));
        expect(card.bottom, lessThanOrEqualTo(c.heightMm - c.safeMm - 5));
      }
    });

    test('줄 나누기: 낱말 경계에서 끊고, "…"까지 한 줄 폭 안', () {
      final w = wrapHandText('오늘은 공원에서 낙엽을 밟았다', maxEm: 5, maxLines: 3);
      expect(w.lines.first, '오늘은');
      for (final line in w.lines) {
        expect(handTextEm(line), lessThanOrEqualTo(5 + 0.94));
      }
      final cut = wrapHandText('가' * 50, maxEm: 6, maxLines: 2);
      expect(cut.truncated, isTrue);
      expect(cut.lines.last, endsWith('…'));
      expect(handTextEm(cut.lines.last.replaceAll('…', '')) + 0.94, lessThanOrEqualTo(6));
      expect(wrapHandText('', maxEm: 6, maxLines: 2).lines, isEmpty);
    });
  });

  group('M-3 네컷형', () {
    FourCutPage fourCut(BookDiaryEntry e, {String petName = '구름이'}) =>
        layoutSingleDiary(e, template: DiaryPageTemplate.fourCut, petName: petName).single as FourCutPage;

    test('사진 0~1장이면 고를 수 없다 — 공책형으로 배치', () {
      for (final n in [0, 1]) {
        final pages = layoutSingleDiary(_entry(photos: n), template: DiaryPageTemplate.fourCut);
        expect(pages.first, isA<DiaryEntryPage>(), reason: '$n장');
      }
    });

    test('4장·5장: 앞 4장이 2×2 칸에 사진 순서대로, 칸은 가로 4:3·간격 일정', () {
      for (final n in [4, 5]) {
        final page = fourCut(_entry(photos: n));
        expect([for (final s in page.photos) s.photo.id], ['p0', 'p1', 'p2', 'p3'], reason: '$n장');
        expect(page.dateCard, isNull);
        expect(page.textCard, isNull);
        for (final s in page.photos) {
          expect(s.rect.width / s.rect.height, closeTo(4 / 3, 1e-9));
        }
        final r = [for (final s in page.photos) s.rect];
        expect(r[1].x - r[0].right, closeTo(r[2].y - r[0].bottom, 1e-9));
      }
    });

    test('3장: 세 칸은 사진, 넷째 칸은 크림색 날짜 카드(+날씨)', () {
      final page = fourCut(_entry(photos: 3));
      expect([for (final s in page.photos) s.photo.id], ['p0', 'p1', 'p2']);
      expect(page.dateCard, isNotNull);
      expect(page.dateCard!.date, '11.29');
      expect(page.dateCard!.weatherIcon?.weather, BookWeather.sunny);
      expect(page.textCard, isNull);
    });

    test('2장: 위 두 칸은 사진, 아래 두 칸은 합친 글 카드(글 앞부분 2줄, 넘치면 "…")', () {
      final page = fourCut(_entry(photos: 2, text: '처음으로 바닷가에 갔다. ' * 8));
      expect([for (final s in page.photos) s.photo.id], ['p0', 'p1']);
      final card = page.textCard!;
      expect(card.lines, hasLength(2));
      expect(card.lines.last, endsWith('…'));
      expect(page.textTruncated, isTrue);
      expect(card.rect.width, closeTo(page.photos[1].rect.right - page.photos[0].rect.x, 1e-9));
      // 글은 카드에 들어갔으니 띠의 글 한 줄은 없다.
      expect(page.line, isNull);
    });

    test('묶음은 판 세로 가운데, 사진 2장이면 사진 → 제목·날짜 → 글 카드 순서', () {
      for (final n in [2, 3, 4]) {
        final page = fourCut(_entry(photos: n));
        final groupTop = page.photos.first.rect.y;
        final groupBottom = page.textCard?.rect.bottom ?? page.dateCard?.rect.bottom ?? page.lineRect?.bottom ?? page.infoRect.bottom;
        final bottom = n == 3 ? (page.lineRect?.bottom ?? page.infoRect.bottom) : groupBottom;
        const areaTop = 10.0;
        final areaBottom = kDiaryPageCanvas.heightMm - FourCutMetrics.groupBottomInset;
        expect(groupTop - areaTop, closeTo(areaBottom - bottom, 1e-6), reason: '$n장');
      }
      final two = fourCut(_entry(photos: 2));
      expect(two.photos.map((s) => s.rect.y).toSet(), hasLength(1), reason: '사진 한 줄');
      expect(two.titleRect.y, greaterThan(two.photos.first.rect.bottom));
      expect(two.infoRect.y, greaterThan(two.titleRect.bottom - 1e-9));
      expect(two.textCard!.rect.y, greaterThan(two.infoRect.bottom));
    });

    test('제목·정보 줄·글 한 줄: "{이름}의 {첫 활동} 네컷", "2026.11.29 · 맑음 · 산책 · 간식", 1줄 넘치면 "…"', () {
      final page = fourCut(_entry(photos: 4, text: '목욕하고 드라이기 바람에 깜짝 놀랐다. ' * 4));
      expect(page.title, '구름이의 산책 네컷');
      expect(page.infoText, '2026.11.29 · 맑음 · 산책 · 간식');
      expect(page.line, endsWith('…'));
      expect(page.textTruncated, isTrue);
      final short = fourCut(_entry(photos: 4, text: '짧은 산책'));
      expect(short.line, '짧은 산책');
      expect(short.textTruncated, isFalse);
      final empty = fourCut(_entry(photos: 4, text: ''));
      expect(empty.line, isNull);
      expect(empty.lineRect, isNull);
      expect(fourCut(_entry(photos: 2), petName: '').title, '오늘의 산책 네컷');
      expect(fourCut(_entry(photos: 2, activities: const [])).title, '구름이의 하루 네컷');
    });

    test('모든 칸·글은 판 안전 영역 안, 하단 표시 띠보다 위', () {
      const c = kDiaryPageCanvas;
      for (final n in [2, 3, 4]) {
        final page = fourCut(_entry(photos: n));
        final rects = [
          for (final s in page.photos) s.rect,
          if (page.dateCard != null) page.dateCard!.rect,
          if (page.textCard != null) page.textCard!.rect,
          page.titleRect,
          page.infoRect,
          if (page.lineRect != null) page.lineRect!,
        ];
        for (final r in rects) {
          expect(r.x, greaterThanOrEqualTo(c.safeMm - 1e-9));
          expect(r.y, greaterThanOrEqualTo(c.safeMm - 1e-9));
          expect(r.right, lessThanOrEqualTo(c.widthMm - c.safeMm + 1e-9));
          expect(r.bottom, lessThanOrEqualTo(c.heightMm - c.safeMm - 5 + 1e-9));
        }
      }
    });
  });

  group('M-4 양식 고르기', () {
    late Directory dir;
    late _FakePageService service;
    late AppOpenAdSuppression suppression;
    List<XFile>? shared;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('m4');
      service = _FakePageService(dir);
      suppression = AppOpenAdSuppression();
      shared = null;
    });
    tearDown(() => dir.delete(recursive: true));

    Future<void> pump(WidgetTester tester, Diary diary) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
            diaryPageImageServiceProvider.overrideWithValue(service),
            adSuppressionProvider.overrideWithValue(suppression),
            diaryPageSharerProvider.overrideWithValue((files) async => shared = files),
            effectivePetsProvider.overrideWith(
              (ref) async => const [Pet(id: 'account:p1', name: '구름이', species: PetSpecies.dog)],
            ),
          ],
          child: MaterialApp(home: DiaryPageScreen(diary: diary)),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, DiaryPageTemplate t) async {
      await tester.tap(find.byKey(ValueKey('diary_page_template_${t.name}')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    test('처음 양식: 기억한 양식을 쓸 수 있으면 그것, 아니면 공책형(기억 없음 = 사진관형 — 사진관 지시서)', () {
      expect(initialDiaryPageTemplate(null, 3), DiaryPageTemplate.photoStrip);
      expect(initialDiaryPageTemplate(null, 1), DiaryPageTemplate.notebook);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.polaroid, 1), DiaryPageTemplate.polaroid);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.polaroid, 0), DiaryPageTemplate.notebook);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.fourCut, 1), DiaryPageTemplate.notebook);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.fourCut, 2), DiaryPageTemplate.fourCut);
    });

    test('마지막 양식은 기기에 기억(계정 무관)', () async {
      SharedPreferences.setMockInitialValues({});
      const prefs = DiaryPageTemplatePrefs();
      expect(await prefs.load(), isNull);
      await prefs.save(DiaryPageTemplate.fourCut);
      expect(await prefs.load(), DiaryPageTemplate.fourCut);
    });

    testWidgets('사진 1장이면 기본은 공책형, 칩 4개(사진관·네컷·사진카드·공책), 못 쓰는 양식은 회색 안내만', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, _diary(photos: 1));
      expect(find.text('사진관'), findsOneWidget);
      expect(find.text('공책'), findsOneWidget);
      expect(find.text('사진카드'), findsOneWidget);
      expect(find.text('폴라로이드'), findsNothing);
      expect(find.text('네컷'), findsOneWidget);
      expect(service.calls, [(false, DiaryPageTemplate.notebook, '')]);
      expect(find.text(kDiaryPageTruncatedNotice), findsNothing, reason: '공책형은 자르지 않는다');

      await tap(tester, DiaryPageTemplate.fourCut);
      expect(find.text('사진이 2장 이상 있을 때 쓸 수 있어요'), findsOneWidget);
      expect(service.calls.map((c) => c.$2), isNot(contains(DiaryPageTemplate.fourCut)));
      expect((await SharedPreferences.getInstance()).getString('diary_page_template_v1'), isNull);
    });

    testWidgets('폴라로이드로 바꾸면 그 양식으로 그리고 기억, 글이 잘리면 회색 안내, 공유도 그 양식', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, _diary(photos: 1, text: '바스락 소리가 좋아서 계속 뛰었다. ' * 10));
      await tap(tester, DiaryPageTemplate.polaroid);
      expect(service.calls.last, (false, DiaryPageTemplate.polaroid, ''));
      expect(find.text('사진이 1장 이상 있을 때 쓸 수 있어요'), findsNothing);
      expect(find.text(kDiaryPageTruncatedNotice), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString('diary_page_template_v1'), 'polaroid');

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('diary_page_share')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(service.calls.last, (true, DiaryPageTemplate.polaroid, ''));
      expect(shared!.single.path, endsWith('_share_polaroid_0.png'));
      expect(suppression.isSuppressed, isFalse);
    });

    testWidgets('사진 0장: 폴라로이드·네컷 칩은 회색, 누르면 안내', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, _diary(photos: 0));
      await tap(tester, DiaryPageTemplate.polaroid);
      expect(find.text('사진이 1장 이상 있을 때 쓸 수 있어요'), findsOneWidget);
      expect(service.calls.map((c) => c.$2).toSet(), {DiaryPageTemplate.notebook});
    });

    testWidgets('기억한 양식(네컷)을 이 일기에서 못 쓰면 공책형으로, 쓸 수 있으면 네컷(이름은 제목용)', (tester) async {
      SharedPreferences.setMockInitialValues({'diary_page_template_v1': 'fourCut'});
      await pump(tester, _diary(photos: 1));
      expect(service.calls.single.$2, DiaryPageTemplate.notebook);

      service.calls.clear();
      SharedPreferences.setMockInitialValues({'diary_page_template_v1': 'fourCut'});
      await pump(tester, _diary(photos: 2));
      expect(service.calls.last, (false, DiaryPageTemplate.fourCut, '구름이'));
    });
  });

  group('M-5 공통 규칙', () {
    for (final (t, photos) in [
      (DiaryPageTemplate.notebook, 1),
      (DiaryPageTemplate.polaroid, 2),
      (DiaryPageTemplate.fourCut, 4),
    ]) {
      test('${t.name}: 3:4 판, 하단 "펫클로 만든 그림일기"는 공유 이미지에만', () async {
        final pages = layoutSingleDiary(_entry(photos: photos), template: t, petName: '구름이');
        Future<Uint8List> render({String? footer}) => renderBookPdf(
          BookLayout(pages),
          spec: BookSpec.a5,
          fonts: _fonts(),
          loadPhoto: (_) => null,
          pageNumbers: false,
          shareFooter: footer,
          canvas: kDiaryPageCanvas,
        );
        final view = await render();
        final share = await render(footer: kShareFooterText);
        for (final pdf in [view, share]) {
          final (w, h) = _mediaBox(pdf);
          expect(w / h, closeTo(3 / 4, 0.001));
        }
        // 공유 PDF에만 하단 표시 글자가 더 들어간다(같은 장, 글자 하나 더).
        expect(share.length, greaterThan(view.length));
      });
    }

    test('양식 장식·글씨 색에 빨강·주황·분홍 계열이 없다', () {
      (double, double) hueSat(PdfColor c) {
        final r = c.red, g = c.green, b = c.blue;
        final max = [r, g, b].reduce((a, b) => a > b ? a : b);
        final min = [r, g, b].reduce((a, b) => a < b ? a : b);
        final d = max - min;
        if (d == 0) return (0, 0);
        double h;
        if (max == r) {
          h = 60 * (((g - b) / d) % 6);
        } else if (max == g) {
          h = 60 * ((b - r) / d + 2);
        } else {
          h = 60 * ((r - g) / d + 4);
        }
        return (h < 0 ? h + 360 : h, max == 0 ? 0 : d / max);
      }

      for (final c in BookPalette.templateColors) {
        final (h, sat) = hueSat(c);
        final redOrange = (h <= 40 || h >= 340) && sat >= 0.3;
        final pink = h >= 290 && h < 340 && sat >= 0.2;
        expect(redOrange || pink, isFalse, reason: '#${c.toHex()} hue $h sat $sat');
      }
    });

    test('상표명을 쓰지 않는다(코드·문구 어디에도)', () {
      const banned = ['인생네컷', '포토이즘', '하루필름', '포토그레이', '포토매틱'];
      final files = [
        ...Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')),
        File('tool/diary_sample/make_sample_page.dart'),
      ];
      for (final f in files) {
        final text = f.readAsStringSync();
        for (final word in banned) {
          expect(text.contains(word), isFalse, reason: '${f.path}: $word');
        }
      }
    });

    test('견본 에셋(공책형)은 3:4 판으로 다시 만들었다', () {
      for (final path in ['assets/diary/sample_page.png', 'assets/diary/2.0x/sample_page.png']) {
        final image = img.decodePng(File(path).readAsBytesSync())!;
        expect(image.width / image.height, closeTo(3 / 4, 0.01), reason: path);
      }
    });
  });

  group('6차-2 P-0 손글씨 흔들림', () {
    test('같은 입력 → 같은 흔들림(씨앗 = 일기 id + 글자 순번), 범위 안', () {
      final seed = stableTextSeed('d1/grid');
      expect(stableTextSeed('d1/grid'), seed);
      expect(stableTextSeed('d2/grid'), isNot(seed));
      final distinct = <HandJitter>{};
      for (var i = 0; i < 200; i++) {
        final j = handJitter(seed, i);
        expect(handJitter(seed, i), j);
        expect(j.dxMm.abs(), lessThanOrEqualTo(0.8));
        expect(j.dyMm.abs(), lessThanOrEqualTo(0.8));
        expect(j.rotationDeg.abs(), lessThanOrEqualTo(4));
        expect((j.scale - 1).abs(), lessThanOrEqualTo(0.07 + 1e-12));
        distinct.add(j);
      }
      expect(distinct.length, greaterThan(190), reason: '글자마다 조금씩 다르게');
    });

    test('같은 일기 → 같은 그림(공유 PDF 두 번 그려도 같은 바이트)', () async {
      Future<Uint8List> render() => renderBookPdf(
        BookLayout(layoutSingleDiary(_entry(photos: 1), notebookLayout: NotebookLayout.sheet)),
        spec: BookSpec.a5,
        fonts: _fonts(),
        loadPhoto: (_) => null,
        pageNumbers: false,
        shareFooter: kShareFooterText,
        canvas: kDiaryPageCanvas,
      );
      final a = await render();
      final b = await render();
      // /ID와 생성 시각(/CreationDate — pdf 패키지가 DateTime.now()로 넣는다)은 그릴 때마다 달라질 수
      // 있어 빼고 비교한다(두 번 그리는 사이 초가 바뀌면 가끔 실패하던 원인).
      String strip(Uint8List pdf) => String.fromCharCodes(pdf)
          .replaceAll(RegExp(r'/ID\s*\[[^\]]*\]'), '')
          .replaceAll(RegExp(r'/(CreationDate|ModDate)\s*\([^)]*\)'), '');
      expect(strip(a), strip(b));
    });

    test('그림자는 투명도 20% 이하, 테이프는 반투명', () {
      expect(kTemplateShadowOpacity, lessThanOrEqualTo(0.2));
      expect(kTapeOpacity, lessThan(1));
    });
  });

  group('6차-2 P-1 공책형(공유·화면용)', () {
    List<BookPage> sheet(BookDiaryEntry e) => layoutSingleDiary(e, notebookLayout: NotebookLayout.sheet);

    test('원고지 8칸: 칸 = 내용 폭 ÷ 8, 줄 수는 남는 높이에 맞춰(사진 있으면 5줄 = 40자, 없으면 9줄)', () {
      final withPhoto = sheet(_entry(photos: 1)).first as NotebookSheetPage;
      const w = 168 - NotebookSheetMetrics.margin * 2;
      expect(withPhoto.grid.columns, 8);
      expect(withPhoto.grid.cellMm, closeTo(w / 8, 1e-9));
      expect(withPhoto.grid.rows, 5);
      final noPhoto = sheet(_entry()).first as NotebookSheetPage;
      expect(noPhoto.pictureBox, isNull);
      expect(noPhoto.grid.rows, 9);
      for (final page in [withPhoto, noPhoto]) {
        expect(page.grid.rect.bottom, lessThanOrEqualTo(kDiaryPageCanvas.heightMm - kDiaryPageCanvas.safeMm - 5));
      }
    });

    test('넘치면 "(이어서)" 장 — 원고지만, 8칸', () {
      final pages = sheet(_entry(photos: 1, text: '가' * 120));
      expect(pages.first, isA<NotebookSheetPage>());
      expect(pages.skip(1), everyElement(isA<NotebookSheetContinuationPage>()));
      final cont = pages[1] as NotebookSheetContinuationPage;
      expect(cont.grid.columns, 8);
      final total = [
        for (final p in pages) ...switch (p) {
          NotebookSheetPage(:final grid) || NotebookSheetContinuationPage(:final grid) =>
            grid.cells.expand((r) => r).where((c) => c.isNotEmpty),
          _ => const <String>[],
        },
      ];
      expect(total.join(), '가' * 120, reason: '한 칸 한 글자, 빠짐없이');
    });

    test('날짜: 인쇄체 "년·월·일·요일" 사이 손글씨 숫자·요일 글자', () {
      final page = sheet(_entry()).first as NotebookSheetPage;
      expect(page.dateParts.map((p) => p.text).join(), '2026년11월29일일요일');
      expect([for (final p in page.dateParts) if (p.handwritten) p.text], ['2026', '11', '29', '일']);
      expect(page.weatherMark, isNotNull, reason: '고른 날씨에 손으로 그린 동그라미');
      expect(page.weatherIcons, hasLength(5));
    });

    test('사진 1장: 흰 테두리 인화 사진 +1.2°, 위 두 모서리 테이프 / 2장 이상: 칸 나눔(기울기·테이프 없음)', () {
      final one = sheet(_entry(photos: 1)).first as NotebookSheetPage;
      expect(one.printRect, isNotNull);
      expect(one.printRotationDeg, 1.2);
      expect(one.tapes, hasLength(2));
      expect(one.tapes.every((t) => !t.striped), isTrue);
      expect(one.photos.single.rect.x, greaterThan(one.printRect!.x), reason: '흰 테두리 안쪽');
      final three = sheet(_entry(photos: 3)).first as NotebookSheetPage;
      expect(three.printRect, isNull);
      expect(three.tapes, isEmpty);
      expect(three.photos, hasLength(3));
    });

    test('책 PDF 배치는 그대로(12칸, 책 쪽 종류만)', () {
      final layout = (layoutBook(
        BookInput(
          petName: '구름이',
          title: '',
          periodStart: DateTime(2026, 11, 1),
          periodEnd: DateTime(2026, 11, 30),
          entries: [_entry(photos: 1), _entry(photos: 3)],
        ),
      ) as BookLayoutOk).layout;
      expect(layout.pages.whereType<NotebookSheetPage>(), isEmpty);
      for (final page in layout.pages.whereType<DiaryEntryPage>()) {
        expect(page.grid.columns, 12);
      }
      // 기본값(책 경로)은 지금과 같다.
      expect(layoutSingleDiary(_entry(photos: 1)).first, isA<DiaryEntryPage>());
    });
  });

  group('6차-2 P-3 네컷형 반짝이', () {
    test('제목 양옆 반짝이 4개(버터·흰색), 판 안전 영역 안', () {
      final page = layoutSingleDiary(_entry(photos: 4), template: DiaryPageTemplate.fourCut, petName: '구름이').single
          as FourCutPage;
      expect(page.sparkles, hasLength(4));
      expect(page.sparkles.where((s) => s.butter), hasLength(2));
      for (final sp in page.sparkles) {
        final left = sp.centerX < page.titleRect.centerX;
        expect(left || sp.centerX > page.titleRect.centerX, isTrue);
        expect(sp.centerX - sp.sizeMm / 2, greaterThanOrEqualTo(kDiaryPageCanvas.safeMm));
        expect(sp.centerX + sp.sizeMm / 2, lessThanOrEqualTo(kDiaryPageCanvas.widthMm - kDiaryPageCanvas.safeMm));
      }
    });
  });
}
