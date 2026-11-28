import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../book_input.dart';
import '../book_layout.dart';
import '../book_spec.dart';
import '../page_templates.dart';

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

  // ── 일기 한 장 양식(6차) — 빨강·주황 계열 없이 네이비·버터·크림·모래 ──────

  /// 폴라로이드형 바탕 모래색 종이와 그 점무늬.
  static const sand = PdfColor.fromInt(0xFFF3EADB);
  static const sandDot = PdfColor.fromInt(0xFFE8DBC3);

  /// 폴라로이드 흰 틀과 아주 옅은 둘레선(그림자 없음).
  static const polaroidWhite = PdfColor.fromInt(0xFFFFFFFC);
  static const polaroidEdge = PdfColor.fromInt(0xFFE2D6C0);

  /// 마스킹테이프 — 버터색(앱 butter #FFE58A)을 흰 바탕에 옅게 얹은 느낌의 단색.
  static const tape = PdfColor.fromInt(0xFFFFEBA8);
  static const tapeEdge = PdfColor.fromInt(0xFFF3DC8E);

  /// 발자국 — 바탕보다 조금 진한 옅은 모래색.
  static const paw = PdfColor.fromInt(0xFFE1D1B3);

  /// 앱 토큰 butter / onNavyCaption (네컷형 제목·작은 글자).
  static const butter = PdfColor.fromInt(0xFFFFE58A);
  static const onNavyCaption = PdfColor.fromInt(0xFFD6E2F3);

  /// 양식 장식에 쓰는 색 전부(테스트가 빨강·주황 계열이 없는지 확인한다).
  static const templateColors = [
    navy,
    navyLight,
    cream,
    creamFrame,
    sand,
    sandDot,
    polaroidWhite,
    polaroidEdge,
    tape,
    tapeEdge,
    paw,
    butter,
    onNavyCaption,
    cloud,
    snow,
    ink,
    muted,
    placeholder,
    shareFooter,
  ];
}

const double _mm = PdfPageFormat.mm;

/// 렌더러 버전 — 그리는 방식이 바뀌면 올려서 캐시된 미리보기를 무효화한다.
const int kBookRendererVersion = 5;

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
  final format = canvas == null
      ? PdfPageFormat(spec.widthMm * _mm, spec.heightMm * _mm, marginAll: 0)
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
          final widget = r.onCanvas(page, canvas);
          onProgress?.call(page.pageNumber, total);
          return widget;
        },
      ),
    );
  }
  return doc.save();
}

