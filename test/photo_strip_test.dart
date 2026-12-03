// 그림일기 장 새 양식 "사진관"(코드 이름 photoStrip) — 셀프사진관 네컷 인화지(세로 띠 2줄).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:petcliniccheck/ads/app_open_ad_suppression.dart';
import 'package:petcliniccheck/diary/models/diary.dart';
import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/diary_book_pdf_service.dart';
import 'package:petcliniccheck/diary_book/diary_book_source.dart';
import 'package:petcliniccheck/diary_book/diary_page_image_service.dart';
import 'package:petcliniccheck/diary_book/diary_page_template_prefs.dart';
import 'package:petcliniccheck/diary_book/page_templates.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';
import 'package:petcliniccheck/diary_book/screens/diary_page_screen.dart';
import 'package:petcliniccheck/models/pet.dart';
import 'package:petcliniccheck/providers/auth_provider.dart';
import 'package:petcliniccheck/providers/effective_pets_provider.dart';

BookRenderFonts _fonts() => BookRenderFonts(
  handwriting: File('assets/fonts/nanum_pen_script/NanumPenScript-Regular.ttf').readAsBytesSync(),
  label: File('assets/fonts/IBMPlexSansKR-Regular.ttf').readAsBytesSync(),
);

BookDiaryEntry _entry({
  String id = 'd1',
  int photos = 4,
  String text = '오늘은 공원에서 낙엽을 밟았다.',
  List<String> activities = const ['산책', '간식'],
  BookWeather? weather = BookWeather.sunny,
}) => BookDiaryEntry(
  id: id,
  date: DateTime(2026, 12, 3),
  weather: weather,
  activities: activities,
  text: text,
  photos: [for (var i = 0; i < photos; i++) BookPhoto(id: 'p$i', widthPx: 1600, heightPx: 1200)],
);

PhotoStripPage _strip(BookDiaryEntry e, {String petName = '구름이'}) =>
    layoutSingleDiary(e, template: DiaryPageTemplate.photoStrip, petName: petName, notebookLayout: NotebookLayout.sheet)
        .single as PhotoStripPage;

/// 판 좌표 점을 인화지 기울이기 전(인화지 기준) 좌표로.
(double, double) _unrotate(PhotoStripPage p, double x, double y) =>
    rotatePoint(x, y, -p.rotationDeg, p.paper.centerX, p.paper.centerY);

bool _inside(MmRect inner, MmRect outer, {double eps = 1e-9}) =>
    inner.x >= outer.x - eps && inner.y >= outer.y - eps && inner.right <= outer.right + eps && inner.bottom <= outer.bottom + eps;

String _strip0(Uint8List pdf) => String.fromCharCodes(pdf)
    .replaceAll(RegExp(r'/ID\s*\[[^\]]*\]'), '')
    .replaceAll(RegExp(r'/(CreationDate|ModDate)\s*\([^)]*\)'), '');

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

Diary _diary({int photos = 2}) => Diary(
  id: 'd1',
  date: DateTime(2026, 12, 3),
  petIds: const ['account:p1'],
  weather: DiaryWeather.sunny,
  activities: const [DiaryActivity.walk],
  text: '오늘은 공원에서 낙엽을 밟았다.',
  photos: [
    for (var i = 0; i < photos; i++) DiaryPhoto(path: 'https://example.com/p$i.jpg', width: 1600, height: 1200, order: i),
  ],
  createdAt: DateTime(2026, 12, 3, 20),
  updatedAt: DateTime(2026, 12, 3, 20),
);

