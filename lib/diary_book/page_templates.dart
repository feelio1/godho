/// 일기 한 장 보기·공유의 양식과 3:4 판(6차 업데이트 M-1) — 순수 Dart.
///
/// 책(PDF 미리보기·인쇄 파일)은 계속 공책형만 쓴다. 이 양식들은 일기 한 편을
/// 그림일기 장 한 장으로 보여 주고 공유할 때만 쓴다.
library;

import 'dart:math' as math;

import 'book_input.dart';
import 'book_layout.dart';
import 'book_spec.dart';
import 'book_text.dart';
import 'manuscript.dart';
import 'photo_slots.dart';
import 'seeded.dart';

/// 그림일기 장 양식 — 공책형(책과 같은 쪽)·폴라로이드형(화면 이름 "사진카드")·네컷형·
/// 사진관형(코드 이름 photoStrip, 셀프사진관 네컷 인화지 — 세로 띠 2줄).
enum DiaryPageTemplate { notebook, polaroid, fourCut, photoStrip }

/// 양식 고르기 칩 순서 — 사진관 / 네컷 / 사진카드 / 공책.
const List<DiaryPageTemplate> kDiaryPageTemplateChipOrder = [
  DiaryPageTemplate.photoStrip,
  DiaryPageTemplate.fourCut,
  DiaryPageTemplate.polaroid,
  DiaryPageTemplate.notebook,
];

/// 그 양식을 고를 수 있는 최소 사진 수 — 공책형 0, 폴라로이드형 1, 네컷형·사진관형 2.
int diaryPageTemplateMinPhotos(DiaryPageTemplate template) => switch (template) {
      DiaryPageTemplate.notebook => 0,
      DiaryPageTemplate.polaroid => 1,
      DiaryPageTemplate.fourCut => 2,
      DiaryPageTemplate.photoStrip => 2,
    };

/// 제목에 반려동물 이름을 쓰는 양식(네컷형·사진관형) — 캐시 키·화면이 이때만 이름을 넘긴다.
bool diaryPageTemplateUsesPetName(DiaryPageTemplate template) =>
    template == DiaryPageTemplate.fourCut || template == DiaryPageTemplate.photoStrip;

bool diaryPageTemplateAvailable(DiaryPageTemplate template, int photoCount) =>
    photoCount >= diaryPageTemplateMinPhotos(template);

/// 일기 한 장 보기·공유 이미지의 판 — 가로:세로 3:4(인스타그램 그리드에서 잘리지
/// 않게). 공유 이미지는 가로 1080px로 뽑아 1080×1440이 된다.
class DiaryPageCanvas {
  final double widthMm;
  final double heightMm;

  /// 사진·글·날짜 같은 중요한 요소는 이 안쪽에만 둔다.
  final double safeMm;

  const DiaryPageCanvas({required this.widthMm, required this.heightMm, required this.safeMm});

  /// 캐시 키에 쓰는 안정적인 문자열.
  String get cacheKey => 'canvas$widthMm×$heightMm/s$safeMm';
}

/// 기본 판: 168×224mm(3:4), 안전 여백 10mm — A5 쪽(148×210)이 가운데에 앉으면
/// 좌우 10mm·위아래 7mm가 남는다.
const DiaryPageCanvas kDiaryPageCanvas = DiaryPageCanvas(widthMm: 168, heightMm: 224, safeMm: 10);

/// 공책형: 책과 같은 A5 쪽을 3:4 판 가운데에 앉힌 자리(판 기준 mm).
MmRect notebookPageRect(BookSpec spec, DiaryPageCanvas canvas) => MmRect(
      (canvas.widthMm - spec.widthMm) / 2,
      (canvas.heightMm - spec.heightMm) / 2,
      spec.widthMm,
      spec.heightMm,
    );

// ── 손글씨 줄 나누기(엔진은 글꼴을 볼 수 없어 글자 폭을 추정한다) ─────────────

/// 손글씨(나눔손글씨 펜) 한 글자 폭 추정(em) — 실측(한글 0.53~0.67em,
/// 영문·숫자 0.34~0.38em, 공백 0.28em)보다 조금 넉넉하게 잡아 줄이 넘치지 않게
/// 한다. 렌더러는 그래도 넘치는 줄을 살짝 줄여 그린다(안전장치).
double handGlyphEm(int rune) {
  if (rune == 0x20) return 0.30;
  final asciiAlnum = (rune >= 0x30 && rune <= 0x39) || (rune >= 0x41 && rune <= 0x5A) || (rune >= 0x61 && rune <= 0x7A);
  if (asciiAlnum) return 0.40;
  if (rune < 0x80) return 0.36;
  return 0.68;
}

const String kTextEllipsis = '…';
const double _ellipsisEm = 0.94;

double handTextEm(String text) => text.runes.fold(0.0, (sum, r) => sum + handGlyphEm(r));

/// 줄 나누기 결과 — [truncated]면 마지막 줄 끝에 "…"를 붙였다.
class WrappedText {
  final List<String> lines;
  final bool truncated;

  const WrappedText(this.lines, {this.truncated = false});
}

