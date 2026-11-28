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
import 'photo_slots.dart';

/// 그림일기 장 양식 — 공책형(책과 같은 쪽)·폴라로이드형·네컷형.
enum DiaryPageTemplate { notebook, polaroid, fourCut }

/// 그 양식을 고를 수 있는 최소 사진 수 — 공책형 0, 폴라로이드형 1, 네컷형 2.
int diaryPageTemplateMinPhotos(DiaryPageTemplate template) => switch (template) {
      DiaryPageTemplate.notebook => 0,
      DiaryPageTemplate.polaroid => 1,
      DiaryPageTemplate.fourCut => 2,
    };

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

// ── 폴라로이드형 배치(6차 M-2) ─────────────────────────────────────────────

class PolaroidMetrics {
  static const frameWidth = 112.0;
  static const sideMargin = 6.0;
  static const topMargin = 6.0;

  /// 폴라로이드처럼 아래 여백이 넓다.
  static const bottomMargin = 30.0;

  /// 사진 칸 세로/가로 — 정사각형(1.0)~4:5(1.25). 세로 사진을 덜 자르게.
  static const minPhotoHw = 1.0;
  static const maxPhotoHw = 1.25;
  static const frontRotationDeg = -4.0;
  static const backRotationDeg = 4.0;
  static const backOffsetX = 9.0;
  static const backOffsetY = -3.0;

  /// 틀 가운데 높이 — 아래쪽(도장·발자국 줄)을 남긴다.
  static const centerY = 99.0;
  static const captionInsetX = 7.0;
  static const captionTopGap = 3.5;
  static const captionLineMm = 10.0;
  static const captionEmMm = 7.4;
  static const captionMaxLines = 2;
  static const tapeWidth = 34.0;
  static const tapeHeight = 9.0;
  static const stampRadius = 11.5;
}

PolaroidPage layoutPolaroidPage(BookDiaryEntry entry, {required DiaryPageCanvas canvas, double minPhotoDpi = 150}) {
  assert(entry.photos.isNotEmpty);
  final first = entry.photos.first;
  final hw = first.hasKnownSize
      ? (first.heightPx / first.widthPx).clamp(PolaroidMetrics.minPhotoHw, PolaroidMetrics.maxPhotoHw).toDouble()
      : PolaroidMetrics.minPhotoHw;
  const photoW = PolaroidMetrics.frameWidth - PolaroidMetrics.sideMargin * 2;
  final photoH = photoW * hw;
  final frameH = PolaroidMetrics.topMargin + photoH + PolaroidMetrics.bottomMargin;
  final cx = canvas.widthMm / 2;
  const cy = PolaroidMetrics.centerY;

  MmRect frameAt(double centerX, double centerY) =>
      MmRect(centerX - PolaroidMetrics.frameWidth / 2, centerY - frameH / 2, PolaroidMetrics.frameWidth, frameH);
  MmRect photoIn(MmRect frame) =>
      MmRect(frame.x + PolaroidMetrics.sideMargin, frame.y + PolaroidMetrics.topMargin, photoW, photoH);

  final cards = <PolaroidCard>[];
  if (entry.photos.length >= 2) {
    final back = frameAt(cx + PolaroidMetrics.backOffsetX, cy + PolaroidMetrics.backOffsetY);
    cards.add(PolaroidCard(
      frame: back,
      rotationDeg: PolaroidMetrics.backRotationDeg,
      photo: buildPhotoSlot(entry.photos[1], photoIn(back), minDpi: minPhotoDpi),
    ));
  }

  // 캡션: 글 앞부분 최대 2줄, 글이 없으면 "오늘 한 일" 라벨, 그것도 없으면 없음.
  final frame = frameAt(cx, cy);
  final photoRect = photoIn(frame);
  final captionRect = MmRect(
    frame.x + PolaroidMetrics.captionInsetX,
    photoRect.bottom + PolaroidMetrics.captionTopGap,
    PolaroidMetrics.frameWidth - PolaroidMetrics.captionInsetX * 2,
    PolaroidMetrics.captionLineMm * PolaroidMetrics.captionMaxLines,
  );
  final maxEm = captionRect.width / PolaroidMetrics.captionEmMm;
  var fromActivities = false;
  var wrapped = wrapHandText(entry.text, maxEm: maxEm, maxLines: PolaroidMetrics.captionMaxLines);
  if (wrapped.lines.isEmpty && entry.activities.isNotEmpty) {
    fromActivities = true;
    wrapped = wrapHandText(entry.activities.join(' · '), maxEm: maxEm, maxLines: PolaroidMetrics.captionMaxLines);
  }
  final tape = MmRect(
    frame.centerX - PolaroidMetrics.tapeWidth / 2,
    frame.y - PolaroidMetrics.tapeHeight / 2,
    PolaroidMetrics.tapeWidth,
    PolaroidMetrics.tapeHeight,
  );
  cards.add(PolaroidCard(
    frame: frame,
    rotationDeg: PolaroidMetrics.frontRotationDeg,
    photo: buildPhotoSlot(first, photoRect, minDpi: minPhotoDpi),
    tape: tape,
    captionRect: wrapped.lines.isEmpty ? null : captionRect,
    captionLines: wrapped.lines,
    captionEmMm: PolaroidMetrics.captionEmMm,
  ));

  // 아래 줄: 오른쪽 날짜 도장(+ 옆에 날씨 하나), 왼쪽 발자국 둘 — 안전 영역 안,
  // 하단 표시("펫클로 만든 그림일기") 띠보다 위.
  final bottomRowY = canvas.heightMm - canvas.safeMm - 17;
  const r = PolaroidMetrics.stampRadius;
  final stampCx = canvas.widthMm - canvas.safeMm - 22;
  final stampRect = MmRect(stampCx - r, bottomRowY - r, r * 2, r * 2);
  final weather = entry.weather == null
      ? null
      : WeatherIconSlot(weather: entry.weather!, centerX: stampRect.x - 9, centerY: bottomRowY, sizeMm: 8);
  final paws = [
    PawPrint(centerX: canvas.safeMm + 17, centerY: bottomRowY + 2, sizeMm: 7, rotationDeg: -15),
    PawPrint(centerX: canvas.safeMm + 28.5, centerY: bottomRowY - 6.5, sizeMm: 6, rotationDeg: -25),
  ];
  return PolaroidPage(
    pageNumber: 1,
    diaryId: entry.id,
    cards: cards,
    stampRect: stampRect,
    stampYear: '${entry.date.year}',
    stampDate: stampDateLabel(entry.date),
    weatherIcon: weather,
    paws: paws,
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

String fourCutTitle(String petName) => petName.trim().isEmpty ? '오늘의 하루 네컷' : '${petName.trim()}의 하루 네컷';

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

  return FourCutPage(
    pageNumber: 1,
    diaryId: entry.id,
    photos: slots,
    dateCard: dateCard,
    textCard: textCard,
    titleRect: titleRect,
    title: fourCutTitle(petName),
    infoRect: infoRect,
    infoText: info,
    lineRect: lineRect,
    line: line,
    lineEmMm: FourCutMetrics.lineEmMm,
    truncated: truncated,
  );
}