void main() {
  group('P-1 양식 추가', () {
    test('사진 2장 이상에서만 — 0·1장이면 공책형으로 배치', () {
      expect(diaryPageTemplateMinPhotos(DiaryPageTemplate.photoStrip), 2);
      for (final n in [0, 1]) {
        expect(diaryPageTemplateAvailable(DiaryPageTemplate.photoStrip, n), isFalse);
        final pages =
            layoutSingleDiary(_entry(photos: n), template: DiaryPageTemplate.photoStrip, notebookLayout: NotebookLayout.sheet);
        expect(pages.first, isA<NotebookSheetPage>(), reason: '$n장');
      }
      for (final n in [2, 3, 4, 5]) {
        expect(_strip(_entry(photos: n)), isA<PhotoStripPage>());
      }
      expect(diaryPageTemplateUnavailableNotice(DiaryPageTemplate.photoStrip), '사진이 2장 이상 있을 때 쓸 수 있어요');
    });

    test('화면 이름 "사진관", 칩 순서 사진관 / 네컷 / 사진카드 / 공책', () {
      expect(diaryPageTemplateLabel(DiaryPageTemplate.photoStrip), '사진관');
      expect([for (final t in kDiaryPageTemplateChipOrder) diaryPageTemplateLabel(t)], ['사진관', '네컷', '사진카드', '공책']);
      expect(kDiaryPageTemplateChipOrder.toSet(), DiaryPageTemplate.values.toSet());
    });

    test('기본 양식: 저장값 없음 → 사진관(2장 이상), 저장값 있음 → 그 값, 못 쓰면 공책형', () {
      expect(kDefaultDiaryPageTemplate, DiaryPageTemplate.photoStrip);
      expect(initialDiaryPageTemplate(null, 2), DiaryPageTemplate.photoStrip);
      expect(initialDiaryPageTemplate(null, 5), DiaryPageTemplate.photoStrip);
      expect(initialDiaryPageTemplate(null, 1), DiaryPageTemplate.notebook);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.notebook, 4), DiaryPageTemplate.notebook);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.polaroid, 4), DiaryPageTemplate.polaroid);
      expect(initialDiaryPageTemplate(DiaryPageTemplate.photoStrip, 1), DiaryPageTemplate.notebook);
    });
  });

  group('P-2 배치', () {
    test('인화지: 판의 74% × 86%, 가로 가운데, 2.5° 기울임, 기울여도 판 안·하단 표시 띠보다 위', () {
      final p = _strip(_entry());
      const c = kDiaryPageCanvas;
      expect(p.paper.width / c.widthMm, closeTo(800 / 1080, 1e-9));
      expect(p.paper.height / c.heightMm, closeTo(1240 / 1440, 1e-9));
      expect(p.paper.centerX, closeTo(c.widthMm / 2, 1e-9));
      expect((p.paper.centerY - c.heightMm / 2).abs(), lessThanOrEqualTo(3));
      expect(p.rotationDeg.abs(), closeTo(2.5, 1e-9));
      final b = rotatedBounds(p.paper, p.rotationDeg, p.paper.centerX, p.paper.centerY);
      expect(_inside(b, MmRect(0, 0, c.widthMm, c.heightMm)), isTrue);
      // 공유 이미지 맨 아래 한 줄("펫클로 만든 그림일기") 자리 — 판 안전 영역 안 맨 아래 5mm.
      expect(b.bottom, lessThan(c.heightMm - c.safeMm - 1));
    });

    test('세로 띠 2줄, 가운데 자르는 점선, 컷은 가로 10:7·띠 안 좌우 여백 같음·간격 일정', () {
      final p = _strip(_entry());
      expect(p.lanes, hasLength(2));
      expect(p.cutLineX, closeTo(p.paper.centerX, 1e-9));
      expect(p.cutLineTop, greaterThan(p.paper.y));
      expect(p.cutLineBottom, lessThan(p.paper.bottom));
      for (final lane in p.lanes) {
        expect(lane.rect.width, closeTo(p.paper.width / 2, 1e-9));
        expect(lane.cuts, hasLength(4));
        for (final cut in lane.cuts) {
          expect(cut.rect.width / cut.rect.height, closeTo(10 / 7, 1e-9));
          expect(cut.rect.x - lane.rect.x, closeTo(lane.rect.right - cut.rect.right, 1e-9));
          expect(_inside(cut.rect, lane.rect), isTrue);
        }
        final gaps = [for (var i = 1; i < 4; i++) lane.cuts[i].rect.y - lane.cuts[i - 1].rect.bottom];
        for (final g in gaps) {
          expect(g, closeTo(gaps.first, 1e-9));
        }
        // 제목·날짜는 컷 아래, 인화지 안.
        expect(lane.titleRect.y, greaterThan(lane.cuts.last.rect.bottom));
        expect(lane.dateRect.y, greaterThanOrEqualTo(lane.titleRect.bottom));
        expect(lane.dateRect.bottom, lessThan(p.paper.bottom));
      }
    });

    test('두 띠는 같은 내용 — 오른쪽 띠 = 왼쪽 띠를 띠 폭만큼 옮긴 것(낙서·카드 포함)', () {
      for (final n in [2, 3, 4]) {
        final p = _strip(_entry(photos: n));
        final dx = p.paper.width / 2;
        final (l, r) = (p.lanes[0], p.lanes[1]);
        expect(r.titleRect.x - l.titleRect.x, closeTo(dx, 1e-9));
        expect(r.dateRect.x - l.dateRect.x, closeTo(dx, 1e-9));
        for (var i = 0; i < 4; i++) {
          final (a, b) = (l.cuts[i], r.cuts[i]);
          expect(b.rect.x - a.rect.x, closeTo(dx, 1e-9));
          expect(b.rect.y, a.rect.y);
          expect(b.tone, a.tone);
          expect(b.photo?.photo.id, a.photo?.photo.id);
          expect(b.dateCard == null, a.dateCard == null);
          expect(b.textCard?.lines, a.textCard?.lines);
          expect(b.doodles.length, a.doodles.length);
          for (var k = 0; k < a.doodles.length; k++) {
            expect(b.doodles[k].centerX - a.doodles[k].centerX, closeTo(dx, 1e-9));
            expect(b.doodles[k].centerY, a.doodles[k].centerY);
            expect(b.doodles[k].kind, a.doodles[k].kind);
            expect(b.doodles[k].tone, a.doodles[k].tone);
            expect(b.doodles[k].sizeMm, a.doodles[k].sizeMm);
          }
        }
      }
    });

    test('사진 4장·5장: 앞 4장이 순서대로', () {
      for (final n in [4, 5]) {
        final cuts = _strip(_entry(photos: n)).lanes.first.cuts;
        expect([for (final c in cuts) c.photo?.photo.id], ['p0', 'p1', 'p2', 'p3']);
        expect(cuts.every((c) => c.dateCard == null && c.textCard == null), isTrue);
      }
    });

    test('사진 3장: 넷째 컷 = 크림 날짜 카드(+날씨)', () {
      final cuts = _strip(_entry(photos: 3)).lanes.first.cuts;
      expect([for (final c in cuts.take(3)) c.photo?.photo.id], ['p0', 'p1', 'p2']);
      final date = cuts[3].dateCard!;
      expect(cuts[3].photo, isNull);
      expect(cuts[3].tone, StripTone.cream);
      expect(date.year, '2026');
      expect(date.date, '12.03');
      expect(date.weatherIcon!.weather, BookWeather.sunny);
      final icon = date.weatherIcon!;
      expect(icon.centerX, inInclusiveRange(cuts[3].rect.x, cuts[3].rect.right));
      expect(icon.centerY, inInclusiveRange(cuts[3].rect.y, cuts[3].rect.bottom));
    });

    test('사진 2장: 셋째 컷 = 크림 글 카드(최대 2줄, 넘치면 "…", 글이 없으면 활동 라벨), 넷째 = 날짜 카드', () {
      final short = _strip(_entry(photos: 2)).lanes.first.cuts;
      expect([for (final c in short.take(2)) c.photo?.photo.id], ['p0', 'p1']);
      expect(short[2].textCard!.lines, isNotEmpty);
      expect(short[2].tone, StripTone.cream);
      expect(short[3].dateCard, isNotNull);

      final long = _strip(_entry(photos: 2, text: '바스락 소리가 좋아서 계속 뛰었다. ' * 10));
      final lines = long.lanes.first.cuts[2].textCard!.lines;
      expect(lines, hasLength(2));
      expect(lines.last, endsWith(kTextEllipsis));
      expect(long.truncated, isTrue);
      expect(long.textTruncated, isTrue);

      final noText = _strip(_entry(photos: 2, text: ''));
      expect(noText.lanes.first.cuts[2].textCard!.lines.join(), contains('산책'));
      expect(noText.truncated, isFalse);
    });

    test('컷 바탕 톤은 버터·연파랑·크림·연초록, 카드는 크림', () {
      final cuts = _strip(_entry()).lanes.first.cuts;
      expect([for (final c in cuts) c.tone], [StripTone.butter, StripTone.blue, StripTone.cream, StripTone.mint]);
    });

    test('제목 "{이름}의 {첫 활동} 네컷" 1줄 — 길면 "…" + 잘림 표시, 아래 날짜 "2026.12.03"', () {
      final p = _strip(_entry());
      expect(p.title, '구름이의 산책 네컷');
      expect(p.truncated, isFalse);
      expect(p.dateText, '2026.12.03');
      expect(_strip(_entry(activities: const [])).title, '구름이의 하루 네컷');
      expect(_strip(_entry(), petName: '').title, '오늘의 산책 네컷');

      final long = _strip(_entry(), petName: '아주아주길고긴이름의강아지');
      expect(long.title, endsWith(kTextEllipsis));
      expect(handTextEm(long.title) * long.titleEmMm, lessThanOrEqualTo(long.lanes.first.titleRect.width + 1e-9));
      expect(long.truncated, isTrue);
    });

    test('띠 안에 "펫클"·"petcli" 없음(브랜드는 공유 이미지 맨 아래 한 줄만)', () {
      for (final n in [2, 3, 4]) {
        final p = _strip(_entry(photos: n));
        final texts = [
          p.title,
          p.dateText,
          for (final c in p.lanes.first.cuts) ...[...?c.textCard?.lines, c.dateCard?.year ?? '', c.dateCard?.date ?? ''],
        ].join('\n').toLowerCase();
        expect(texts, isNot(contains('펫클')));
        expect(texts, isNot(contains('petcli')));
      }
    });

    test('마스킹테이프: 인화지 위 가운데, 위 여백에만(사진을 가리지 않음)', () {
      final p = _strip(_entry());
      final t = p.tape;
      expect(t.striped, isFalse);
      final (cx, cy) = _unrotate(p, t.centerX, t.centerY);
      expect(cx, closeTo(p.paper.centerX, 1e-6));
      expect(cy, closeTo(p.paper.y, 1.5));
      // 테이프 네 모서리(인화지 기준)의 아래 끝 < 첫 컷 위.
      final a = (t.rotationDeg - p.rotationDeg) * math.pi / 180;
      var bottom = -double.infinity;
      for (final (dx, dy) in [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
        final x = dx * t.length / 2, y = dy * t.width / 2;
        bottom = math.max(bottom, cy + x * math.sin(a) + y * math.cos(a));
      }
      expect(bottom, lessThan(p.lanes.first.cuts.first.rect.y));
    });

    test('낙서: 컷마다 1~2개, 컷 모서리 18% 안, 색은 네이비·진한 버터·연파랑, 같은 일기 → 같은 낙서', () {
      final p = _strip(_entry());
      final again = _strip(_entry());
      final other = _strip(_entry(id: 'another-diary'));
      var differs = false;
      for (final (laneIndex, lane) in p.lanes.indexed) {
        for (final (i, cut) in lane.cuts.indexed) {
          expect(cut.doodles.length, inInclusiveRange(1, 2));
          final r = cut.rect;
          final fw = r.width * PhotoStripMetrics.doodleCornerFraction;
          final fh = r.height * PhotoStripMetrics.doodleCornerFraction;
          final corners = [
            MmRect(r.x, r.y, fw, fh),
            MmRect(r.right - fw, r.y, fw, fh),
            MmRect(r.x, r.bottom - fh, fw, fh),
            MmRect(r.right - fw, r.bottom - fh, fw, fh),
          ];
          final corner = corners.firstWhere((c) => _inside(cut.doodles.first.bounds, c, eps: 1e-6));
          for (final d in cut.doodles) {
            expect(_inside(d.bounds, corner, eps: 1e-6), isTrue, reason: 'cut $i');
            expect(DoodleTone.values, contains(d.tone));
          }
          final same = again.lanes[laneIndex].cuts[i].doodles;
          for (final (k, d) in cut.doodles.indexed) {
            expect(same[k].centerX, d.centerX);
            expect(same[k].centerY, d.centerY);
            expect(same[k].kind, d.kind);
            expect(same[k].rotationDeg, d.rotationDeg);
          }
          final o = other.lanes[laneIndex].cuts[i].doodles;
          if (o.length != cut.doodles.length || o.first.centerX != cut.doodles.first.centerX || o.first.kind != cut.doodles.first.kind) {
            differs = true;
          }
        }
      }
      expect(differs, isTrue, reason: '씨앗값은 일기 id에 따라 달라진다');
    });

    test('낙서 씨앗값은 컷 번호마다 다르다(모두 같은 모서리·같은 크기가 아님)', () {
      final ds = [
        for (var i = 0; i < 40; i++) photoStripDoodles('d$i', i % 4, const MmRect(0, 0, 55, 38.5)).first,
      ];
      expect(ds.map((d) => d.kind).toSet(), hasLength(2));
      expect(ds.map((d) => d.tone).toSet(), hasLength(3));
      expect(ds.map((d) => (d.centerX < 27.5, d.centerY < 19)).toSet(), hasLength(4));
    });
  });

  group('P-3 렌더러·캐시', () {
    test('색: 새 토큰이 templateColors 안(빨강·주황·분홍 검사는 그 목록 전체에), 그림자 ≤ 20%', () {
      for (final c in [
        BookPalette.stripPaper,
        BookPalette.stripButter,
        BookPalette.stripBlue,
        BookPalette.stripMint,
        BookPalette.cutLine,
        BookPalette.butterDeep,
      ]) {
        expect(BookPalette.templateColors, contains(c));
      }
      expect(BookPalette.stripPaper.toHex().toUpperCase(), contains('F3EEE4'));
      expect(kTemplateShadowOpacity, lessThanOrEqualTo(0.2));
    });

    test('렌더러 버전을 올렸다(10 이상)', () {
      expect(kBookRendererVersion, greaterThanOrEqualTo(10));
    });

    test('캐시 키: 양식 이름 + 이름(사진관 제목에 쓰므로)', () {
      final e = _entry();
      final strip = diaryPageCacheKey(e, BookSpec.a5, share: false, template: DiaryPageTemplate.photoStrip, petName: '구름이');
      expect(strip, isNot(diaryPageCacheKey(e, BookSpec.a5, share: false, template: DiaryPageTemplate.fourCut, petName: '구름이')));
      expect(strip, isNot(diaryPageCacheKey(e, BookSpec.a5, share: false, template: DiaryPageTemplate.photoStrip, petName: '초코')));
      expect(diaryPageTemplateUsesPetName(DiaryPageTemplate.photoStrip), isTrue);
      expect(diaryPageTemplateUsesPetName(DiaryPageTemplate.notebook), isFalse);
    });

    test('쓰이는 사진 id는 한 번씩(두 띠가 같은 사진)', () {
      expect(bookLayoutPhotoIds([_strip(_entry(photos: 5))]), ['p0', 'p1', 'p2', 'p3']);
      expect(bookLayoutPhotoIds([_strip(_entry(photos: 2))]), ['p0', 'p1']);
    });

    Future<Uint8List> render(BookDiaryEntry e, {String? footer, Uint8List? Function(String)? photo}) => renderBookPdf(
      BookLayout(layoutSingleDiary(e, template: DiaryPageTemplate.photoStrip, petName: '구름이')),
      spec: BookSpec.a5,
      fonts: _fonts(),
      loadPhoto: photo ?? (_) => null,
      pageNumbers: false,
      shareFooter: footer,
      canvas: kDiaryPageCanvas,
    );

    test('3:4 판으로 그리고, 같은 일기 두 번 → 같은 그림(낙서·흔들림 씨앗값 고정)', () async {
      for (final n in [2, 3, 4]) {
        final a = await render(_entry(photos: n));
        final b = await render(_entry(photos: n));
        expect(_strip0(a), _strip0(b), reason: '$n장');
        final m = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]').firstMatch(String.fromCharCodes(a))!;
        expect(double.parse(m.group(1)!) / double.parse(m.group(2)!), closeTo(3 / 4, 0.001));
      }
    });

    test('공유 이미지에만 하단 한 줄 — 화면 보기보다 글자 하나 더', () async {
      final view = await render(_entry());
      final share = await render(_entry(), footer: kShareFooterText);
      expect(share.length, greaterThan(view.length));
    });

    test('두 띠가 같은 사진을 써도 PDF에는 사진을 한 번만 넣는다', () async {
      final png = Uint8List.fromList(img.encodePng(img.Image(width: 40, height: 28)));
      final pdf = String.fromCharCodes(await render(_entry(photos: 4), photo: (_) => png));
      // 이미지 객체 = 사진 + 알파 마스크(SMask). 사진은 4장 × 띠 2줄이지만 4개만.
      final images = RegExp(r'/Subtype\s*/Image').allMatches(pdf).length - RegExp(r'/SMask').allMatches(pdf).length;
      expect(images, 4);
    });
  });

  group('화면', () {
    late Directory dir;
    late _FakePageService service;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('strip');
      service = _FakePageService(dir);
    });
    tearDown(() => dir.delete(recursive: true));

    Future<void> pump(WidgetTester tester, Diary diary, {String petName = '구름이'}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
            diaryPageImageServiceProvider.overrideWithValue(service),
            adSuppressionProvider.overrideWithValue(AppOpenAdSuppression()),
            diaryPageSharerProvider.overrideWithValue((files) async {}),
            effectivePetsProvider.overrideWith(
              (ref) async => [Pet(id: 'account:p1', name: petName, species: PetSpecies.dog)],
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

    testWidgets('저장값 없음 + 사진 2장 → 사진관(이름은 제목용), 칩은 사진관·네컷·사진카드·공책 순서', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, _diary());
      expect(service.calls, [(false, DiaryPageTemplate.photoStrip, '구름이')]);
      final xs = [
        for (final t in kDiaryPageTemplateChipOrder)
          tester.getCenter(find.byKey(ValueKey('diary_page_template_${t.name}'))).dx,
      ];
      expect(xs, [...xs]..sort());
      // 기본값으로 보여 준 것만으로는 저장하지 않는다(고른 적 없음).
      expect((await SharedPreferences.getInstance()).getString('diary_page_template_v1'), isNull);
    });

    testWidgets('저장값이 있으면 그 값(공책) — 사진관을 고르면 기억', (tester) async {
      SharedPreferences.setMockInitialValues({'diary_page_template_v1': 'notebook'});
      await pump(tester, _diary());
      expect(service.calls.single.$2, DiaryPageTemplate.notebook);
      await tap(tester, DiaryPageTemplate.photoStrip);
      expect(service.calls.last, (false, DiaryPageTemplate.photoStrip, '구름이'));
      expect((await SharedPreferences.getInstance()).getString('diary_page_template_v1'), 'photoStrip');
    });

    testWidgets('사진 1장: 사진관 칩은 회색, 누르면 "사진이 2장 이상 있을 때 쓸 수 있어요"', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, _diary(photos: 1));
      expect(service.calls.single.$2, DiaryPageTemplate.notebook);
      await tap(tester, DiaryPageTemplate.photoStrip);
      expect(find.text('사진이 2장 이상 있을 때 쓸 수 있어요'), findsOneWidget);
      expect(service.calls.map((c) => c.$2), isNot(contains(DiaryPageTemplate.photoStrip)));
    });

    testWidgets('제목이 길면 사진관을 볼 때만 "글이 길어서 앞부분만 들어가요"', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pump(tester, _diary(), petName: '아주아주길고긴이름의강아지');
      expect(service.calls.last.$2, DiaryPageTemplate.photoStrip);
      expect(find.text(kDiaryPageTruncatedNotice), findsOneWidget);
      await tap(tester, DiaryPageTemplate.notebook);
      expect(find.text(kDiaryPageTruncatedNotice), findsNothing);
    });
  });
}