/// [text]를 한 줄 [maxEm] 폭으로 최대 [maxLines]줄까지 나눈다 — 줄바꿈·연속 공백은
/// 공백 하나로 모으고, 줄이 넘치면 그 줄 안의 마지막 공백(낱말 경계)에서 끊는다
/// (공백이 없으면 글자 단위). 다 못 넣으면 마지막 줄을 줄여 끝에 "…"를 붙인다.
WrappedText wrapHandText(String text, {required double maxEm, required int maxLines}) {
  final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (normalized.isEmpty || maxLines <= 0) return const WrappedText([]);
  final runes = normalized.runes.toList();
  final lines = <String>[];
  var i = 0;
  while (i < runes.length && lines.length < maxLines) {
    // 줄 맨 앞 공백은 버린다.
    while (i < runes.length && runes[i] == 0x20) {
      i++;
    }
    if (i >= runes.length) break;
    var width = 0.0;
    var end = i;
    while (end < runes.length && width + handGlyphEm(runes[end]) <= maxEm) {
      width += handGlyphEm(runes[end]);
      end++;
    }
    if (end == i) end = i + 1; // 한 글자도 안 들어가는 폭이면 한 글자는 넣는다.
    if (end < runes.length && runes[end] != 0x20) {
      // 낱말 가운데서 끊기면 마지막 공백까지만(그 공백이 줄의 40%보다 앞이면 줄이
      // 너무 짧아지니 그냥 글자 단위).
      final lastSpace = runes.sublist(i, end).lastIndexOf(0x20);
      if (lastSpace > 0 && lastSpace >= (end - i) * 0.4) end = i + lastSpace;
    }
    lines.add(String.fromCharCodes(runes.sublist(i, end)).trimRight());
    i = end;
  }
  while (i < runes.length && runes[i] == 0x20) {
    i++;
  }
  if (i >= runes.length) return WrappedText(lines);
  // 남은 글이 있다 — 마지막 줄을 "…"가 들어가게 줄인다.
  var last = lines.removeLast().runes.toList();
  while (last.isNotEmpty && handTextEm(String.fromCharCodes(last)) + _ellipsisEm > maxEm) {
    last.removeLast();
  }
  final trimmed = String.fromCharCodes(last).trimRight();
  lines.add('$trimmed$kTextEllipsis');
  return WrappedText(lines, truncated: true);
}

// ── 기울인 사각형(장식이 사진·글을 가리지 않는지 확인용) ─────────────────────

/// [rect]를 ([cx], [cy]) 중심으로 [deg]도(시계 방향 +) 돌렸을 때의 외접 사각형.
MmRect rotatedBounds(MmRect rect, double deg, double cx, double cy) {
  final a = deg * math.pi / 180;
  final cosA = math.cos(a);
  final sinA = math.sin(a);
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final (x, y) in [(rect.x, rect.y), (rect.right, rect.y), (rect.x, rect.bottom), (rect.right, rect.bottom)]) {
    final dx = x - cx;
    final dy = y - cy;
    final rx = cx + dx * cosA - dy * sinA;
    final ry = cy + dx * sinA + dy * cosA;
    minX = math.min(minX, rx);
    minY = math.min(minY, ry);
    maxX = math.max(maxX, rx);
    maxY = math.max(maxY, ry);
  }
  return MmRect(minX, minY, maxX - minX, maxY - minY);
}

bool rectsOverlap(MmRect a, MmRect b) => a.x < b.right && b.x < a.right && a.y < b.bottom && b.y < a.bottom;

/// 도장 날짜("11.29").
String stampDateLabel(DateTime d) =>
    '${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

// ── 공책형(공유·화면용) 배치(6차-2 P-1) ──────────────────────────────────────

/// [layoutSingleDiary]의 공책형 배치 — 책 쪽 그대로(기본, 책·이전 동작) 또는
/// 공유·화면 전용 3:4 장(원고지 8칸).
enum NotebookLayout { book, sheet }

class NotebookSheetMetrics {
  static const margin = 12.0;
  static const headerHeight = 13.5;
  static const headerDateFraction = 0.6;
  static const weatherLabelWidth = 9.0;
  static const activityGap = 3.5;
  static const activityRowHeight = 7.0;
  static const activityLabelWidth = 20.0;
  static const activityToPicture = 4.0;
  static const pictureBoxHeight = 70.0;
  static const pictureToGrid = 4.0;

  /// 원고지 칸 수 — 그림일기장처럼 칸이 적다.
  static const columns = 8;

  /// 원고지 아래 끝 = 판 아래에서 이만큼 위(하단 표시 띠와 여백).
  static const footerReserve = 17.0;
  static const continuationHeaderHeight = 8.0;
  static const continuationGap = 4.0;

  /// 사진 1장: 흰 테두리 인화 사진.
  static const printInsetX = 7.0;
  static const printInsetTop = 6.0;
  static const printInsetBottom = 6.0;
  static const printBorder = 1.8;
  static const printRotationDeg = 1.2;
  static const tapeLength = 24.0;
  static const tapeWidth = 7.5;
  static const tapeAngle = 32.0;
  static const tapeInsetX = 4.0;
}

const _weekdayChars = ['월', '화', '수', '목', '금', '토', '일'];

