import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../book_input.dart';
import '../book_layout.dart';
import '../book_spec.dart';
import '../page_templates.dart';
import '../seeded.dart';

export '../seeded.dart' show seededUnit, stableTextSeed;

/// [BookLayout] → PDF. 배치는 레이아웃 엔진이 정한 mm 좌표를 그대로 옮겨
/// 그리기만 한다(미리보기와 나중의 인쇄용 파일이 같은 렌더러를 쓴다).
/// Flutter에 의존하지 않아 백그라운드 isolate와 단위 테스트에서 그대로 돈다.
///
/// 선·테두리·원고지·날씨 아이콘은 벡터 도형으로 직접 그리고, 이모지 글꼴은
/// 쓰지 않는다. 사진은 쪽을 그릴 때마다 [BookPhotoLoader]로 하나씩 읽는다.
class BookRenderFonts {
  /// 손글씨(나눔손글씨 펜) — 날짜·오늘 한 일·원고지·제목.
  final Uint8List handwriting;

  /// 인쇄된 칸 제목(IBM Plex Sans KR).
  final Uint8List label;

  const BookRenderFonts({required this.handwriting, required this.label});
}

/// 사진 id → JPEG/PNG 바이트. 못 읽으면 null(그 칸은 빈 회색 칸으로 둔다).
typedef BookPhotoLoader = Uint8List? Function(String photoId);

/// 쪽을 하나 그릴 때마다 (그린 쪽 수, 전체 쪽 수)로 불린다.
typedef BookRenderProgress = void Function(int done, int total);

class BookPalette {
  static const navy = PdfColor.fromInt(0xFF1B4D8C);
  static const navyLight = PdfColor.fromInt(0xFF8FA8CC);
  static const cream = PdfColor.fromInt(0xFFFFF8EC);
  static const creamFrame = PdfColor.fromInt(0xFFFFF4E0);
  static const paperDot = PdfColor.fromInt(0xFFF3E6CF);
  static const ink = PdfColor.fromInt(0xFF3A3A3A);
  static const muted = PdfColor.fromInt(0xFF8A8A8A);
  static const placeholder = PdfColor.fromInt(0xFFE8E2D6);
  static const sun = PdfColor.fromInt(0xFFF2B33D);
  static const cloud = PdfColor.fromInt(0xFFB9C7DA);
  static const snow = PdfColor.fromInt(0xFF3D7CC9);

  /// 공유 이미지 하단 표시 글자 — 앱의 textSecondary(#4A5562)를 크림 종이
  /// (#FFF8EC) 위에 60% 투명도로 얹은 색(미리 섞어 둠 — 작고 옅게).
  static const shareFooter = PdfColor.fromInt(0xFF929699);

  /// 3:4 판에서 공책형 쪽 바깥 바탕(크림 계열, 쪽보다 아주 조금 진하게)과
  /// 쪽 둘레의 아주 옅은 테두리(그림자 없음) — 6차 M-1.
  static const canvasPaper = creamFrame;
  static const pageEdge = PdfColor.fromInt(0xFFE9DDC6);

  // ── 일기 한 장 양식(6차·6차-2) — 빨강·주황·분홍 없이 네이비·버터·크림·모래·파랑 ──

  /// 흰 인화지·카드·스티커 테두리와 그 아주 옅은 둘레선.
  static const polaroidWhite = PdfColor.fromInt(0xFFFFFFFC);
  static const polaroidEdge = PdfColor.fromInt(0xFFE6DCCB);

  /// 마스킹테이프 — 버터색(반투명으로 얹는다)과 찢은 끝 둘레.
  static const tape = PdfColor.fromInt(0xFFFFE89A);
  static const tapeEdge = PdfColor.fromInt(0xFFF0D98A);

  /// 앱 토큰 butter / onNavyCaption (네컷형 제목·작은 글자).
  static const butter = PdfColor.fromInt(0xFFFFE58A);
  static const onNavyCaption = PdfColor.fromInt(0xFFD6E2F3);

  /// 손글씨 색 — 공책 글씨는 연필색, 사진 아래 캡션은 마커색(6차-2 P-0).
  static const pencil = PdfColor.fromInt(0xFF4A4A4E);
  static const marker = PdfColor.fromInt(0xFF23395B);

  /// 원고지 칸선(연한 파랑)·칸 안 십자 점선·모눈.
  static const gridBlue = PdfColor.fromInt(0xFF96AFD4);
  static const crossDot = PdfColor.fromInt(0xFFDEE6F2);

  /// 스티커 — 모래(발자국)·연파랑(구름·줄무늬 테이프).
  static const stickerSand = PdfColor.fromInt(0xFFD9C8A8);
  static const stickerBlue = PdfColor.fromInt(0xFFA0BEE4);

  /// 고무도장 잉크(네이비 계열).
  static const stampInk = PdfColor.fromInt(0xFF3D63A0);

  /// 아주 옅은 그림자(이 양식들 안에서만, 투명도 [kTemplateShadowOpacity] 이하로 얹는다).
  static const shadow = PdfColor.fromInt(0xFF3A3A3A);

  // ── 사진관형(photoStrip) ──

  /// 판 바탕 — 따뜻한 회백색 종이(견본 #F3EEE4).
  static const stripPaper = PdfColor.fromInt(0xFFF3EEE4);

  /// 컷 바탕 톤 — 연한 버터·연파랑·크림·연초록(사진을 못 읽었을 때 보인다).
  static const stripButter = PdfColor.fromInt(0xFFFFF3C4);
  static const stripBlue = PdfColor.fromInt(0xFFE1ECF8);
  static const stripMint = PdfColor.fromInt(0xFFE4EFDF);

  /// 가운데 자르는 점선(아주 옅은 회색).
  static const cutLine = PdfColor.fromInt(0xFFD6D6D3);

  /// 낙서 진한 버터(하트·반짝이).
  static const butterDeep = PdfColor.fromInt(0xFFDDB23F);

  /// 양식 장식·글씨에 쓰는 색 전부(테스트가 빨강·주황·분홍 계열이 없는지 확인한다).
  static const templateColors = [
    navy,
    navyLight,
    cream,
    creamFrame,
    polaroidWhite,
    polaroidEdge,
    tape,
    tapeEdge,
    butter,
    onNavyCaption,
    pencil,
    marker,
    gridBlue,
    crossDot,
    stickerSand,
    stickerBlue,
    stampInk,
    shadow,
    cloud,
    snow,
    ink,
    muted,
    placeholder,
    shareFooter,
    stripPaper,
    stripButter,
    stripBlue,
    stripMint,
    cutLine,
    butterDeep,
  ];
}

/// 양식 안 그림자 투명도 상한(6차-2 P-0: 20% 이하).
const double kTemplateShadowOpacity = 0.16;

/// 테이프 투명도(반투명 느낌).
const double kTapeOpacity = 0.82;

// ── 손글씨 흔들림(6차-2 P-0) ───────────────────────────────────────────────

/// 글자 하나의 흔들림 — 위치(mm)·기울기(도, 시계 방향 +)·크기 배율.
class HandJitter {
  final double dxMm;
  final double dyMm;
  final double rotationDeg;
  final double scale;

  const HandJitter(this.dxMm, this.dyMm, this.rotationDeg, this.scale);

  @override
  bool operator ==(Object other) =>
      other is HandJitter && other.dxMm == dxMm && other.dyMm == dyMm && other.rotationDeg == rotationDeg && other.scale == scale;

  @override
  int get hashCode => Object.hash(dxMm, dyMm, rotationDeg, scale);
}

const double kHandJitterOffsetMm = 0.8;
const double kHandJitterRotationDeg = 4;
const double kHandJitterScale = 0.07;

/// [seed](일기 id + 글 자리)의 [index]번째 글자 흔들림 — 위치 ±0.8mm, 기울기 ±4°,
/// 크기 ±7%. 같은 일기는 항상 같은 그림이 된다(캐시 해시 그대로 유효).
HandJitter handJitter(int seed, int index) => HandJitter(
      (seededUnit(seed, index, 1) * 2 - 1) * kHandJitterOffsetMm,
      (seededUnit(seed, index, 2) * 2 - 1) * kHandJitterOffsetMm,
      (seededUnit(seed, index, 3) * 2 - 1) * kHandJitterRotationDeg,
      1 + (seededUnit(seed, index, 4) * 2 - 1) * kHandJitterScale,
    );

const double _mm = PdfPageFormat.mm;

/// 렌더러 버전 — 그리는 방식이 바뀌면 올려서 캐시된 미리보기를 무효화한다.
/// 9: 인쇄용 출력(도련·무선 표지 펼침면) 추가(9차).
/// 10: 사진관형(photoStrip) 양식 추가.
const int kBookRendererVersion = 10;

/// 무선 표지 책등이 이 폭(mm)보다 좁으면 책등에 글자를 넣지 않는다.
const double kSpineTextMinMm = 6;

/// 공유 이미지 하단 표시 글자 크기(pt) — 쪽 안쪽 하단 여백(원고지 아래, 안전
/// 영역 안, 쪽 번호 자리)에 작게.
const double kShareFooterFontPt = 7.5;

/// 공유 이미지에만 넣는 하단 표시.
const String kShareFooterText = '펫클로 만든 그림일기';