/// 처음부터 3:4 판 좌표로 배치되는 양식 쪽(폴라로이드형·네컷형).
bool isTemplatePage(BookPage page) => page is PolaroidPage || page is FourCutPage;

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

  pw.Widget _photoContent(PhotoSlot slot, double radiusMm) {
    final w = slot.rect.width * _mm;
    final h = slot.rect.height * _mm;
    pw.Widget content;
    final bytes = loadPhoto(slot.photo.id);
    pw.ImageProvider? image;
    if (bytes != null) {
      try {
        image = pw.MemoryImage(bytes);
      } catch (_) {
        image = null;
      }
    }
    if (image == null) {
      content = pw.Container(color: BookPalette.placeholder);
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

  // ── 일기 한 장 양식(6차) ───────────────────────────────────────────

  /// 3:4 판 좌표로 배치된 양식 쪽 — 공유 이미지면 판 안쪽 하단(안전 영역 안)에
  /// "펫클로 만든 그림일기"를 작고 옅게.
  pw.Widget templatePage(BookPage page, DiaryPageCanvas canvas) {
    final painters = <void Function(_MmCanvas)>[];
    final overlays = <pw.Widget>[];
    var footerColor = BookPalette.shareFooter;
    switch (page) {
      case PolaroidPage():
        _polaroid(page, canvas, painters, overlays);
      case FourCutPage():
        _fourCut(page, canvas, painters, overlays);
        // 네이비 바탕 위라 회색 대신 옅은 네이비(onNavyCaption 60%를 네이비에 섞은 색).
        footerColor = BookPalette.navyLight;
      default:
        throw StateError('not a template page: ${page.runtimeType}');
    }
    if (shareFooter != null) {
      final footerRect = MmRect(canvas.safeMm, canvas.heightMm - canvas.safeMm - 5, canvas.widthMm - canvas.safeMm * 2, 5);
      overlays.add(_text(footerRect, shareFooter!, _label(kShareFooterFontPt, footerColor)));
    }
    return pw.Stack(
      fit: pw.StackFit.expand,
      children: [
        pw.CustomPaint(
          size: PdfPoint(canvas.widthMm * _mm, canvas.heightMm * _mm),
          painter: (g, size) {
            final c = _MmCanvas(g, canvas.heightMm);
            for (final paint in painters) {
              paint(c);
            }
          },
        ),
        ...overlays,
      ],
    );
  }

  void _polaroid(
    PolaroidPage page,
    DiaryPageCanvas canvas,
    List<void Function(_MmCanvas)> painters,
    List<pw.Widget> overlays,
  ) {
    painters.add((c) {
      c.fillRect(MmRect(0, 0, canvas.widthMm, canvas.heightMm), BookPalette.sand);
      const step = 4.0;
      for (var y = step / 2; y < canvas.heightMm; y += step) {
        for (var x = step / 2; x < canvas.widthMm; x += step) {
          c.circle(x, y, 0.16);
        }
      }
      c.fill(BookPalette.sandDot);
      for (final paw in page.paws) {
        _pawPrint(c, paw);
      }
      // 날짜 도장 — 네이비 원 테두리(겹선).
      final st = page.stampRect;
      c.circle(st.centerX, st.centerY, st.width / 2);
      c.stroke(BookPalette.navy, 0.55);
      c.circle(st.centerX, st.centerY, st.width / 2 - 1.3);
      c.stroke(BookPalette.navy, 0.22);
      final icon = page.weatherIcon;
      if (icon != null) _weatherIcon(c, icon, sunColor: BookPalette.navy);
    });
    final st = page.stampRect;
    overlays
      ..add(_text(MmRect(st.x + 3, st.y + st.height * 0.2, st.width - 6, st.height * 0.24), page.stampYear,
          _label(7, BookPalette.navy)))
      ..add(_text(MmRect(st.x + 2.5, st.y + st.height * 0.46, st.width - 5, st.height * 0.32), page.stampDate,
          _label(11, BookPalette.navy)));
    for (final card in page.cards) {
      overlays.add(_polaroidCard(card));
    }
  }

  /// 폴라로이드 한 장 — 틀·사진·캡션·테이프를 틀 기준 좌표로 그리고 틀 가운데를
  /// 중심으로 통째로 기울인다(엔진 각도는 시계 방향 +, pdf는 반시계 +).
  pw.Widget _polaroidCard(PolaroidCard card) {
    final f = card.frame;
    pw.Widget rel(MmRect r, pw.Widget child) => pw.Positioned(
      left: (r.x - f.x) * _mm,
      top: (r.y - f.y) * _mm,
      child: pw.SizedBox(width: r.width * _mm, height: r.height * _mm, child: child),
    );
    final children = <pw.Widget>[
      pw.CustomPaint(
        size: PdfPoint(f.width * _mm, f.height * _mm),
        painter: (g, size) {
          final c = _MmCanvas(g, f.height);
          c.roundRect(MmRect(0, 0, f.width, f.height), 1.0,
              fill: BookPalette.polaroidWhite, stroke: BookPalette.polaroidEdge, strokeMm: 0.25);
        },
      ),
      rel(card.photo.rect, _photoContent(card.photo, 0.4)),
    ];
    final caption = card.captionRect;
    if (caption != null && card.captionLines.isNotEmpty) {
      // 줄 높이는 칸을 최대 줄 수로 나눈 값, 줄이 적으면 칸 안에서 세로 가운데.
      final lineH = caption.height / PolaroidMetrics.captionMaxLines;
      final top = caption.y + (caption.height - lineH * card.captionLines.length) / 2;
      for (final (i, line) in card.captionLines.indexed) {
        children.add(rel(
          MmRect(caption.x, top + lineH * i, caption.width, lineH),
          pw.FittedBox(
            fit: pw.BoxFit.scaleDown,
            child: pw.Text(line, style: _hand(card.captionEmMm * _mm, BookPalette.ink)),
          ),
        ));
      }
    }
    final tape = card.tape;
    if (tape != null) {
      children.add(rel(
        tape,
        pw.CustomPaint(
          size: PdfPoint(tape.width * _mm, tape.height * _mm),
          painter: (g, size) {
            final c = _MmCanvas(g, tape.height);
            final w = tape.width;
            final h = tape.height;
            // 양 끝을 톱니처럼 살짝 뜯은 모양.
            c.moveTo(0, 0);
            c.lineTo(w, 0);
            for (var i = 0; i < 4; i++) {
              c.lineTo(w - (i.isEven ? 0.9 : 0), h * (i + 1) / 4);
            }
            c.lineTo(0, h);
            for (var i = 3; i >= 0; i--) {
              c.lineTo(i.isEven ? 0.9 : 0, h * i / 4);
            }
            c.g.closePath();
            c.fill(BookPalette.tape);
            c.g.drawRect(c.x(0), c.y(h), w * _mm, h * _mm);
            c.stroke(BookPalette.tapeEdge, 0.15);
          },
        ),
      ));
    }
    return pw.Positioned(
      left: f.x * _mm,
      top: f.y * _mm,
      child: pw.SizedBox(
        width: f.width * _mm,
        height: f.height * _mm,
        child: pw.Transform.rotate(
          angle: -card.rotationDeg * math.pi / 180,
          child: pw.Stack(overflow: pw.Overflow.visible, children: children),
        ),
      ),
    );
  }

  /// 네컷형 — 네이비 바탕, 사진 칸(둥근 모서리), 크림색 날짜·글 카드, 아래 띠 글자.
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
        c.roundRect(slot.rect, 1.5, fill: BookPalette.placeholder);
      }
      if (date != null) {
        c.roundRect(date.rect, 1.5, fill: BookPalette.cream);
        final icon = date.weatherIcon;
        if (icon != null) _weatherIcon(c, icon, sunColor: BookPalette.navy);
      }
      if (textCard != null) c.roundRect(textCard.rect, 1.5, fill: BookPalette.cream);
    });
    for (final slot in page.photos) {
      overlays.add(_photo(slot, 1.5));
    }
    if (date != null) {
      final r = date.rect;
      overlays
        ..add(_text(MmRect(r.x, r.y + r.height * 0.14, r.width, r.height * 0.14), date.year, _label(8, BookPalette.navy)))
        ..add(_text(MmRect(r.x + 4, r.y + r.height * 0.3, r.width - 8, r.height * 0.36), date.date,
            _hand(r.height * 0.36 * _mm, BookPalette.navy)));
    }
    if (textCard != null) {
      final r = textCard.rect;
      const pad = FourCutMetrics.textCardPad;
      final lineH = textCard.emMm * 1.3;
      final top = r.y + (r.height - lineH * textCard.lines.length) / 2;
      for (final (i, line) in textCard.lines.indexed) {
        overlays.add(_text(MmRect(r.x + pad, top + lineH * i, r.width - pad * 2, lineH), line,
            _hand(textCard.emMm * _mm, BookPalette.ink)));
      }
    }
    overlays
      ..add(_text(page.titleRect, page.title, _hand(page.titleRect.height * 0.8 * _mm, BookPalette.butter)))
      ..add(_text(page.infoRect, page.infoText, _label(9, BookPalette.onNavyCaption)));
    final lineRect = page.lineRect;
    if (lineRect != null && page.line != null) {
      overlays.add(_text(lineRect, page.line!, _hand(page.lineEmMm * _mm, BookPalette.cream)));
    }
  }

  /// 작은 발자국 — 발바닥 하나 + 발가락 넷(벡터).
  void _pawPrint(_MmCanvas c, PawPrint paw) {
    final s = paw.sizeMm;
    final a = paw.rotationDeg * math.pi / 180;
    (double, double) at(double dx, double dy) =>
        (paw.centerX + dx * math.cos(a) - dy * math.sin(a), paw.centerY + dx * math.sin(a) + dy * math.cos(a));
    final (px, py) = at(0, s * 0.18);
    c.ellipse(px, py, s * 0.30, s * 0.25);
    for (final (dx, dy, r) in [
      (-s * 0.34, -s * 0.12, s * 0.12),
      (-s * 0.13, -s * 0.33, s * 0.13),
      (s * 0.13, -s * 0.33, s * 0.13),
      (s * 0.34, -s * 0.12, s * 0.12),
    ]) {
      final (tx, ty) = at(dx, dy);
      c.circle(tx, ty, r);
    }
    c.fill(BookPalette.paw);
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