/// "2026 년 11 월 29 일 일 요일" — 숫자와 요일 글자는 손글씨, 나머지는 인쇄체.
List<DatePart> notebookDateParts(DateTime d) => [
      DatePart('${d.year}', handwritten: true),
      const DatePart('년', handwritten: false),
      DatePart('${d.month}', handwritten: true),
      const DatePart('월', handwritten: false),
      DatePart('${d.day}', handwritten: true),
      const DatePart('일', handwritten: false),
      DatePart(_weekdayChars[d.weekday - 1], handwritten: true),
      const DatePart('요일', handwritten: false),
    ];

/// 공책형(공유·화면용) — 3:4 판에 직접 배치한다. 책 쪽 배치와 따로다(책은 12칸 그대로).
List<BookPage> layoutNotebookSheet(BookDiaryEntry entry, {required DiaryPageCanvas canvas, double minPhotoDpi = 150}) {
  const m = NotebookSheetMetrics.margin;
  final w = canvas.widthMm - m * 2;
  const hh = NotebookSheetMetrics.headerHeight;
  final header = MmRect(m, m, w, hh);
  final dividerX = m + w * NotebookSheetMetrics.headerDateFraction;
  final dateRect = MmRect(m + 3, m, dividerX - m - 5, hh);
  final weatherLabelRect = MmRect(dividerX + 2.5, m, NotebookSheetMetrics.weatherLabelWidth, hh);
  final iconsLeft = weatherLabelRect.right + 1;
  final iconCell = (header.right - 2 - iconsLeft) / BookWeather.values.length;
  final iconSize = (iconCell - 1.6).clamp(3.0, 6.5).toDouble();
  final icons = [
    for (final (i, weather) in BookWeather.values.indexed)
      WeatherIconSlot(weather: weather, centerX: iconsLeft + iconCell * (i + 0.5), centerY: header.centerY, sizeMm: iconSize),
  ];
  WeatherMark? mark;
  if (entry.weather != null) {
    final slot = icons[entry.weather!.index];
    mark = WeatherMark(centerX: slot.centerX, centerY: slot.centerY, radiusMm: iconSize / 2 + 1.1);
  }

  final activityTop = header.bottom + NotebookSheetMetrics.activityGap;
  final labelRect = MmRect(m + 1, activityTop, NotebookSheetMetrics.activityLabelWidth, NotebookSheetMetrics.activityRowHeight);
  final textRect = MmRect(labelRect.right + 2, activityTop, w - NotebookSheetMetrics.activityLabelWidth - 3,
      NotebookSheetMetrics.activityRowHeight);
  final lineY = activityTop + NotebookSheetMetrics.activityRowHeight + 0.8;
  final contentTop = lineY + NotebookSheetMetrics.activityToPicture;

  final photos = entry.photos.take(kBookMaxPhotosPerPage).toList();
  MmRect? box;
  MmRect? printRect;
  final slots = <PhotoSlot>[];
  final tapes = <TapeStrip>[];
  var gridTop = contentTop;
  if (photos.isNotEmpty) {
    box = MmRect(m, contentTop, w, NotebookSheetMetrics.pictureBoxHeight);
    if (photos.length == 1) {
      printRect = MmRect(
        box.x + NotebookSheetMetrics.printInsetX,
        box.y + NotebookSheetMetrics.printInsetTop,
        box.width - NotebookSheetMetrics.printInsetX * 2,
        box.height - NotebookSheetMetrics.printInsetTop - NotebookSheetMetrics.printInsetBottom,
      );
      slots.add(buildPhotoSlot(photos.first, printRect.inset(NotebookSheetMetrics.printBorder), minDpi: minPhotoDpi));
      // 위 두 모서리(인화 사진 기울기 반영)에 버터색 테이프 — 모서리를 살짝 덮는다.
      for (final (cornerX, sign) in [(printRect.x, -1.0), (printRect.right, 1.0)]) {
        final (tx, ty) = rotatePoint(cornerX, printRect.y, NotebookSheetMetrics.printRotationDeg, printRect.centerX,
            printRect.centerY);
        tapes.add(TapeStrip(
          centerX: tx - sign * NotebookSheetMetrics.tapeInsetX,
          centerY: ty,
          length: NotebookSheetMetrics.tapeLength,
          width: NotebookSheetMetrics.tapeWidth,
          rotationDeg: sign * NotebookSheetMetrics.tapeAngle,
        ));
      }
    } else {
      final rects = photoSlotRects(box.inset(1.5), photos.length);
      for (final (i, rect) in rects.indexed) {
        slots.add(buildPhotoSlot(photos[i], rect, minDpi: minPhotoDpi));
      }
    }
    gridTop = box.bottom + NotebookSheetMetrics.pictureToGrid;
  }

  const cols = NotebookSheetMetrics.columns;
  final cell = w / cols;
  final bottomLimit = canvas.heightMm - NotebookSheetMetrics.footerReserve;
  int rowsFor(double top) {
    final rows = ((bottomLimit - top) / cell + 1e-9).floor();
    return rows < 1 ? 1 : rows;
  }

  final firstRows = rowsFor(gridTop);
  const contTop = m + NotebookSheetMetrics.continuationHeaderHeight + NotebookSheetMetrics.continuationGap;
  final contRows = rowsFor(contTop);
  final chunks = paginateManuscript(
    layoutManuscriptLines(entry.text, columns: cols),
    firstPageRows: firstRows,
    continuationRows: contRows,
    columns: cols,
  );
  ManuscriptGrid grid(double top, int rows, List<List<String>> cells) => ManuscriptGrid(
        rect: MmRect(m, top, cell * cols, cell * rows),
        cellMm: cell,
        columns: cols,
        rows: rows,
        cells: cells,
      );

  final pages = <BookPage>[
    NotebookSheetPage(
      pageNumber: 1,
      diaryId: entry.id,
      headerRect: header,
      headerDividerX: dividerX,
      dateRect: dateRect,
      dateParts: notebookDateParts(entry.date),
      weatherLabelRect: weatherLabelRect,
      weatherIcons: icons,
      weatherMark: mark,
      activityLabelRect: labelRect,
      activityTextRect: textRect,
      activityText: entry.activities.join(', '),
      activityLineStartX: textRect.x,
      activityLineEndX: header.right,
      activityLineY: lineY,
      pictureBox: box,
      photos: slots,
      printRect: printRect,
      printRotationDeg: printRect == null ? 0 : NotebookSheetMetrics.printRotationDeg,
      tapes: tapes,
      grid: grid(gridTop, firstRows, chunks.first),
    ),
  ];
  for (final cells in chunks.skip(1)) {
    pages.add(NotebookSheetContinuationPage(
      pageNumber: pages.length + 1,
      diaryId: entry.id,
      dateLabel: bookDateLabel(entry.date),
      headerRect: MmRect(m, m, w, NotebookSheetMetrics.continuationHeaderHeight),
      grid: grid(contTop, contRows, cells),
    ));
  }
  return pages;
}