Future<Uint8List> renderBookPdf(
  BookLayout layout, {
  required BookSpec spec,
  required BookRenderFonts fonts,
  required BookPhotoLoader loadPhoto,
  BookRenderProgress? onProgress,
  bool pageNumbers = true,
  String? shareFooter,
  DiaryPageCanvas? canvas,
  double printBleedMm = 0,
}) async {
  final hand = pw.Font.ttf(ByteData.sublistView(fonts.handwriting));
  final label = pw.Font.ttf(ByteData.sublistView(fonts.label));
  final r = _Renderer(
    spec: spec,
    hand: hand,
    label: label,
    loadPhoto: loadPhoto,
    pageNumbers: pageNumbers,
    shareFooter: shareFooter,
  );
  final doc = pw.Document(title: layout.pages.whereType<CoverPage>().firstOrNull?.title, creator: 'Petcli');
  // [canvas]가 있으면(일기 한 장 보기·공유, 6차 M-1) 모든 쪽을 3:4 판 크기로
  // 만든다 — 공책형 쪽은 판 가운데에 앉히고, 폴라로이드형·네컷형은 판 좌표 그대로.
  // [printBleedMm] > 0이면 인쇄용(9차): 쪽 크기에 도련을 더하고(A5 → 154×216mm), 완성 크기로
  // 그린 쪽을 도련만큼 안쪽에 앉힌 뒤 배경색을 도련까지 채운다 — 배치는 다시 계산하지 않는다.
  final bleed = canvas == null ? printBleedMm : 0.0;
  final format = canvas == null
      ? PdfPageFormat((spec.widthMm + bleed * 2) * _mm, (spec.heightMm + bleed * 2) * _mm, marginAll: 0)
      : PdfPageFormat(canvas.widthMm * _mm, canvas.heightMm * _mm, marginAll: 0);
  final total = layout.pages.length;
  for (final page in layout.pages) {
    doc.addPage(
      pw.Page(
        pageFormat: canvas == null && isTemplatePage(page)
            ? PdfPageFormat(kDiaryPageCanvas.widthMm * _mm, kDiaryPageCanvas.heightMm * _mm, marginAll: 0)
            : format,
        margin: pw.EdgeInsets.zero,
        // 실제 배치·그리기는 save() 때 쪽 순서대로 일어난다 — 진행 표시와
        // 사진 읽기를 여기서 해 사진을 한 번에 다 들고 있지 않게 한다.
        build: (context) {
          final widget = bleed > 0 && !isTemplatePage(page) ? r.withBleed(page, bleed) : r.onCanvas(page, canvas);
          onProgress?.call(page.pageNumber, total);
          return widget;
        },
      ),
    );
  }
  return doc.save();
}

/// 무선 표지 펼침면 치수(mm) — 폭 = 도련 + 뒤표지 + 책등 + 앞표지 + 도련, 높이 = 도련 포함.
({double widthMm, double heightMm, double spineX, double frontX}) coverSpreadGeometry(
  BookSpec spec, {
  required double bleedMm,
  required double spineMm,
}) {
  final spineX = bleedMm + spec.widthMm;
  return (
    widthMm: bleedMm * 2 + spec.widthMm * 2 + spineMm,
    heightMm: spec.heightMm + bleedMm * 2,
    spineX: spineX,
    frontX: spineX + spineMm,
  );
}

/// 무선 표지 펼침면 PDF 한 장(9차 N-1).
Future<Uint8List> renderBookCoverSpreadPdf(
  CoverPage cover, {
  required BookSpec spec,
  required BookRenderFonts fonts,
  required BookPhotoLoader loadPhoto,
  required double spineMm,
}) async {
  final r = _Renderer(
    spec: spec,
    hand: pw.Font.ttf(ByteData.sublistView(fonts.handwriting)),
    label: pw.Font.ttf(ByteData.sublistView(fonts.label)),
    loadPhoto: loadPhoto,
    pageNumbers: false,
  );
  final g = coverSpreadGeometry(spec, bleedMm: spec.bleedMm, spineMm: spineMm);
  final doc = pw.Document(title: cover.title, creator: 'Petcli');
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat(g.widthMm * _mm, g.heightMm * _mm, marginAll: 0),
      margin: pw.EdgeInsets.zero,
      build: (context) => r.coverSpread(cover, bleedMm: spec.bleedMm, spineMm: spineMm),
    ),
  );
  return doc.save();
}

/// 처음부터 3:4 판 좌표로 배치되는 양식 쪽(폴라로이드형·네컷형).
bool isTemplatePage(BookPage page) =>
    page is PolaroidPage ||
    page is FourCutPage ||
    page is PhotoStripPage ||
    page is NotebookSheetPage ||
    page is NotebookSheetContinuationPage;

/// mm(왼쪽 위 원점) 좌표로 그리는 캔버스 — pdf 캔버스는 왼쪽 아래 원점·pt.
class _MmCanvas {
  final PdfGraphics g;
  final double pageHeightMm;

  _MmCanvas(this.g, this.pageHeightMm);

  double x(double mm) => mm * _mm;
  double y(double mm) => (pageHeightMm - mm) * _mm;

  void fillRect(MmRect r, PdfColor color) {
    g
      ..setFillColor(color)
      ..drawRect(x(r.x), y(r.bottom), r.width * _mm, r.height * _mm)
      ..fillPath();
  }

  void roundRect(MmRect r, double radiusMm, {PdfColor? fill, PdfColor? stroke, double strokeMm = 0.4}) {
    g.drawRRect(x(r.x), y(r.bottom), r.width * _mm, r.height * _mm, radiusMm * _mm, radiusMm * _mm);
    if (fill != null && stroke != null) {
      g
        ..setFillColor(fill)
        ..setStrokeColor(stroke)
        ..setLineWidth(strokeMm * _mm)
        ..fillAndStrokePath();
    } else if (fill != null) {
      g
        ..setFillColor(fill)
        ..fillPath();
    } else if (stroke != null) {
      g
        ..setStrokeColor(stroke)
        ..setLineWidth(strokeMm * _mm)
        ..strokePath();
    }
  }

  void line(double x1, double y1, double x2, double y2) => g.drawLine(x(x1), y(y1), x(x2), y(y2));

  /// [opacity] 투명도로 [draw]를 그린다(그림자·반투명 테이프).
  void withOpacity(double opacity, void Function() draw) {
    g
      ..saveContext()
      ..setGraphicState(PdfGraphicState(opacity: opacity));
    draw();
    g.restoreContext();
  }

  /// 점들을 잇는 선(닫지 않음).
  void polyline(List<(double, double)> points) {
    if (points.isEmpty) return;
    moveTo(points.first.$1, points.first.$2);
    for (final p in points.skip(1)) {
      lineTo(p.$1, p.$2);
    }
  }

  /// 점들로 닫힌 도형.
  void polygon(List<(double, double)> points) {
    polyline(points);
    g.closePath();
  }

  void stroke(PdfColor color, double widthMm) {
    g
      ..setStrokeColor(color)
      ..setLineWidth(widthMm * _mm)
      ..strokePath();
  }

  void circle(double cx, double cy, double r) => g.drawEllipse(x(cx), y(cy), r * _mm, r * _mm);

  void ellipse(double cx, double cy, double rx, double ry) => g.drawEllipse(x(cx), y(cy), rx * _mm, ry * _mm);

  void fill(PdfColor color) {
    g
      ..setFillColor(color)
      ..fillPath();
  }

  void moveTo(double px, double py) => g.moveTo(x(px), y(py));
  void lineTo(double px, double py) => g.lineTo(x(px), y(py));
  void curveTo(double x1, double y1, double x2, double y2, double x3, double y3) =>
      g.curveTo(x(x1), y(y1), x(x2), y(y2), x(x3), y(y3));
}

class _Renderer {
  final BookSpec spec;
  final pw.Font hand;
  final pw.Font label;
  final BookPhotoLoader loadPhoto;

  /// false면 쪽 번호("— 1 —")를 그리지 않는다(일기 한 장 보기·공유).
  final bool pageNumbers;

  _Renderer({
    required this.spec,
    required this.hand,
    required this.label,
    required this.loadPhoto,
    this.pageNumbers = true,
    this.shareFooter,
  });

  /// 공유 이미지에만 쪽 안쪽 하단 여백에 작고 옅게 쓰는 표시(null이면 없음).
  final String? shareFooter;

  pw.TextStyle _hand(double pt, PdfColor color) =>
      pw.TextStyle(font: hand, fontSize: pt, color: color, fontFallback: [label]);

  pw.TextStyle _label(double pt, PdfColor color) => pw.TextStyle(font: label, fontSize: pt, color: color);