/// ([x], [y])를 ([cx], [cy]) 중심으로 [deg]도(시계 방향 +) 돌린 점.
(double, double) rotatePoint(double x, double y, double deg, double cx, double cy) {
  final a = deg * math.pi / 180;
  return (cx + (x - cx) * math.cos(a) - (y - cy) * math.sin(a), cy + (x - cx) * math.sin(a) + (y - cy) * math.cos(a));
}

// ── 사진카드형(코드 이름 polaroid) 배치(6차-2 P-2) ───────────────────────────

class PolaroidMetrics {
  /// 즉석사진 비율 — 틀 54:86, 사진 칸 46:62(세로 약 3:4).
  static const frameWidth = 100.0;
  static const frameAspectHw = 86 / 54;
  static const photoWidthRatio = 46 / 54;
  static const photoAspectHw = 62 / 46;
  static const rotationDeg = -3.0;
  static const centerY = 95.0;
  static const captionInsetX = 7.0;
  static const captionHeight = 12.0;
  static const captionEmMm = 8.0;
  static const captionMaxLines = 1;
  static const stampRadius = 11.0;
}

PolaroidPage layoutPolaroidPage(BookDiaryEntry entry, {required DiaryPageCanvas canvas, double minPhotoDpi = 150}) {
  assert(entry.photos.isNotEmpty);
  const fw = PolaroidMetrics.frameWidth;
  const fh = fw * PolaroidMetrics.frameAspectHw;
  const pw = fw * PolaroidMetrics.photoWidthRatio;
  const ph = pw * PolaroidMetrics.photoAspectHw;
  const side = (fw - pw) / 2;
  final frame = MmRect(canvas.widthMm / 2 - fw / 2, PolaroidMetrics.centerY - fh / 2, fw, fh);
  final photoRect = MmRect(frame.x + side, frame.y + side, pw, ph);
  final bottomMargin = frame.bottom - photoRect.bottom;
  final captionRect = MmRect(
    frame.x + PolaroidMetrics.captionInsetX,
    photoRect.bottom + (bottomMargin - PolaroidMetrics.captionHeight) / 2,
    fw - PolaroidMetrics.captionInsetX * 2,
    PolaroidMetrics.captionHeight,
  );
  final maxEm = captionRect.width / PolaroidMetrics.captionEmMm;
  var fromActivities = false;
  var wrapped = wrapHandText(entry.text, maxEm: maxEm, maxLines: PolaroidMetrics.captionMaxLines);
  if (wrapped.lines.isEmpty && entry.activities.isNotEmpty) {
    fromActivities = true;
    wrapped = wrapHandText(entry.activities.join(' · '), maxEm: maxEm, maxLines: PolaroidMetrics.captionMaxLines);
  }

  const rot = PolaroidMetrics.rotationDeg;
  (double, double) onCard(double x, double y) => rotatePoint(x, y, rot, frame.centerX, frame.centerY);
  final (topX, topY) = onCard(frame.centerX, frame.y);
  final (cornerX, cornerY) = onCard(frame.right, frame.bottom);
  final tapes = [
    TapeStrip(centerX: topX, centerY: topY, length: 36, width: 10, rotationDeg: rot + 2),
    TapeStrip(centerX: cornerX - 3, centerY: cornerY - 3, length: 26, width: 8, rotationDeg: -50, striped: true),
  ];
  final stickers = [
    if (entry.weather != null)
      Sticker(
        kind: StickerKind.weather,
        weather: entry.weather,
        centerX: canvas.widthMm - canvas.safeMm - 11,
        centerY: canvas.safeMm + 13,
        sizeMm: 16,
        rotationDeg: 8,
      ),
    Sticker(kind: StickerKind.paw, centerX: canvas.safeMm + 13, centerY: canvas.heightMm - 40, sizeMm: 13, rotationDeg: -12),
    Sticker(kind: StickerKind.star, centerX: canvas.safeMm + 28, centerY: canvas.heightMm - 26, sizeMm: 10, rotationDeg: 10),
  ];
  const r = PolaroidMetrics.stampRadius;
  final stampCx = canvas.widthMm - canvas.safeMm - 24;
  final stampCy = canvas.heightMm - canvas.safeMm - 24;
  return PolaroidPage(
    pageNumber: 1,
    diaryId: entry.id,
    frame: frame,
    rotationDeg: rot,
    photo: buildPhotoSlot(entry.photos.first, photoRect, minDpi: minPhotoDpi),
    captionRect: wrapped.lines.isEmpty ? null : captionRect,
    captionLines: wrapped.lines,
    captionEmMm: PolaroidMetrics.captionEmMm,
    tapes: tapes,
    stickers: stickers,
    stampRect: MmRect(stampCx - r, stampCy - r, r * 2, r * 2),
    stampYear: '${entry.date.year}',
    stampDate: stampDateLabel(entry.date),
    captionFromActivities: fromActivities,
    captionTruncated: wrapped.truncated,
  );
}

// ── 네컷형 배치(6차 M-3) ───────────────────────────────────────────────────

class FourCutMetrics {
  static const padX = 12.0;
  static const gap = 4.0;

  /// 사진 칸 가로:세로 = 4:3.
  static const cellAspectHw = 3 / 4;
  static const titleHeight = 18.0;
  static const infoHeight = 7.0;
  static const lineHeight = 11.0;
  static const photosToTitle = 8.0;
  static const titleToInfo = 4.0;
  static const infoToLine = 4.0;
  static const infoToCard = 6.0;

  /// 사진 2장일 때 맨 아래 글(또는 날짜) 카드 높이.
  static const cardHeight = 38.0;

  /// 묶음(사진·제목·날짜·글)을 세로 가운데에 두는 범위의 아래 끝 — 판 아래에서
  /// 이만큼 위(하단 표시 띠와 그 위 여백을 비운다).
  static const groupBottomInset = 29.0;
  static const lineEmMm = 8.0;
  static const textCardEmMm = 8.5;
  static const textCardPad = 6.0;
  static const textCardMaxLines = 2;
  static const maxActivities = 3;
}

/// "{이름}의 {첫 번째 활동} 네컷" — 활동이 없으면 "하루", 이름이 없으면 "오늘".
String fourCutTitle(String petName, [List<String> activities = const []]) {
  final name = petName.trim().isEmpty ? '오늘' : petName.trim();
  final act = activities.isEmpty || activities.first.trim().isEmpty ? '하루' : activities.first.trim();
  return '$name의 $act 네컷';
}