  /// 3:4 판 위의 한 장 — 공책형 쪽은 [notebookPageRect] 자리에 그대로 앉히고
  /// 남는 위아래·좌우는 종이색 바탕으로 채운다.
  /// [canvas]가 null이면 책처럼 판형 그대로(양식 쪽은 기본 3:4 판).
  pw.Widget onCanvas(BookPage page, DiaryPageCanvas? canvas) {
    if (isTemplatePage(page)) return templatePage(page, canvas ?? kDiaryPageCanvas);
    if (canvas == null) return this.page(page);
    final place = notebookPageRect(spec, canvas);
    return pw.Stack(
      fit: pw.StackFit.expand,
      children: [
        pw.CustomPaint(
          size: PdfPoint(canvas.widthMm * _mm, canvas.heightMm * _mm),
          painter: (g, size) {
            final c = _MmCanvas(g, canvas.heightMm);
            c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.canvasPaper);
            c.g.drawRect(c.x(place.x), c.y(place.bottom), place.width * _mm, place.height * _mm);
            c.stroke(BookPalette.pageEdge, 0.3);
          },
        ),
        pw.Positioned(
          left: place.x * _mm,
          top: place.y * _mm,
          child: pw.SizedBox(width: place.width * _mm, height: place.height * _mm, child: this.page(page)),
        ),
      ],
    );
  }

  /// 인쇄용 쪽(9차) — 완성 크기 쪽을 도련만큼 안쪽에 두고, 배경색(표지 네이비, 내지 크림)을
  /// 도련까지 채운다.
  pw.Widget withBleed(BookPage page, double bleedMm) {
    final w = spec.widthMm + bleedMm * 2;
    final h = spec.heightMm + bleedMm * 2;
    final background = page is CoverPage ? BookPalette.navy : BookPalette.cream;
    return pw.Stack(
      fit: pw.StackFit.expand,
      children: [
        pw.CustomPaint(
          size: PdfPoint(w * _mm, h * _mm),
          painter: (g, size) => _MmCanvas(g, h).fillRect(MmRect(0, 0, w, h), background),
        ),
        pw.Positioned(
          left: bleedMm * _mm,
          top: bleedMm * _mm,
          child: pw.SizedBox(width: spec.widthMm * _mm, height: spec.heightMm * _mm, child: this.page(page)),
        ),
      ],
    );
  }

  /// 무선 표지 펼침면(9차) — 왼쪽부터 도련 · 뒤표지(크림 바탕만) · 책등(네이비) · 앞표지 · 도련.
  /// 앞표지는 책의 표지 쪽 그대로 그리고, 네이비 배경을 도련·책등까지 잇는다. 책등이
  /// [kSpineTextMinMm]보다 좁으면 글자를 넣지 않는다. 뒤표지에는 펫클·바코드·가격을 넣지 않는다.
  pw.Widget coverSpread(CoverPage cover, {required double bleedMm, required double spineMm}) {
    final g = coverSpreadGeometry(spec, bleedMm: bleedMm, spineMm: spineMm);
    final children = <pw.Widget>[
      pw.CustomPaint(
        size: PdfPoint(g.widthMm * _mm, g.heightMm * _mm),
        painter: (graphics, size) {
          final c = _MmCanvas(graphics, g.heightMm);
          c.fillRect(MmRect(0, 0, g.spineX, g.heightMm), BookPalette.cream);
          c.fillRect(MmRect(g.spineX, 0, g.widthMm - g.spineX, g.heightMm), BookPalette.navy);
        },
      ),
      pw.Positioned(
        left: g.frontX * _mm,
        top: bleedMm * _mm,
        child: pw.SizedBox(width: spec.widthMm * _mm, height: spec.heightMm * _mm, child: page(cover)),
      ),
    ];
    if (spineMm >= kSpineTextMinMm && cover.title.isNotEmpty) {
      final textHeightMm = spec.heightMm - spec.safeMm * 2;
      children.add(
        pw.Positioned(
          left: g.spineX * _mm,
          top: (bleedMm + spec.safeMm) * _mm,
          child: pw.SizedBox(
            width: spineMm * _mm,
            height: textHeightMm * _mm,
            child: pw.Center(
              // rotateBox는 자식에게 제약을 돌리지 않고 그대로 넘긴다 — 세로로 눕힐 글 상자가
              // 책등 폭에 눌리지 않게 제약을 풀어 준다.
              child: pw.Transform.rotateBox(
                angle: -math.pi / 2,
                unconstrained: true,
                child: pw.SizedBox(
                  width: textHeightMm * _mm,
                  height: spineMm * _mm,
                  child: pw.FittedBox(
                    fit: pw.BoxFit.scaleDown,
                    child: pw.Text(cover.title, style: _hand(spineMm * _mm * 0.6, BookPalette.cream)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return pw.Stack(fit: pw.StackFit.expand, children: children);
  }

  pw.Widget page(BookPage page) {
    final painters = <void Function(_MmCanvas)>[];
    final overlays = <pw.Widget>[];
    switch (page) {
      case CoverPage():
        _cover(page, painters, overlays);
      case DiaryEntryPage():
        painters.add(_paper);
        _diary(page, painters, overlays);
      case ContinuationPage():
        painters.add(_paper);
        _continuation(page, painters, overlays);
      case MemoPage():
        painters.add(_paper);
        _memo(page, painters, overlays);
      case SummaryPage():
        painters.add(_paper);
        _summary(page, overlays);
      case PolaroidPage():
      case FourCutPage():
      case PhotoStripPage():
      case NotebookSheetPage():
      case NotebookSheetContinuationPage():
        return templatePage(page, kDiaryPageCanvas);
    }
    // 쪽 번호 자리 = 원고지 아래, 안전 영역 안쪽 하단 띠.
    final footerRect = MmRect(spec.safeMm, spec.heightMm - spec.safeMm - 5, spec.contentWidthMm, 5);
    final pageLabel = pageNumbers ? page.pageLabel : null;
    if (pageLabel != null) {
      overlays.add(_text(footerRect, pageLabel, _label(7, BookPalette.muted)));
    } else if (shareFooter != null) {
      overlays.add(_text(footerRect, shareFooter!, _label(kShareFooterFontPt, BookPalette.shareFooter)));
    }
    return pw.Stack(
      fit: pw.StackFit.expand,
      children: [
        pw.CustomPaint(
          size: PdfPoint(spec.widthMm * _mm, spec.heightMm * _mm),
          painter: (canvas, size) {
            final c = _MmCanvas(canvas, spec.heightMm);
            for (final paint in painters) {
              paint(c);
            }
          },
        ),
        ...overlays,
      ],
    );
  }

  // ── 공통 ────────────────────────────────────────────────────────────

  /// 크림 종이 + 아주 옅은 점무늬(인쇄에 거슬리지 않게 대비를 낮춘다).
  void _paper(_MmCanvas c) {
    c.fillRect(MmRect(0, 0, spec.widthMm, spec.heightMm), BookPalette.cream);
    const step = 4.0;
    for (var y = step / 2; y < spec.heightMm; y += step) {
      for (var x = step / 2; x < spec.widthMm; x += step) {
        c.circle(x, y, 0.16);
      }
    }
    c.fill(BookPalette.paperDot);
  }

  pw.Widget _at(MmRect r, pw.Widget child) => pw.Positioned(
    left: r.x * _mm,
    top: r.y * _mm,
    child: pw.SizedBox(width: r.width * _mm, height: r.height * _mm, child: child),
  );

  pw.Widget _text(MmRect r, String text, pw.TextStyle style, {pw.Alignment alignment = pw.Alignment.center}) => _at(
    r,
    pw.FittedBox(
      fit: pw.BoxFit.scaleDown,
      alignment: alignment,
      child: pw.Text(text, style: style),
    ),
  );

  /// 사진 한 칸 — 엔진이 정한 crop 영역만 칸에 보이게 확대·이동 후 잘라낸다.
  pw.Widget _photo(PhotoSlot slot, double radiusMm) => _at(slot.rect, _photoContent(slot, radiusMm));

  /// 사진 바이트 → 이미지(못 읽으면 null).
  pw.ImageProvider? _loadImage(String photoId) {
    final bytes = loadPhoto(photoId);
    if (bytes == null) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  /// [preloaded]면 그 이미지를 쓴다(사진관형 — 두 띠가 같은 사진을 한 번만 읽고 PDF에도
  /// 한 번만 넣는다). [missing]은 사진을 못 읽었을 때 칸 색.
  pw.Widget _photoContent(
    PhotoSlot slot,
    double radiusMm, {
    pw.ImageProvider? preloaded,
    PdfColor missing = BookPalette.placeholder,
  }) {
    final w = slot.rect.width * _mm;
    final h = slot.rect.height * _mm;
    pw.Widget content;
    final image = preloaded ?? _loadImage(slot.photo.id);
    if (image == null) {
      content = pw.Container(color: missing);
    } else if (slot.crop.width >= 1 && slot.crop.height >= 1) {
      content = pw.Image(image, width: w, height: h, fit: pw.BoxFit.cover);
    } else {
      final displayW = w / slot.crop.width;
      final displayH = h / slot.crop.height;
      content = pw.Stack(
        overflow: pw.Overflow.clip,
        children: [
          pw.Positioned(
            left: -slot.crop.left * displayW,
            top: -slot.crop.top * displayH,
            child: pw.Image(image, width: displayW, height: displayH, fit: pw.BoxFit.fill),
          ),
        ],
      );
    }
    return pw.ClipRRect(
      horizontalRadius: radiusMm * _mm,
      verticalRadius: radiusMm * _mm,
      child: pw.SizedBox(width: w, height: h, child: content),
    );
  }

  void _gridLines(_MmCanvas c, ManuscriptGrid grid) {
    final r = grid.rect;
    for (var row = 1; row < grid.rows; row++) {
      final y = r.y + row * grid.cellMm;
      c.line(r.x, y, r.right, y);
    }
    for (var col = 1; col < grid.columns; col++) {
      final x = r.x + col * grid.cellMm;
      c.line(x, r.y, x, r.bottom);
    }
    c.stroke(BookPalette.navyLight, 0.18);
    c.g.drawRect(c.x(r.x), c.y(r.bottom), r.width * _mm, r.height * _mm);
    c.stroke(BookPalette.navy, 0.35);
  }

  void _gridText(ManuscriptGrid grid, List<pw.Widget> overlays) {
    final style = _hand(grid.cellMm * _mm * 0.66, BookPalette.ink);
    for (var row = 0; row < grid.rows; row++) {
      for (var col = 0; col < grid.columns; col++) {
        final ch = grid.cells[row][col];
        if (ch.isEmpty) continue;
        overlays.add(_text(grid.cellRect(row, col).inset(grid.cellMm * 0.08), ch, style));
      }
    }
  }

  // ── 표지 ────────────────────────────────────────────────────────────

  void _cover(CoverPage page, List<void Function(_MmCanvas)> painters, List<pw.Widget> overlays) {
    painters.add((c) {
      c.fillRect(MmRect(0, 0, spec.widthMm, spec.heightMm), BookPalette.navy);
      c.roundRect(page.frameRect, 6, fill: BookPalette.creamFrame);
      if (page.photo == null) c.roundRect(page.frameRect.inset(3), 4, fill: BookPalette.placeholder);
    });
    if (page.photo != null) overlays.add(_photo(page.photo!, 4));
    overlays.add(_text(page.titleRect, page.title, _hand(34, BookPalette.cream)));
    overlays.add(_text(page.periodRect, page.periodLabel, _label(11, BookPalette.cream)));
  }

  // ── 내지 ────────────────────────────────────────────────────────────

  void _diary(DiaryEntryPage page, List<void Function(_MmCanvas)> painters, List<pw.Widget> overlays) {
    painters.add((c) {
      c.roundRect(page.headerRect, 2.5, fill: BookPalette.cream, stroke: BookPalette.navy);
      c.line(page.headerDividerX, page.headerRect.y, page.headerDividerX, page.headerRect.bottom);
      c.stroke(BookPalette.navy, 0.4);
      for (final icon in page.weatherIcons) {
        _weatherIcon(c, icon);
      }
      final mark = page.weatherMark;
      if (mark != null) {
        c.circle(mark.centerX, mark.centerY, mark.radiusMm);
        c.stroke(BookPalette.navy, 0.4);
      }
      // 오늘 한 일 아래 점선.
      c.g.setLineDashPattern([1.2 * _mm, 1.0 * _mm]);
      c.line(page.activityLabelRect.x, page.activityLineY, page.headerRect.right, page.activityLineY);
      c.stroke(BookPalette.navy, 0.25);
      c.g.setLineDashPattern();
      if (page.pictureBox != null) {
        c.roundRect(page.pictureBox!, 3, fill: BookPalette.cream, stroke: BookPalette.navy);
      }
      _gridLines(c, page.grid);
    });
    _gridText(page.grid, overlays);
    overlays
      ..add(_text(page.dateLabelRect, '날짜', _label(7.5, BookPalette.navy)))
      ..add(_text(page.dateTextRect, page.dateLabel, _hand(17, BookPalette.ink), alignment: pw.Alignment.centerLeft))
      ..add(_text(page.weatherLabelRect, '날씨', _label(7.5, BookPalette.navy)))
      ..add(_text(page.activityLabelRect, '오늘 한 일', _label(7.5, BookPalette.navy), alignment: pw.Alignment.centerLeft));
    if (page.activityText.isNotEmpty) {
      overlays.add(
        _text(page.activityTextRect, page.activityText, _hand(16, BookPalette.ink), alignment: pw.Alignment.centerLeft),
      );
    }
    for (final slot in page.photos) {
      overlays.add(_photo(slot, 1.5));
    }
  }

  void _continuation(ContinuationPage page, List<void Function(_MmCanvas)> painters, List<pw.Widget> overlays) {
    painters.add((c) {
      c.roundRect(page.headerRect, 2, stroke: BookPalette.navyLight, strokeMm: 0.3);
      _gridLines(c, page.grid);
    });
    _gridText(page.grid, overlays);
    final h = page.headerRect;
    overlays
      ..add(
        _text(
          MmRect(h.x + 3, h.y, h.width * 0.7, h.height),
          page.dateLabel,
          _hand(14, BookPalette.ink),
          alignment: pw.Alignment.centerLeft,
        ),
      )
      ..add(
        _text(
          MmRect(h.right - 20, h.y, 17, h.height),
          '(이어서)',
          _label(7, BookPalette.muted),
          alignment: pw.Alignment.centerRight,
        ),
      );
  }

  void _memo(MemoPage page, List<void Function(_MmCanvas)> painters, List<pw.Widget> overlays) {
    painters.add((c) {
      c.g.setLineDashPattern([1.2 * _mm, 1.0 * _mm]);
      for (final y in page.lineYs) {
        c.line(page.lineStartX, y, page.lineEndX, y);
      }
      c.stroke(BookPalette.navyLight, 0.2);
      c.g.setLineDashPattern();
    });
    overlays.add(_text(page.labelRect, '메모', _hand(20, BookPalette.navy), alignment: pw.Alignment.centerLeft));
  }

  void _summary(SummaryPage page, List<pw.Widget> overlays) {
    final activities = page.topActivities.isEmpty
        ? '기록된 활동이 없어요'
        : page.topActivities.map((a) => '${a.label} ${a.count}번').join(' · ');
    pw.Widget row(String title, String value) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 14),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(title, style: _label(8, BookPalette.navy)),
          pw.SizedBox(height: 3),
          pw.Text(value, style: _hand(18, BookPalette.ink)),
        ],
      ),
    );
    overlays
      ..add(_text(page.titleRect, '함께한 날들', _hand(30, BookPalette.navy)))
      ..add(
        _at(
          page.bodyRect,
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [row('기간', page.periodLabel), row('일기', '${page.diaryCount}편'), row('가장 많이 한 활동', activities)],
          ),
        ),
      )
      ..add(_text(page.footerRect, kBookFooterText, _label(6.5, BookPalette.muted)));
  }

  // ── 일기 한 장 양식(6차·6차-2) ──────────────────────────────────────

  /// 3:4 판 좌표로 배치된 양식 쪽 — 공유 이미지면 판 안쪽 하단(안전 영역 안)에
  /// "펫클로 만든 그림일기"를 작고 옅게. 아래 그림([painters]) → 위젯([overlays]) →
  /// 맨 위 장식([tops], 테이프·스티커·도장 잉크 빠짐) 순서로 쌓는다.
  pw.Widget templatePage(BookPage page, DiaryPageCanvas canvas) {
    final painters = <void Function(_MmCanvas)>[];
    final overlays = <pw.Widget>[];
    final tops = <void Function(_MmCanvas)>[];
    var footerColor = BookPalette.shareFooter;
    switch (page) {
      case NotebookSheetPage():
        _notebookSheet(page, canvas, painters, overlays, tops);
      case NotebookSheetContinuationPage():
        _notebookSheetContinuation(page, canvas, painters, overlays);
      case PolaroidPage():
        _photoCard(page, canvas, painters, overlays, tops);
      case FourCutPage():
        _fourCut(page, canvas, painters, overlays);
        // 네이비 바탕 위라 회색 대신 옅은 네이비.
        footerColor = BookPalette.navyLight;
      case PhotoStripPage():
        _photoStrip(page, canvas, painters, overlays, tops);
      default:
        throw StateError('not a template page: ${page.runtimeType}');
    }
    if (shareFooter != null) {
      final footerRect = MmRect(canvas.safeMm, canvas.heightMm - canvas.safeMm - 5, canvas.widthMm - canvas.safeMm * 2, 5);
      overlays.add(_text(footerRect, shareFooter!, _label(kShareFooterFontPt, footerColor)));
    }
    pw.Widget layer(List<void Function(_MmCanvas)> paints) => pw.CustomPaint(
      size: PdfPoint(canvas.widthMm * _mm, canvas.heightMm * _mm),
      painter: (g, size) {
        final c = _MmCanvas(g, canvas.heightMm);
        for (final paint in paints) {
          paint(c);
        }
      },
    );
    return pw.Stack(
      fit: pw.StackFit.expand,
      children: [layer(painters), ...overlays, if (tops.isNotEmpty) layer(tops)],
    );
  }

  // ── 손글씨(흔들림) ──

  int _seed(String diaryId, String slot) => stableTextSeed('$diaryId/$slot');

  /// 글자 하나 — 엔진 좌표는 그대로 두고 그리는 자리에서만 조금씩 흔든다.
  pw.Widget _glyph(String ch, pw.TextStyle style, HandJitter j) => pw.Transform.translate(
    offset: PdfPoint(j.dxMm * _mm, -j.dyMm * _mm),
    child: pw.Transform.rotate(
      angle: -j.rotationDeg * math.pi / 180,
      child: pw.Text(ch, style: style.copyWith(fontSize: style.fontSize! * j.scale)),
    ),
  );

  /// 손글씨 한 줄을 한 글자씩(흔들림) — 공백은 빈칸.
  pw.Widget _handRun(String text, pw.TextStyle style, int seed, {int indexOffset = 0}) {
    final runes = text.runes.toList();
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        for (final (i, r) in runes.indexed)
          r == 0x20
              ? pw.SizedBox(width: style.fontSize! * 0.3)
              : _glyph(String.fromCharCode(r), style, handJitter(seed, indexOffset + i)),
      ],
    );
  }

  pw.Widget _handText(MmRect r, String text, pw.TextStyle style, int seed,
          {pw.Alignment alignment = pw.Alignment.center}) =>
      _at(r, pw.FittedBox(fit: pw.BoxFit.scaleDown, alignment: alignment, child: _handRun(text, style, seed)));

  // ── 공책형(공유·화면용, 6차-2 P-1) ──

  void _notebookSheet(
    NotebookSheetPage page,
    DiaryPageCanvas canvas,
    List<void Function(_MmCanvas)> painters,
    List<pw.Widget> overlays,
    List<void Function(_MmCanvas)> tops,
  ) {
    final h = page.headerRect;
    painters.add((c) {
      c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.cream);
      // 각진 얇은 네이비 머리 칸.
      c.roundRect(h, 0.6, stroke: BookPalette.navy, strokeMm: 0.45);
      c.line(page.headerDividerX, h.y, page.headerDividerX, h.bottom);
      c.stroke(BookPalette.navy, 0.45);
      for (final icon in page.weatherIcons) {
        _lineWeatherIcon(c, icon, BookPalette.navy);
      }
      final mark = page.weatherMark;
      if (mark != null) _handCircle(c, mark, _seed(page.diaryId, 'weather'));
      // 오늘 한 일 점선 밑줄.
      c.g.setLineDashPattern([1.2 * _mm, 0.9 * _mm]);
      c.line(page.activityLineStartX, page.activityLineY, page.activityLineEndX, page.activityLineY);
      c.stroke(BookPalette.gridBlue, 0.25);
      c.g.setLineDashPattern();
      final box = page.pictureBox;
      if (box != null) c.roundRect(box, 0.5, stroke: BookPalette.navy, strokeMm: 0.45);
      final print = page.printRect;
      if (print == null) {
        for (final slot in page.photos) {
          c.fillRect(slot.rect, BookPalette.placeholder);
        }
      }
      _sheetGrid(c, page.grid);
    });

    // 날짜: 인쇄체 "년·월·일·요일" 사이 손글씨 숫자·요일 글자.
    final dateSeed = _seed(page.diaryId, 'date');
    var glyphIndex = 0;
    final parts = <pw.Widget>[];
    for (final part in page.dateParts) {
      if (part.handwritten) {
        parts.add(pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 1.5),
          child: _handRun(part.text, _hand(21, BookPalette.pencil), dateSeed, indexOffset: glyphIndex),
        ));
        glyphIndex += part.text.length;
      } else {
        parts.add(pw.Padding(
          padding: const pw.EdgeInsets.only(left: 1, right: 3, bottom: 3),
          child: pw.Text(part.text, style: _label(8.5, BookPalette.navy)),
        ));
      }
    }
    overlays
      ..add(_at(
        page.dateRect,
        pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          alignment: pw.Alignment.centerLeft,
          child: pw.Row(mainAxisSize: pw.MainAxisSize.min, crossAxisAlignment: pw.CrossAxisAlignment.end, children: parts),
        ),
      ))
      ..add(_text(page.weatherLabelRect, '날씨', _label(7.5, BookPalette.navy)))
      ..add(_text(page.activityLabelRect, '오늘 한 일', _label(7.5, BookPalette.navy), alignment: pw.Alignment.centerLeft));
    if (page.activityText.isNotEmpty) {
      overlays.add(_handText(page.activityTextRect, page.activityText, _hand(17, BookPalette.pencil),
          _seed(page.diaryId, 'activity'), alignment: pw.Alignment.centerLeft));
    }

    final print = page.printRect;
    if (print != null && page.photos.isNotEmpty) {
      // 사진 1장: 흰 테두리 인화 사진처럼 살짝 기울여 앉히고, 위 두 모서리에 테이프.
      overlays.add(_tiltedGroup(print, page.printRotationDeg, (c, w, hgt) {
        c.withOpacity(kTemplateShadowOpacity, () {
          c.fillRect(MmRect(0.5, 0.8, w, hgt), BookPalette.shadow);
        });
        c.fillRect(MmRect(0, 0, w, hgt), BookPalette.polaroidWhite);
      }, [_relPhoto(page.photos.first, print, 0)]));
      tops.add((c) {
        for (final tape in page.tapes) {
          _tape(c, tape, _seed(page.diaryId, 'tape${tape.centerX.round()}'));
        }
      });
    } else {
      for (final slot in page.photos) {
        overlays.add(_photo(slot, 0));
      }
    }
    _sheetGridText(page.grid, overlays, _seed(page.diaryId, 'grid'), 0);
  }

  void _notebookSheetContinuation(
    NotebookSheetContinuationPage page,
    DiaryPageCanvas canvas,
    List<void Function(_MmCanvas)> painters,
    List<pw.Widget> overlays,
  ) {
    final h = page.headerRect;
    painters.add((c) {
      c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.cream);
      c.roundRect(h, 0.6, stroke: BookPalette.gridBlue, strokeMm: 0.3);
      _sheetGrid(c, page.grid);
    });
    overlays
      ..add(_handText(MmRect(h.x + 3, h.y, h.width * 0.7, h.height), page.dateLabel, _hand(14, BookPalette.pencil),
          _seed(page.diaryId, 'cont-date'), alignment: pw.Alignment.centerLeft))
      ..add(_text(MmRect(h.right - 20, h.y, 17, h.height), '(이어서)', _label(7, BookPalette.muted),
          alignment: pw.Alignment.centerRight));
    _sheetGridText(page.grid, overlays, _seed(page.diaryId, 'grid'), page.pageNumber * 1000);
  }

  /// 원고지 8칸 — 칸선 연한 파랑, 바깥 테두리 네이비, 칸마다 십자 점선.
  void _sheetGrid(_MmCanvas c, ManuscriptGrid grid) {
    final r = grid.rect;
    c.g.setLineDashPattern([0.6 * _mm, 0.8 * _mm]);
    for (var row = 0; row < grid.rows; row++) {
      for (var col = 0; col < grid.columns; col++) {
        final cell = grid.cellRect(row, col);
        c.line(cell.centerX, cell.y + 0.8, cell.centerX, cell.bottom - 0.8);
        c.line(cell.x + 0.8, cell.centerY, cell.right - 0.8, cell.centerY);
      }
    }
    c.stroke(BookPalette.crossDot, 0.2);
    c.g.setLineDashPattern();
    for (var row = 1; row < grid.rows; row++) {
      final y = r.y + row * grid.cellMm;
      c.line(r.x, y, r.right, y);
    }
    for (var col = 1; col < grid.columns; col++) {
      final x = r.x + col * grid.cellMm;
      c.line(x, r.y, x, r.bottom);
    }
    c.stroke(BookPalette.gridBlue, 0.22);
    c.g.drawRect(c.x(r.x), c.y(r.bottom), r.width * _mm, r.height * _mm);
    c.stroke(BookPalette.navy, 0.45);
  }

  /// 원고지 글자 — 칸의 약 65% 크기, 연필색, 한 글자씩 흔들림.
  void _sheetGridText(ManuscriptGrid grid, List<pw.Widget> overlays, int seed, int indexBase) {
    final style = _hand(grid.cellMm * _mm * 0.65, BookPalette.pencil);
    for (var row = 0; row < grid.rows; row++) {
      for (var col = 0; col < grid.columns; col++) {
        final ch = grid.cells[row][col];
        if (ch.isEmpty) continue;
        final j = handJitter(seed, indexBase + row * grid.columns + col);
        overlays.add(_at(
          grid.cellRect(row, col).inset(grid.cellMm * 0.1),
          pw.Center(
            child: pw.FittedBox(fit: pw.BoxFit.scaleDown, child: _glyph(ch, style, j)),
          ),
        ));
      }
    }
  }

  /// 손으로 그린 동그라미 — 살짝 기울고 끝이 겹치는 타원(네이비).
  void _handCircle(_MmCanvas c, WeatherMark mark, int seed) {
    final rx = mark.radiusMm * 1.12;
    final ry = mark.radiusMm * 0.94;
    final tilt = (-10 + seededUnit(seed, 0, 9) * 6) * math.pi / 180;
    final start = seededUnit(seed, 1, 9) * math.pi * 2;
    const steps = 52;
    const sweep = math.pi * 2 + 0.45;
    final points = <(double, double)>[];
    for (var i = 0; i <= steps; i++) {
      final t = start + sweep * i / steps;
      final wobble = 1 + 0.035 * math.sin(3 * t + start) + 0.05 * i / steps;
      final x = rx * wobble * math.cos(t);
      final y = ry * wobble * math.sin(t);
      points.add((
        mark.centerX + x * math.cos(tilt) - y * math.sin(tilt),
        mark.centerY + x * math.sin(tilt) + y * math.cos(tilt),
      ));
    }
    c.g.setLineCap(PdfLineCap.round);
    c.polyline(points);
    c.stroke(BookPalette.navy, 0.4);
    c.g.setLineCap(PdfLineCap.butt);
  }

  // ── 기울인 묶음(인화 사진·카드) ──

  /// [frame] 자리에 [paint](틀 기준 mm, 위 원점)와 [children]을 그려 틀 가운데
  /// 기준으로 [rotationDeg]만큼(시계 방향 +) 통째로 기울인다.
  pw.Widget _tiltedGroup(
    MmRect frame,
    double rotationDeg,
    void Function(_MmCanvas c, double w, double h) paint,
    List<pw.Widget> children,
  ) => pw.Positioned(
    left: frame.x * _mm,
    top: frame.y * _mm,
    child: pw.SizedBox(
      width: frame.width * _mm,
      height: frame.height * _mm,
      child: pw.Transform.rotate(
        angle: -rotationDeg * math.pi / 180,
        child: pw.Stack(
          overflow: pw.Overflow.visible,
          children: [
            pw.CustomPaint(
              size: PdfPoint(frame.width * _mm, frame.height * _mm),
              painter: (g, size) => paint(_MmCanvas(g, frame.height), frame.width, frame.height),
            ),
            ...children,
          ],
        ),
      ),
    ),
  );

  /// 틀 기준 위치로 옮긴 사진 칸.
  pw.Widget _relPhoto(PhotoSlot slot, MmRect frame, double radiusMm) => pw.Positioned(
    left: (slot.rect.x - frame.x) * _mm,
    top: (slot.rect.y - frame.y) * _mm,
    child: _photoContent(slot, radiusMm),
  );

  /// 마스킹테이프 — 버터색 반투명, 양 끝은 찢은 모양. [TapeStrip.striped]면 연파랑 줄무늬.
  void _tape(_MmCanvas c, TapeStrip tape, int seed) {
    final a = tape.rotationDeg * math.pi / 180;
    (double, double) at(double dx, double dy) =>
        (tape.centerX + dx * math.cos(a) - dy * math.sin(a), tape.centerY + dx * math.sin(a) + dy * math.cos(a));
    final hl = tape.length / 2;
    final hw = tape.width / 2;
    final outline = <(double, double)>[];
    const teeth = 6;
    for (var i = 0; i <= teeth; i++) {
      final jag = (i.isEven ? 0.0 : 0.9) + seededUnit(seed, i, 5) * 0.5;
      outline.add(at(hl - jag, -hw + tape.width * i / teeth));
    }
    for (var i = teeth; i >= 0; i--) {
      final jag = (i.isEven ? 0.0 : 0.9) + seededUnit(seed, i, 6) * 0.5;
      outline.add(at(-hl + jag, -hw + tape.width * i / teeth));
    }
    c.withOpacity(kTapeOpacity, () {
      c.polygon(outline);
      c.fill(tape.striped ? BookPalette.polaroidWhite : BookPalette.tape);
      if (tape.striped) {
        // 줄무늬: 테이프 방향에 비스듬한 연파랑 띠.
        for (var x = -hl + 1.5; x < hl - 1.5; x += 3.2) {
          c.polygon([at(x, -hw), at(x + 1.4, -hw), at(x + 0.2, hw), at(x - 1.2, hw)]);
        }
        c.fill(BookPalette.stickerBlue);
      }
    });
    c.polygon(outline);
    c.stroke(tape.striped ? BookPalette.crossDot : BookPalette.tapeEdge, 0.12);
  }

  // ── 사진카드형(6차-2 P-2) ──

  void _photoCard(
    PolaroidPage page,
    DiaryPageCanvas canvas,
    List<void Function(_MmCanvas)> painters,
    List<pw.Widget> overlays,
    List<void Function(_MmCanvas)> tops,
  ) {
    painters.add((c) {
      c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.cream);
      // 모눈(약 5.5mm, 아주 옅은 파랑).
      const step = 5.5;
      for (var x = step; x < canvas.widthMm; x += step) {
        c.line(x, 0, x, canvas.heightMm);
      }
      for (var y = step; y < canvas.heightMm; y += step) {
        c.line(0, y, canvas.widthMm, y);
      }
      c.stroke(BookPalette.crossDot, 0.15);
    });

    final f = page.frame;
    final children = <pw.Widget>[_relPhoto(page.photo, f, 0)];
    final caption = page.captionRect;
    if (caption != null && page.captionLines.isNotEmpty) {
      children.add(pw.Positioned(
        left: (caption.x - f.x) * _mm,
        top: (caption.y - f.y) * _mm,
        child: pw.SizedBox(
          width: caption.width * _mm,
          height: caption.height * _mm,
          child: pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            child: _handRun(page.captionLines.first, _hand(page.captionEmMm * _mm, BookPalette.marker),
                _seed(page.diaryId, 'caption')),
          ),
        ),
      ));
    }
    overlays.add(_tiltedGroup(f, page.rotationDeg, (c, w, h) {
      c.withOpacity(kTemplateShadowOpacity, () {
        c.fillRect(MmRect(0.8, 1.2, w, h), BookPalette.shadow);
      });
      c.fillRect(MmRect(0, 0, w, h), BookPalette.polaroidWhite);
      c.g.drawRect(c.x(0), c.y(h), w * _mm, h * _mm);
      c.stroke(BookPalette.polaroidEdge, 0.15);
    }, children));

    // 고무도장 글자(잉크 빠짐은 맨 위 장식에서 종이색 점으로).
    final st = page.stampRect;
    final stampSeed = _seed(page.diaryId, 'stamp');
    overlays
      ..add(_text(MmRect(st.x + 4, st.y + st.height * 0.22, st.width - 8, st.height * 0.2), page.stampYear,
          _label(6.5, BookPalette.stampInk)))
      ..add(_handText(MmRect(st.x + 2.5, st.y + st.height * 0.44, st.width - 5, st.height * 0.3), page.stampDate,
          _hand(st.height * 0.3 * _mm, BookPalette.stampInk), stampSeed));

    tops.add((c) {
      for (final (i, tape) in page.tapes.indexed) {
        _tape(c, tape, _seed(page.diaryId, 'tape$i'));
      }
      for (final (i, sticker) in page.stickers.indexed) {
        _sticker(c, sticker, _seed(page.diaryId, 'sticker$i'));
      }
      _rubberStamp(c, st, stampSeed);
    });
  }

  /// 고무도장 — 이중 원(군데군데 잉크가 빠진 선) + 종이색 점으로 빠진 잉크.
  void _rubberStamp(_MmCanvas c, MmRect st, int seed) {
    final cx = st.centerX;
    final cy = st.centerY;
    for (final (radius, width, salt) in [(st.width / 2, 0.6, 11), (st.width / 2 - 1.5, 0.28, 12)]) {
      const segments = 40;
      for (var i = 0; i < segments; i++) {
        if (seededUnit(seed, i, salt) < 0.14) continue; // 잉크가 빠진 자리
        final t0 = math.pi * 2 * i / segments;
        final t1 = math.pi * 2 * (i + 1) / segments;
        c.line(cx + radius * math.cos(t0), cy + radius * math.sin(t0), cx + radius * math.cos(t1),
            cy + radius * math.sin(t1));
      }
      c.stroke(BookPalette.stampInk, width);
    }
    // 글자·선 위에 종이색 점 — 잉크가 군데군데 빠진 모양(씨앗값 고정).
    for (var i = 0; i < 22; i++) {
      final r = st.width / 2 * math.sqrt(seededUnit(seed, i, 13));
      final t = math.pi * 2 * seededUnit(seed, i, 14);
      c.circle(cx + r * math.cos(t), cy + r * math.sin(t), 0.18 + seededUnit(seed, i, 15) * 0.35);
    }
    c.fill(BookPalette.cream);
  }

  /// 흰 테두리 스티커 — 옅은 그림자 → 흰 테두리 → 그림.
  void _sticker(_MmCanvas c, Sticker sticker, int seed) {
    final a = sticker.rotationDeg * math.pi / 180;
    final s = sticker.sizeMm;
    (double, double) at(double dx, double dy) => (
      sticker.centerX + dx * math.cos(a) - dy * math.sin(a),
      sticker.centerY + dx * math.sin(a) + dy * math.cos(a),
    );

    // 스티커 모양 조각들: (점 목록 또는 원), 색.
    final shapes = <(List<(double, double)>, PdfColor)>[];
    List<(double, double)> circle(double dx, double dy, double r) => [
      for (var i = 0; i < 24; i++) at(dx + r * math.cos(math.pi * 2 * i / 24), dy + r * math.sin(math.pi * 2 * i / 24)),
    ];
    void sun(double dx, double dy, double r) {
      final rays = <(double, double)>[];
      for (var i = 0; i < 16; i++) {
        final t = math.pi * 2 * i / 16;
        final rr = i.isEven ? r * 1.55 : r * 1.05;
        rays.add(at(dx + rr * math.cos(t), dy + rr * math.sin(t)));
      }
      shapes.add((rays, BookPalette.butter));
    }

    switch (sticker.kind) {
      case StickerKind.weather:
        switch (sticker.weather) {
          case BookWeather.sunny || null:
            sun(0, 0, s * 0.26);
          case BookWeather.partlyCloudy:
            sun(-s * 0.12, -s * 0.12, s * 0.18);
            for (final part in [(-0.3, 0.08, 0.2), (0.0, -0.06, 0.26), (0.28, 0.08, 0.2)]) {
              shapes.add((circle(s * 0.08 + part.$1 * s * 0.8, s * 0.14 + part.$2 * s * 0.8, part.$3 * s * 0.8),
                  BookPalette.stickerBlue));
            }
          case BookWeather.cloudy:
            for (final part in [(-0.3, 0.08, 0.24), (0.0, -0.1, 0.32), (0.3, 0.06, 0.24)]) {
              shapes.add((circle(part.$1 * s * 0.9, part.$2 * s * 0.9, part.$3 * s * 0.9), BookPalette.stickerBlue));
            }
          case BookWeather.rainy:
            for (final part in [(-0.3, 0.0, 0.22), (0.0, -0.16, 0.28), (0.3, -0.02, 0.22)]) {
              shapes.add((circle(part.$1 * s * 0.9, part.$2 * s * 0.9, part.$3 * s * 0.9), BookPalette.stickerBlue));
            }
            for (final dx in [-0.22, 0.0, 0.22]) {
              shapes.add((
                [at(dx * s, s * 0.22), at(dx * s + s * 0.06, s * 0.36), at(dx * s, s * 0.42), at(dx * s - s * 0.06, s * 0.36)],
                BookPalette.snow,
              ));
            }
          case BookWeather.snowy:
            for (var i = 0; i < 6; i++) {
              final t = math.pi / 3 * i;
              shapes.add((
                [
                  at(s * 0.05 * math.cos(t + math.pi / 2), s * 0.05 * math.sin(t + math.pi / 2)),
                  at(s * 0.4 * math.cos(t), s * 0.4 * math.sin(t)),
                  at(s * 0.05 * math.cos(t - math.pi / 2), s * 0.05 * math.sin(t - math.pi / 2)),
                ],
                BookPalette.stickerBlue,
              ));
            }
        }
      case StickerKind.paw:
        shapes.add((circle(0, s * 0.12, s * 0.24), BookPalette.stickerSand));
        for (final (dx, dy, r) in [(-0.3, -0.16, 0.11), (-0.11, -0.33, 0.12), (0.11, -0.33, 0.12), (0.3, -0.16, 0.11)]) {
          shapes.add((circle(dx * s, dy * s, r * s), BookPalette.stickerSand));
        }
      case StickerKind.star:
        final pts = <(double, double)>[];
        for (var i = 0; i < 10; i++) {
          final t = -math.pi / 2 + math.pi * i / 5;
          final r = i.isEven ? s * 0.45 : s * 0.2;
          pts.add(at(r * math.cos(t), r * math.sin(t)));
        }
        shapes.add((pts, BookPalette.butter));
    }
    c.g
      ..setLineJoin(PdfLineJoin.round)
      ..setLineCap(PdfLineCap.round);
    // 1) 옅은 그림자(테두리 포함 모양을 조금 비켜서).
    c.withOpacity(kTemplateShadowOpacity, () {
      for (final (pts, _) in shapes) {
        c.polygon([for (final (x, y) in pts) (x + 0.5, y + 0.7)]);
        c.g
          ..setFillColor(BookPalette.shadow)
          ..setStrokeColor(BookPalette.shadow)
          ..setLineWidth(1.8 * _mm)
          ..fillAndStrokePath();
      }
    });
    // 2) 흰 테두리.
    for (final (pts, _) in shapes) {
      c.polygon(pts);
      c.g
        ..setFillColor(BookPalette.polaroidWhite)
        ..setStrokeColor(BookPalette.polaroidWhite)
        ..setLineWidth(1.8 * _mm)
        ..fillAndStrokePath();
    }
    // 3) 그림.
    for (final (pts, color) in shapes) {
      c.polygon(pts);
      c.fill(color);
    }
    c.g
      ..setLineJoin(PdfLineJoin.miter)
      ..setLineCap(PdfLineCap.butt);
  }

  // ── 네컷형 ──

  /// 네컷형 — 네이비 바탕, 각진 사진 칸(포토부스 인화지처럼), 크림색 날짜·글 카드,
  /// 버터색 손글씨 제목 + 반짝이, 인쇄체 정보 줄, 흰 손글씨 한 줄.
  void _fourCut(
    FourCutPage page,
    DiaryPageCanvas canvas,
    List<void Function(_MmCanvas)> painters,
    List<pw.Widget> overlays,
  ) {
    final date = page.dateCard;
    final textCard = page.textCard;
    painters.add((c) {
      c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.navy);
      for (final slot in page.photos) {
        c.fillRect(slot.rect, BookPalette.placeholder);
      }
      if (date != null) {
        c.fillRect(date.rect, BookPalette.cream);
        final icon = date.weatherIcon;
        if (icon != null) _lineWeatherIcon(c, icon, BookPalette.navy);
      }
      if (textCard != null) c.fillRect(textCard.rect, BookPalette.cream);
      c.g.setLineCap(PdfLineCap.round);
      for (final sp in page.sparkles) {
        final arm = sp.sizeMm / 2;
        c.line(sp.centerX - arm, sp.centerY, sp.centerX + arm, sp.centerY);
        c.line(sp.centerX, sp.centerY - arm, sp.centerX, sp.centerY + arm);
        c.stroke(sp.butter ? BookPalette.butter : BookPalette.polaroidWhite, sp.sizeMm * 0.13);
      }
      c.g.setLineCap(PdfLineCap.butt);
    });
    for (final slot in page.photos) {
      overlays.add(_photo(slot, 0));
    }
    if (date != null) {
      final r = date.rect;
      overlays
        ..add(_text(MmRect(r.x, r.y + r.height * 0.14, r.width, r.height * 0.14), date.year, _label(8, BookPalette.navy)))
        ..add(_handText(MmRect(r.x + 4, r.y + r.height * 0.3, r.width - 8, r.height * 0.36), date.date,
            _hand(r.height * 0.36 * _mm, BookPalette.navy), _seed(page.diaryId, 'four-date')));
    }
    if (textCard != null) {
      final r = textCard.rect;
      const pad = FourCutMetrics.textCardPad;
      final lineH = textCard.emMm * 1.3;
      final top = r.y + (r.height - lineH * textCard.lines.length) / 2;
      for (final (i, line) in textCard.lines.indexed) {
        overlays.add(_handText(MmRect(r.x + pad, top + lineH * i, r.width - pad * 2, lineH), line,
            _hand(textCard.emMm * _mm, BookPalette.pencil), _seed(page.diaryId, 'four-card$i')));
      }
    }
    overlays
      ..add(_handText(page.titleRect, page.title, _hand(page.titleRect.height * 0.8 * _mm, BookPalette.butter),
          _seed(page.diaryId, 'four-title')))
      ..add(_text(page.infoRect, page.infoText, _label(9, BookPalette.onNavyCaption)));
    final lineRect = page.lineRect;
    if (lineRect != null && page.line != null) {
      overlays.add(_handText(lineRect, page.line!, _hand(page.lineEmMm * _mm, BookPalette.polaroidWhite),
          _seed(page.diaryId, 'four-line')));
    }
  }

  // ── 사진관형(photoStrip) ──

  PdfColor _stripTone(StripTone tone) => switch (tone) {
    StripTone.butter => BookPalette.stripButter,
    StripTone.blue => BookPalette.stripBlue,
    StripTone.cream => BookPalette.cream,
    StripTone.mint => BookPalette.stripMint,
  };

  PdfColor _doodleColor(DoodleTone tone) => switch (tone) {
    DoodleTone.navy => BookPalette.navy,
    DoodleTone.butter => BookPalette.butterDeep,
    DoodleTone.blue => BookPalette.stickerBlue,
  };

  /// 틀 기준 위치로 옮긴 위젯.
  pw.Widget _relAt(MmRect r, MmRect frame, pw.Widget child) => pw.Positioned(
    left: (r.x - frame.x) * _mm,
    top: (r.y - frame.y) * _mm,
    child: pw.SizedBox(width: r.width * _mm, height: r.height * _mm, child: child),
  );

  pw.Widget _fit(pw.Widget child) => pw.FittedBox(fit: pw.BoxFit.scaleDown, child: child);

  /// 손그림 낙서 — 하트(선) 또는 반짝이(+), [ox]/[oy]만큼 옮긴 좌표(틀 기준)로.
  void _doodle(_MmCanvas c, Doodle d, double ox, double oy) {
    final a = d.rotationDeg * math.pi / 180;
    final s = d.sizeMm;
    final cx = d.centerX - ox;
    final cy = d.centerY - oy;
    (double, double) at(double dx, double dy) =>
        (cx + dx * math.cos(a) - dy * math.sin(a), cy + dx * math.sin(a) + dy * math.cos(a));
    final color = _doodleColor(d.tone);
    c.g
      ..setLineCap(PdfLineCap.round)
      ..setLineJoin(PdfLineJoin.round);
    switch (d.kind) {
      case DoodleKind.heart:
        final tip = at(0, 0.4 * s);
        final top = at(0, -0.16 * s);
        final l1 = at(-0.56 * s, 0.04 * s);
        final l2 = at(-0.46 * s, -0.48 * s);
        final r1 = at(0.46 * s, -0.48 * s);
        final r2 = at(0.56 * s, 0.04 * s);
        c.moveTo(tip.$1, tip.$2);
        c.curveTo(l1.$1, l1.$2, l2.$1, l2.$2, top.$1, top.$2);
        c.curveTo(r1.$1, r1.$2, r2.$1, r2.$2, tip.$1, tip.$2);
        c.stroke(color, math.max(0.35, s * 0.1));
      case DoodleKind.sparkle:
        final arm = s / 2;
        final (x1, y1) = at(-arm, 0);
        final (x2, y2) = at(arm, 0);
        final (x3, y3) = at(0, -arm);
        final (x4, y4) = at(0, arm);
        c.line(x1, y1, x2, y2);
        c.line(x3, y3, x4, y4);
        c.stroke(color, s * 0.15);
    }
    c.g
      ..setLineCap(PdfLineCap.butt)
      ..setLineJoin(PdfLineJoin.miter);
  }

  /// 사진관형 — 회백색 종이 위 흰 인화지(기울임·옅은 그림자), 같은 띠 두 줄, 가운데 자르는
  /// 점선, 컷 모서리 낙서, 띠 아래 손글씨 제목·날짜, 위 가운데 마스킹테이프.
  void _photoStrip(
    PhotoStripPage page,
    DiaryPageCanvas canvas,
    List<void Function(_MmCanvas)> painters,
    List<pw.Widget> overlays,
    List<void Function(_MmCanvas)> tops,
  ) {
    painters.add((c) => c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.stripPaper));
    final f = page.paper;
    final cuts = [for (final lane in page.lanes) ...lane.cuts];
    // 두 띠가 같은 사진을 쓰니 한 번만 읽는다.
    final images = <String, pw.ImageProvider?>{};
    for (final cut in page.lanes.first.cuts) {
      final id = cut.photo?.photo.id;
      if (id != null) images[id] = _loadImage(id);
    }

    final children = <pw.Widget>[];
    for (final cut in cuts) {
      final slot = cut.photo;
      if (slot != null) {
        final image = images[slot.photo.id];
        if (image != null) {
          children.add(pw.Positioned(
            left: (slot.rect.x - f.x) * _mm,
            top: (slot.rect.y - f.y) * _mm,
            child: _photoContent(slot, 0, preloaded: image),
          ));
        }
      }
      final date = cut.dateCard;
      if (date != null) {
        final r = date.rect;
        children
          ..add(_relAt(MmRect(r.x, r.y + r.height * 0.14, r.width, r.height * 0.14), f,
              _fit(pw.Text(date.year, style: _label(7.5, BookPalette.navy)))))
          ..add(_relAt(MmRect(r.x + 4, r.y + r.height * 0.3, r.width - 8, r.height * 0.36), f,
              _fit(_handRun(date.date, _hand(r.height * 0.36 * _mm, BookPalette.navy), _seed(page.diaryId, 'strip-date')))));
      }
      final text = cut.textCard;
      if (text != null && text.lines.isNotEmpty) {
        final r = text.rect;
        const pad = PhotoStripMetrics.textCardPad;
        final lineH = text.emMm * 1.3;
        final top = r.y + (r.height - lineH * text.lines.length) / 2;
        for (final (i, line) in text.lines.indexed) {
          children.add(_relAt(MmRect(r.x + pad, top + lineH * i, r.width - pad * 2, lineH), f,
              _fit(_handRun(line, _hand(text.emMm * _mm, BookPalette.pencil), _seed(page.diaryId, 'strip-card$i')))));
        }
      }
    }
    for (final lane in page.lanes) {
      if (page.title.isNotEmpty) {
        children.add(_relAt(lane.titleRect, f,
            _fit(_handRun(page.title, _hand(page.titleEmMm * _mm, BookPalette.navy), _seed(page.diaryId, 'strip-title')))));
      }
      children.add(_relAt(lane.dateRect, f, _fit(pw.Text(page.dateText, style: _label(8, BookPalette.muted)))));
    }
    // 낙서는 사진 위(컷 모서리)에 — 틀 안 맨 위 층.
    children.add(pw.CustomPaint(
      size: PdfPoint(f.width * _mm, f.height * _mm),
      painter: (g, size) {
        final c = _MmCanvas(g, f.height);
        for (final cut in cuts) {
          for (final d in cut.doodles) {
            _doodle(c, d, f.x, f.y);
          }
        }
      },
    ));

    overlays.add(_tiltedGroup(f, page.rotationDeg, (c, w, h) {
      c.withOpacity(kTemplateShadowOpacity, () {
        c.fillRect(MmRect(0.8, 1.2, w, h), BookPalette.shadow);
      });
      c.fillRect(MmRect(0, 0, w, h), BookPalette.polaroidWhite);
      c.g.drawRect(c.x(0), c.y(h), w * _mm, h * _mm);
      c.stroke(BookPalette.polaroidEdge, 0.15);
      // 가운데 자르는 점선.
      final x = page.cutLineX - f.x;
      c.g.setLineDashPattern([1.4 * _mm, 1.2 * _mm]);
      c.line(x, page.cutLineTop - f.y, x, page.cutLineBottom - f.y);
      c.stroke(BookPalette.cutLine, 0.22);
      c.g.setLineDashPattern();
      for (final cut in cuts) {
        final r = MmRect(cut.rect.x - f.x, cut.rect.y - f.y, cut.rect.width, cut.rect.height);
        c.fillRect(r, cut.dateCard != null || cut.textCard != null ? BookPalette.cream : _stripTone(cut.tone));
        final icon = cut.dateCard?.weatherIcon;
        if (icon != null) {
          _lineWeatherIcon(
            c,
            WeatherIconSlot(weather: icon.weather, centerX: icon.centerX - f.x, centerY: icon.centerY - f.y, sizeMm: icon.sizeMm),
            BookPalette.navy,
          );
        }
      }
    }, children));

    tops.add((c) => _tape(c, page.tape, _seed(page.diaryId, 'strip-tape')));
  }

  // ── 선으로 그린 날씨 아이콘(양식용) ──

  void _lineWeatherIcon(_MmCanvas c, WeatherIconSlot icon, PdfColor color) {
    final cx = icon.centerX;
    final cy = icon.centerY;
    final s = icon.sizeMm;
    const w = 0.3;
    c.g.setLineCap(PdfLineCap.round);
    void lineSun(double x, double y, double size) {
      final r = size * 0.22;
      c.circle(x, y, r);
      for (var i = 0; i < 8; i++) {
        final a = math.pi / 4 * i;
        c.line(x + r * 1.45 * math.cos(a), y + r * 1.45 * math.sin(a), x + r * 2.05 * math.cos(a), y + r * 2.05 * math.sin(a));
      }
      c.stroke(color, w);
    }

    switch (icon.weather) {
      case BookWeather.sunny:
        lineSun(cx, cy, s);
      case BookWeather.partlyCloudy:
        lineSun(cx - s * 0.2, cy - s * 0.18, s * 0.66);
        _cloudOutline(c, cx + s * 0.1, cy + s * 0.12, s * 0.78);
        c.stroke(color, w);
      case BookWeather.cloudy:
        _cloudOutline(c, cx, cy, s);
        c.stroke(color, w);
      case BookWeather.rainy:
        _cloudOutline(c, cx, cy - s * 0.12, s * 0.9);
        for (final dx in [-0.2, 0.0, 0.2]) {
          c.line(cx + dx * s, cy + s * 0.25, cx + dx * s - s * 0.07, cy + s * 0.42);
        }
        c.stroke(color, w);
      case BookWeather.snowy:
        final r = s * 0.42;
        for (var i = 0; i < 3; i++) {
          final a = math.pi / 3 * i + math.pi / 2;
          c.line(cx - r * math.cos(a), cy - r * math.sin(a), cx + r * math.cos(a), cy + r * math.sin(a));
        }
        c.stroke(color, w);
    }
    c.g.setLineCap(PdfLineCap.butt);
  }

  /// 구름 윤곽(닫힌 곡선).
  void _cloudOutline(_MmCanvas c, double cx, double cy, double s) {
    final base = cy + s * 0.2;
    c
      ..moveTo(cx - s * 0.36, base)
      ..curveTo(cx - s * 0.56, base, cx - s * 0.56, cy - s * 0.06, cx - s * 0.32, cy - s * 0.05)
      ..curveTo(cx - s * 0.3, cy - s * 0.36, cx + s * 0.06, cy - s * 0.4, cx + s * 0.1, cy - s * 0.14)
      ..curveTo(cx + s * 0.22, cy - s * 0.28, cx + s * 0.52, cy - s * 0.18, cx + s * 0.42, cy + s * 0.04)
      ..curveTo(cx + s * 0.58, cy + s * 0.07, cx + s * 0.55, base, cx + s * 0.36, base);
    c.g.closePath();
  }

  // ── 날씨 아이콘(벡터) ────────────────────────────────────────────────

  /// [sunColor]: "구름 조금"의 해 색 — 양식 장식에서는 네이비(주황 계열 없이).
  void _weatherIcon(_MmCanvas c, WeatherIconSlot icon, {PdfColor sunColor = BookPalette.sun}) {
    final cx = icon.centerX;
    final cy = icon.centerY;
    final s = icon.sizeMm;
    switch (icon.weather) {
      case BookWeather.sunny:
        _sun(c, cx, cy, s, BookPalette.navy);
      case BookWeather.partlyCloudy:
        _sun(c, cx - s * 0.18, cy - s * 0.15, s * 0.7, sunColor);
        _cloud(c, cx + s * 0.08, cy + s * 0.12, s * 0.8, BookPalette.cloud);
      case BookWeather.cloudy:
        _cloud(c, cx, cy, s, BookPalette.cloud);
      case BookWeather.rainy:
        _umbrella(c, cx, cy, s);
      case BookWeather.snowy:
        final r = s * 0.42;
        for (var i = 0; i < 3; i++) {
          final a = math.pi / 3 * i + math.pi / 2;
          c.line(cx - r * math.cos(a), cy - r * math.sin(a), cx + r * math.cos(a), cy + r * math.sin(a));
        }
        c.stroke(BookPalette.snow, 0.35);
    }
  }

  void _sun(_MmCanvas c, double cx, double cy, double s, PdfColor color) {
    final r = s * 0.2;
    c.circle(cx, cy, r);
    c.fill(color);
    for (var i = 0; i < 8; i++) {
      final a = math.pi / 4 * i;
      c.line(
        cx + r * 1.5 * math.cos(a),
        cy + r * 1.5 * math.sin(a),
        cx + r * 2.2 * math.cos(a),
        cy + r * 2.2 * math.sin(a),
      );
    }
    c.stroke(color, 0.3);
  }

  void _cloud(_MmCanvas c, double cx, double cy, double s, PdfColor color) {
    final u = s / 4;
    c
      ..circle(cx - u * 0.9, cy + u * 0.3, u * 0.8)
      ..circle(cx, cy - u * 0.2, u * 1.1)
      ..circle(cx + u * 1.0, cy + u * 0.35, u * 0.75);
    c.g.drawRect(c.x(cx - u * 0.9), c.y(cy + u * 1.1), u * 1.9 * _mm, u * 0.8 * _mm);
    c.fill(color);
  }

  void _umbrella(_MmCanvas c, double cx, double cy, double s) {
    final r = s * 0.45;
    const k = 0.5523;
    final top = cy - r * 0.35;
    c
      ..moveTo(cx - r, top + r * 0.6)
      ..curveTo(cx - r, top + r * 0.6 - k * r, cx - k * r, top - r * 0.4, cx, top - r * 0.4)
      ..curveTo(cx + k * r, top - r * 0.4, cx + r, top + r * 0.6 - k * r, cx + r, top + r * 0.6);
    c.g.closePath();
    c.fill(BookPalette.navy);
    c.line(cx, top + r * 0.6, cx, cy + r * 0.9);
    c.line(cx, cy + r * 0.9, cx - r * 0.3, cy + r * 0.9);
    c.stroke(BookPalette.navy, 0.3);
  }
}