/// 네컷형 — 사진·제목·날짜·글 묶음을 판 세로 가운데에 둔다.
/// - 4장 이상: 2×2 사진(앞 4장) → 제목 → 정보 줄 → 글 한 줄.
/// - 3장: 2×2(넷째 칸은 날짜 카드) → 제목 → 정보 줄 → 글 한 줄.
/// - 2장: 사진 한 줄 → 제목 → 정보 줄 → 글 카드(2줄, 글이 없으면 날짜 카드).
FourCutPage layoutFourCutPage(
  BookDiaryEntry entry, {
  required DiaryPageCanvas canvas,
  String petName = '',
  double minPhotoDpi = 150,
}) {
  assert(entry.photos.length >= 2);
  const padX = FourCutMetrics.padX;
  const gap = FourCutMetrics.gap;
  final w = canvas.widthMm - padX * 2;
  final cellW = (w - gap) / 2;
  final cellH = cellW * FourCutMetrics.cellAspectHw;
  final photos = entry.photos.take(4).toList();
  final count = photos.length;
  final twoRows = count >= 3;

  WeatherIconSlot? weatherAt(MmRect r) => entry.weather == null
      ? null
      : WeatherIconSlot(weather: entry.weather!, centerX: r.centerX, centerY: r.y + r.height * 0.8, sizeMm: 8);
  FourCutDateCard dateCardAt(MmRect r) =>
      FourCutDateCard(rect: r, year: '${entry.date.year}', date: stampDateLabel(entry.date), weatherIcon: weatherAt(r));

  // 글: 2장이면 맨 아래 카드(2줄), 아니면 정보 줄 아래 한 줄.
  var truncated = false;
  List<String> cardLines = const [];
  String? line;
  if (count == 2) {
    final maxEm = (w - FourCutMetrics.textCardPad * 2) / FourCutMetrics.textCardEmMm;
    final wrapped = wrapHandText(entry.text, maxEm: maxEm, maxLines: FourCutMetrics.textCardMaxLines);
    cardLines = wrapped.lines;
    truncated = wrapped.truncated;
  } else {
    final wrapped = wrapHandText(entry.text, maxEm: w / FourCutMetrics.lineEmMm, maxLines: 1);
    if (wrapped.lines.isNotEmpty) {
      line = wrapped.lines.single;
      truncated = wrapped.truncated;
    }
  }

  // 묶음 높이 → 세로 가운데 시작점.
  final photosHeight = twoRows ? cellH * 2 + gap : cellH;
  final tail = count == 2
      ? FourCutMetrics.infoToCard + FourCutMetrics.cardHeight
      : (line == null ? 0.0 : FourCutMetrics.infoToLine + FourCutMetrics.lineHeight);
  final groupHeight = photosHeight +
      FourCutMetrics.photosToTitle +
      FourCutMetrics.titleHeight +
      FourCutMetrics.titleToInfo +
      FourCutMetrics.infoHeight +
      tail;
  final areaTop = canvas.safeMm;
  final areaBottom = canvas.heightMm - FourCutMetrics.groupBottomInset;
  final top = areaTop + (areaBottom - areaTop - groupHeight) / 2;

  final cells = [
    MmRect(padX, top, cellW, cellH),
    MmRect(padX + cellW + gap, top, cellW, cellH),
    if (twoRows) ...[
      MmRect(padX, top + cellH + gap, cellW, cellH),
      MmRect(padX + cellW + gap, top + cellH + gap, cellW, cellH),
    ],
  ];
  final usedCells = count >= 4 ? 4 : (count == 3 ? 3 : 2);
  final slots = [for (var i = 0; i < usedCells; i++) buildPhotoSlot(photos[i], cells[i], minDpi: minPhotoDpi)];

  final titleRect = MmRect(padX, top + photosHeight + FourCutMetrics.photosToTitle, w, FourCutMetrics.titleHeight);
  final infoRect = MmRect(padX, titleRect.bottom + FourCutMetrics.titleToInfo, w, FourCutMetrics.infoHeight);

  FourCutDateCard? dateCard;
  FourCutTextCard? textCard;
  MmRect? lineRect;
  if (count == 3) {
    dateCard = dateCardAt(cells[3]);
  } else if (count == 2) {
    final card = MmRect(padX, infoRect.bottom + FourCutMetrics.infoToCard, w, FourCutMetrics.cardHeight);
    if (cardLines.isEmpty) {
      dateCard = dateCardAt(card);
    } else {
      textCard = FourCutTextCard(rect: card, lines: cardLines, emMm: FourCutMetrics.textCardEmMm);
    }
  }
  if (line != null) {
    lineRect = MmRect(padX, infoRect.bottom + FourCutMetrics.infoToLine, w, FourCutMetrics.lineHeight);
  }
  final info = [
    bookDotDate(entry.date),
    if (entry.weather != null) bookWeatherLabel(entry.weather!),
    ...entry.activities.take(FourCutMetrics.maxActivities),
  ].join(' · ');
  final title = fourCutTitle(petName, entry.activities);
  // 제목 양옆 반짝이 — 제목 폭은 손글씨 폭 추정으로(넉넉하게), 판 안전 영역 안.
  final titleEm = titleRect.height * 0.8;
  final half = math.min(handTextEm(title) * titleEm * 0.85 / 2, w / 2 - 14);
  final cy = titleRect.centerY;
  final cx = titleRect.centerX;
  final sparkles = [
    Sparkle(centerX: cx - half - 9, centerY: cy - 3, sizeMm: 7, butter: true),
    Sparkle(centerX: cx - half - 4, centerY: cy + 4.5, sizeMm: 4.5, butter: false),
    Sparkle(centerX: cx + half + 5, centerY: cy - 3.5, sizeMm: 5, butter: false),
    Sparkle(centerX: cx + half + 10, centerY: cy + 3, sizeMm: 7, butter: true),
  ];

  return FourCutPage(
    pageNumber: 1,
    diaryId: entry.id,
    photos: slots,
    dateCard: dateCard,
    textCard: textCard,
    titleRect: titleRect,
    title: title,
    infoRect: infoRect,
    infoText: info,
    lineRect: lineRect,
    line: line,
    lineEmMm: FourCutMetrics.lineEmMm,
    truncated: truncated,
    sparkles: sparkles,
  );
}

// ── 사진관형(코드 이름 photoStrip) 배치 ─────────────────────────────────────

/// 사진관형 치수 — 견본(1080×1440px)의 비율을 판(168×224mm)으로 옮겼다.
class PhotoStripMetrics {
  /// 인화지 = 판 폭의 74%(800/1080) × 판 높이의 86%(1240/1440), 판 가운데에서
  /// [paperRaiseMm]만큼 위(공유 이미지 맨 아래 표시 띠를 비운다), 2.5° 기울임 — 견본처럼
  /// 오른쪽이 내려가게(이 엔진의 각도는 시계 방향 +).
  static const paperWidthRatio = 800 / 1080;
  static const paperHeightRatio = 1240 / 1440;
  static const paperRaiseMm = 2.5;
  static const rotationDeg = 2.5;

  /// 띠 안 좌우 여백·위 여백(테이프 자리)·컷 사이 간격.
  static const lanePadX = 3.6;
  static const lanePadTop = 6.5;
  static const cutGap = 2.4;

  /// 컷 가로:세로 = 10:7.
  static const cutAspectHw = 0.7;

  /// 컷 아래 제목·날짜.
  static const cutsToTitle = 2.5;
  static const titleHeight = 10.0;
  static const titleEmMm = 8.0;
  static const titleToDate = 0.5;
  static const dateHeight = 4.5;

  /// 글 카드(사진 2장일 때 셋째 컷).
  static const textCardEmMm = 7.0;
  static const textCardPad = 3.5;
  static const textCardMaxLines = 2;

  /// 자르는 점선의 위·아래 여백.
  static const cutLineInset = 3.0;

  /// 테이프(인화지 위 가운데, 위 여백에만 걸친다).
  static const tapeLength = 34.0;
  static const tapeWidth = 9.0;
  static const tapeCenterFromTop = 0.5;
  static const tapeTiltDeg = 1.5;

  /// 낙서는 컷 모서리의 이 비율 안에만(사진 가운데·얼굴 자리를 피한다).
  static const doodleCornerFraction = 0.18;
  static const doodleMargin = 0.6;
  static const doodleBigMin = 3.8;
  static const doodleBigMax = 5.4;
  static const doodleSmall = 2.8;
  static const doodleMaxTiltDeg = 15.0;
}

/// 컷 바탕 톤 순서(견본처럼 버터 → 연파랑 → 크림 → 연초록).
const _stripTones = [StripTone.butter, StripTone.blue, StripTone.cream, StripTone.mint];

/// 컷 [index]의 낙서 — 모서리·종류·색·크기·개수(1~2)는 씨앗값(일기 id + 컷 번호)으로 고정.
/// 전부 컷 모서리 [PhotoStripMetrics.doodleCornerFraction] 안.
List<Doodle> photoStripDoodles(String diaryId, int index, MmRect cut) {
  final seed = stableTextSeed('$diaryId/strip-doodle');
  double u(int salt) => seededUnit(seed, index, salt);
  const f = PhotoStripMetrics.doodleCornerFraction;
  const m = PhotoStripMetrics.doodleMargin;
  final rw = cut.width * f;
  final rh = cut.height * f;
  final corner = (u(1) * 4).floor().clamp(0, 3);
  final right = corner == 1 || corner == 3;
  final bottom = corner >= 2;
  final region = MmRect(right ? cut.right - rw : cut.x, bottom ? cut.bottom - rh : cut.y, rw, rh);
  final kind = u(2) < 0.5 ? DoodleKind.heart : DoodleKind.sparkle;
  final tone = DoodleTone.values[(u(3) * 3).floor().clamp(0, 2)];
  final maxBig = math.min(PhotoStripMetrics.doodleBigMax, rh - m * 2);
  final big = PhotoStripMetrics.doodleBigMin + (maxBig - PhotoStripMetrics.doodleBigMin) * u(4);
  double tilt(int salt) => (u(salt) * 2 - 1) * PhotoStripMetrics.doodleMaxTiltDeg;
  // 큰 낙서는 모서리에 붙이고, 작은 낙서(있으면)는 같은 영역의 컷 안쪽 끝에.
  final bigX = right ? region.right - m - big / 2 : region.x + m + big / 2;
  final bigY = bottom ? region.bottom - m - big / 2 : region.y + m + big / 2;
  final doodles = [
    Doodle(kind: kind, tone: tone, centerX: bigX, centerY: bigY, sizeMm: big, rotationDeg: tilt(5)),
  ];
  const small = PhotoStripMetrics.doodleSmall;
  final room = rw - m * 2 - big;
  if (u(6) >= 0.5 && room >= small) {
    final smallX = right ? region.x + m + small / 2 : region.right - m - small / 2;
    final smallY = bottom ? region.y + m + small / 2 : region.bottom - m - small / 2;
    doodles.add(Doodle(kind: kind, tone: tone, centerX: smallX, centerY: smallY, sizeMm: small, rotationDeg: tilt(7)));
  }
  return doodles;
}

/// 사진관형 — 흰 인화지에 같은 세로 띠 두 줄(컷 4개 + 제목·날짜).
/// - 4장 이상: 앞 4장 순서대로.
/// - 3장: 넷째 컷 = 크림 날짜 카드(+날씨).
/// - 2장: 셋째 컷 = 크림 글 카드(글 최대 2줄, 넘치면 "…", 글이 없으면 활동 라벨), 넷째 = 날짜 카드.
/// 제목은 네컷형과 같은 "{이름}의 {첫 번째 활동} 네컷" — 띠 폭에 1줄, 넘치면 "…".
/// "펫클"은 띠 안에 넣지 않는다(공유 이미지 맨 아래 한 줄만, 렌더러).
PhotoStripPage layoutPhotoStrip(
  BookDiaryEntry entry, {
  required DiaryPageCanvas canvas,
  String petName = '',
  double minPhotoDpi = 150,
}) {
  assert(entry.photos.length >= 2);
  final pw = canvas.widthMm * PhotoStripMetrics.paperWidthRatio;
  final ph = canvas.heightMm * PhotoStripMetrics.paperHeightRatio;
  final paper = MmRect(
    (canvas.widthMm - pw) / 2,
    (canvas.heightMm - ph) / 2 - PhotoStripMetrics.paperRaiseMm,
    pw,
    ph,
  );
  final laneW = pw / 2;
  const padX = PhotoStripMetrics.lanePadX;
  final cutW = laneW - padX * 2;
  final cutH = cutW * PhotoStripMetrics.cutAspectHw;
  final photos = entry.photos.take(4).toList();
  final count = photos.length;

  // 글 카드(사진 2장일 때만): 글 → 없으면 활동 라벨.
  var truncated = false;
  List<String> cardLines = const [];
  if (count == 2) {
    final maxEm = (cutW - PhotoStripMetrics.textCardPad * 2) / PhotoStripMetrics.textCardEmMm;
    var wrapped = wrapHandText(entry.text, maxEm: maxEm, maxLines: PhotoStripMetrics.textCardMaxLines);
    if (wrapped.lines.isEmpty && entry.activities.isNotEmpty) {
      wrapped = wrapHandText(entry.activities.join(' · '), maxEm: maxEm, maxLines: PhotoStripMetrics.textCardMaxLines);
    }
    cardLines = wrapped.lines;
    truncated = wrapped.truncated;
  }
  final titleWrap = wrapHandText(
    fourCutTitle(petName, entry.activities),
    maxEm: cutW / PhotoStripMetrics.titleEmMm,
    maxLines: 1,
  );
  truncated = truncated || titleWrap.truncated;

  PhotoStripLane lane(double x0) {
    final cuts = <PhotoStripCut>[];
    for (var i = 0; i < 4; i++) {
      final rect = MmRect(
        x0 + padX,
        paper.y + PhotoStripMetrics.lanePadTop + i * (cutH + PhotoStripMetrics.cutGap),
        cutW,
        cutH,
      );
      // 낙서는 왼쪽 띠 기준 컷 자리로 정하고 오른쪽 띠는 같은 만큼 옮긴다(같은 그림).
      final dx = x0 - paper.x;
      final doodles = [
        for (final d in photoStripDoodles(entry.id, i, MmRect(rect.x - dx, rect.y, rect.width, rect.height)))
          Doodle(
            kind: d.kind,
            tone: d.tone,
            centerX: d.centerX + dx,
            centerY: d.centerY,
            sizeMm: d.sizeMm,
            rotationDeg: d.rotationDeg,
          ),
      ];
      FourCutDateCard dateCard() => FourCutDateCard(
            rect: rect,
            year: '${entry.date.year}',
            date: stampDateLabel(entry.date),
            weatherIcon: entry.weather == null
                ? null
                : WeatherIconSlot(weather: entry.weather!, centerX: rect.centerX, centerY: rect.y + rect.height * 0.8, sizeMm: 7),
          );
      if (i < count) {
        cuts.add(PhotoStripCut(
          index: i,
          rect: rect,
          tone: _stripTones[i],
          photo: buildPhotoSlot(photos[i], rect, minDpi: minPhotoDpi),
          doodles: doodles,
        ));
      } else if (i == 2) {
        // 사진 2장: 셋째 컷 = 크림 글 카드.
        cuts.add(PhotoStripCut(
          index: i,
          rect: rect,
          tone: StripTone.cream,
          textCard: FourCutTextCard(rect: rect, lines: cardLines, emMm: PhotoStripMetrics.textCardEmMm),
          doodles: doodles,
        ));
      } else {
        cuts.add(PhotoStripCut(index: i, rect: rect, tone: StripTone.cream, dateCard: dateCard(), doodles: doodles));
      }
    }
    final cutsBottom = cuts.last.rect.bottom;
    final titleRect = MmRect(x0 + padX, cutsBottom + PhotoStripMetrics.cutsToTitle, cutW, PhotoStripMetrics.titleHeight);
    final dateRect = MmRect(x0 + padX, titleRect.bottom + PhotoStripMetrics.titleToDate, cutW, PhotoStripMetrics.dateHeight);
    return PhotoStripLane(rect: MmRect(x0, paper.y, laneW, ph), cuts: cuts, titleRect: titleRect, dateRect: dateRect);
  }

  // 테이프: 인화지 위 가운데(인화지 기울기 + 살짝 더), 판 좌표로 돌려 둔다.
  final (tapeX, tapeY) = rotatePoint(paper.centerX, paper.y + PhotoStripMetrics.tapeCenterFromTop,
      PhotoStripMetrics.rotationDeg, paper.centerX, paper.centerY);
  return PhotoStripPage(
    pageNumber: 1,
    diaryId: entry.id,
    paper: paper,
    rotationDeg: PhotoStripMetrics.rotationDeg,
    lanes: [lane(paper.x), lane(paper.x + laneW)],
    cutLineX: paper.centerX,
    cutLineTop: paper.y + PhotoStripMetrics.cutLineInset,
    cutLineBottom: paper.bottom - PhotoStripMetrics.cutLineInset,
    title: titleWrap.lines.isEmpty ? '' : titleWrap.lines.single,
    titleEmMm: PhotoStripMetrics.titleEmMm,
    dateText: bookDotDate(entry.date),
    tape: TapeStrip(
      centerX: tapeX,
      centerY: tapeY,
      length: PhotoStripMetrics.tapeLength,
      width: PhotoStripMetrics.tapeWidth,
      rotationDeg: PhotoStripMetrics.rotationDeg + PhotoStripMetrics.tapeTiltDeg,
    ),
    truncated: truncated,
  );
}
