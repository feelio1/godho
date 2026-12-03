import 'dart:math' as math;

import 'book_input.dart';

/// 레이아웃 결과 — 모든 좌표·크기는 mm, 원점은 완성 크기 기준 왼쪽 위다.
/// 렌더러(PDF)는 이 값을 그대로 옮겨 그리기만 하고 배치를 다시 계산하지
/// 않는다 — 그래야 미리보기와 나중의 인쇄용 파일이 같은 결과가 된다.
class MmRect {
  final double x;
  final double y;
  final double width;
  final double height;

  const MmRect(this.x, this.y, this.width, this.height);

  double get right => x + width;
  double get bottom => y + height;
  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  MmRect inset(double d) => MmRect(x + d, y + d, width - d * 2, height - d * 2);

  @override
  bool operator ==(Object other) =>
      other is MmRect && other.x == x && other.y == y && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => 'MmRect($x, $y, $width, $height)';
}

/// 원본 사진에서 잘라 쓸 영역 — 0~1 비율(가로·세로 각각 원본 기준).
class CropRect {
  final double left;
  final double top;
  final double width;
  final double height;

  const CropRect(this.left, this.top, this.width, this.height);

  static const full = CropRect(0, 0, 1, 1);

  @override
  String toString() => 'CropRect($left, $top, $width, $height)';
}

/// 사진 한 칸 — [crop]은 칸 비율에 맞춰 가운데 기준으로 잘라낸 영역.
class PhotoSlot {
  final MmRect rect;
  final BookPhoto photo;
  final CropRect crop;

  /// 인쇄 해상도 — 사진 크기를 모르면 null(경고를 판단하지 않는다).
  final double? dpi;
  final bool lowResolution;

  const PhotoSlot({
    required this.rect,
    required this.photo,
    required this.crop,
    required this.dpi,
    required this.lowResolution,
  });
}

/// 원고지 — [cells]는 rows×cols, 빈 칸은 ''.
class ManuscriptGrid {
  final MmRect rect;
  final double cellMm;
  final int columns;
  final int rows;
  final List<List<String>> cells;

  const ManuscriptGrid({
    required this.rect,
    required this.cellMm,
    required this.columns,
    required this.rows,
    required this.cells,
  });

  MmRect cellRect(int row, int column) => MmRect(rect.x + column * cellMm, rect.y + row * cellMm, cellMm, cellMm);
}

/// 머리 칸 날씨 아이콘 한 개의 자리.
class WeatherIconSlot {
  final BookWeather weather;
  final double centerX;
  final double centerY;

  /// 아이콘 크기(지름 기준 mm).
  final double sizeMm;

  const WeatherIconSlot({required this.weather, required this.centerX, required this.centerY, required this.sizeMm});
}

/// 기록된 날씨에 그리는 동그라미.
class WeatherMark {
  final double centerX;
  final double centerY;
  final double radiusMm;

  const WeatherMark({required this.centerX, required this.centerY, required this.radiusMm});
}

/// 원고지 아래 "강아지 한마디" 말풍선 자리 — 다음 단계(AI)에서 켠다. 이번
/// 단계에서는 레이아웃이 이 자리를 만들지 않는다([DiaryEntryPage.dogSpeech]는
/// 늘 null).
class DogSpeechSlot {
  final MmRect rect;
  final String text;

  const DogSpeechSlot({required this.rect, required this.text});
}

/// AI 말풍선이 켜질 때 함께 넣을 고지 문구.
const String kDogSpeechAiNotice = 'AI가 사진과 기록을 바탕으로 상상해 쓴 글이에요. 실제 아이의 생각과 다를 수 있어요.';

/// 이번 단계에서는 말풍선을 만들지 않는다.
const bool kDogSpeechEnabled = false;

sealed class BookPage {
  /// 1부터 세는 실제(물리) 쪽 위치 — 표지 = 1. 미리보기의 쪽 이동·진행
  /// 표시에 쓴다. 인쇄되는 쪽 번호는 [displayNumber].
  final int pageNumber;

  const BookPage(this.pageNumber);

  /// 이 쪽에 해상도가 낮은 사진이 있는가.
  bool get hasLowResolutionPhoto => false;

  /// 일기 글을 앞부분만 넣었는가(폴라로이드형·네컷형) — 공책형은 자르지 않는다.
  bool get textTruncated => false;

  /// 인쇄되는 쪽 번호 — 표지는 번호 없음(null), 첫 일기 쪽이 1이고 이어지는
  /// 쪽·메모·함께한 날들까지 연속으로 센다.
  int? get displayNumber => pageNumber - 1;

  /// 하단 가운데 쪽 번호 표시("— 1 —") — null이면 표시하지 않는다.
  String? get pageLabel {
    final n = displayNumber;
    return n == null ? null : '— $n —';
  }

  /// 미리보기 안내용 이름("표지" / "3쪽").
  String get displayName {
    final n = displayNumber;
    return n == null ? '표지' : '$n쪽';
  }
}

class CoverPage extends BookPage {
  final String title;
  final String periodLabel;
  final MmRect frameRect;
  final PhotoSlot? photo;
  final MmRect titleRect;
  final MmRect periodRect;

  const CoverPage({
    required int pageNumber,
    required this.title,
    required this.periodLabel,
    required this.frameRect,
    required this.photo,
    required this.titleRect,
    required this.periodRect,
  }) : super(pageNumber);

  @override
  bool get hasLowResolutionPhoto => photo?.lowResolution ?? false;

  @override
  int? get displayNumber => null;
}

class DiaryEntryPage extends BookPage {
  final String diaryId;
  final String dateLabel;
  final MmRect headerRect;

  /// 머리 칸 안 날짜/날씨 경계 x(mm).
  final double headerDividerX;
  final MmRect dateLabelRect;
  final MmRect dateTextRect;
  final MmRect weatherLabelRect;
  final List<WeatherIconSlot> weatherIcons;
  final WeatherMark? weatherMark;

  final MmRect activityLabelRect;
  final MmRect activityTextRect;

  /// "산책 · 간식 · 놀이" — 태그가 없으면 ''(줄만 그린다).
  final String activityText;
  final double activityLineY;

  /// 사진이 없으면 null(그 자리를 원고지가 쓴다).
  final MmRect? pictureBox;
  final List<PhotoSlot> photos;
  final ManuscriptGrid grid;
  final DogSpeechSlot? dogSpeech;

  const DiaryEntryPage({
    required int pageNumber,
    required this.diaryId,
    required this.dateLabel,
    required this.headerRect,
    required this.headerDividerX,
    required this.dateLabelRect,
    required this.dateTextRect,
    required this.weatherLabelRect,
    required this.weatherIcons,
    required this.weatherMark,
    required this.activityLabelRect,
    required this.activityTextRect,
    required this.activityText,
    required this.activityLineY,
    required this.pictureBox,
    required this.photos,
    required this.grid,
    this.dogSpeech,
  }) : super(pageNumber);

  @override
  bool get hasLowResolutionPhoto => photos.any((p) => p.lowResolution);
}

/// 원고지가 넘친 일기의 다음 쪽 — 머리 칸은 날짜와 "(이어서)"만.
class ContinuationPage extends BookPage {
  final String diaryId;
  final String dateLabel;
  final MmRect headerRect;
  final ManuscriptGrid grid;

  const ContinuationPage({
    required int pageNumber,
    required this.diaryId,
    required this.dateLabel,
    required this.headerRect,
    required this.grid,
  }) : super(pageNumber);
}

/// 쪽 수를 맞추려고 넣는 빈 메모 쪽.
class MemoPage extends BookPage {
  final MmRect labelRect;
  final List<double> lineYs;
  final double lineStartX;
  final double lineEndX;

  const MemoPage({
    required int pageNumber,
    required this.labelRect,
    required this.lineYs,
    required this.lineStartX,
    required this.lineEndX,
  }) : super(pageNumber);
}

class ActivityCount {
  final String label;
  final int count;

  const ActivityCount(this.label, this.count);

  @override
  bool operator ==(Object other) => other is ActivityCount && other.label == label && other.count == count;

  @override
  int get hashCode => Object.hash(label, count);

  @override
  String toString() => 'ActivityCount($label, $count)';
}

/// 마지막 쪽 "함께한 날들" — 집계만 보여준다(평가 문구 없음).
class SummaryPage extends BookPage {
  final String periodLabel;
  final int diaryCount;

  /// 많이 기록된 순서로 최대 3개 — 기록된 활동이 없으면 빈 목록.
  final List<ActivityCount> topActivities;
  final MmRect titleRect;
  final MmRect bodyRect;

  /// 하단 작은 글씨("펫클로 만든 그림일기").
  final MmRect footerRect;

  const SummaryPage({
    required int pageNumber,
    required this.periodLabel,
    required this.diaryCount,
    required this.topActivities,
    required this.titleRect,
    required this.bodyRect,
    required this.footerRect,
  }) : super(pageNumber);
}

const String kBookFooterText = '펫클로 만든 그림일기';

// ── 일기 한 장 양식(6차 업데이트) — 3:4 판 좌표(mm) ─────────────────────────

/// 날짜 한 조각 — 인쇄체("년·월·일·요일") 또는 손글씨(숫자·요일 글자).
class DatePart {
  final String text;
  final bool handwritten;

  const DatePart(this.text, {required this.handwritten});

  @override
  bool operator ==(Object other) => other is DatePart && other.text == text && other.handwritten == handwritten;

  @override
  int get hashCode => Object.hash(text, handwritten);

  @override
  String toString() => handwritten ? '<$text>' : text;
}

/// 마스킹테이프 한 조각 — 가운데·길이·폭·기울기(시계 방향 +). [striped]면 연파랑
/// 줄무늬 테이프, 아니면 버터색(찢은 끝, 반투명).
class TapeStrip {
  final double centerX;
  final double centerY;
  final double length;
  final double width;
  final double rotationDeg;
  final bool striped;

  const TapeStrip({
    required this.centerX,
    required this.centerY,
    required this.length,
    required this.width,
    required this.rotationDeg,
    this.striped = false,
  });

  /// 테이프를 감싸는 사각형(기울기 반영).
  MmRect get bounds {
    final r = MmRect(centerX - length / 2, centerY - width / 2, length, width);
    return _rotatedBounds(r, rotationDeg, centerX, centerY);
  }
}

MmRect _rotatedBounds(MmRect rect, double deg, double cx, double cy) {
  final a = deg * math.pi / 180;
  final c = math.cos(a);
  final s = math.sin(a);
  var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final (x, y) in [(rect.x, rect.y), (rect.right, rect.y), (rect.x, rect.bottom), (rect.right, rect.bottom)]) {
    final rx = cx + (x - cx) * c - (y - cy) * s;
    final ry = cy + (x - cx) * s + (y - cy) * c;
    if (rx < minX) minX = rx;
    if (ry < minY) minY = ry;
    if (rx > maxX) maxX = rx;
    if (ry > maxY) maxY = ry;
  }
  return MmRect(minX, minY, maxX - minX, maxY - minY);
}

/// 흰 테두리 스티커 종류(사진카드형).
enum StickerKind { weather, paw, star }

/// 흰 테두리 스티커 하나 — [weather]는 [kind]가 날씨일 때만.
class Sticker {
  final StickerKind kind;
  final BookWeather? weather;
  final double centerX;
  final double centerY;
  final double sizeMm;
  final double rotationDeg;

  const Sticker({
    required this.kind,
    this.weather,
    required this.centerX,
    required this.centerY,
    required this.sizeMm,
    required this.rotationDeg,
  });

  MmRect get bounds => MmRect(centerX - sizeMm / 2, centerY - sizeMm / 2, sizeMm, sizeMm);
}

/// 손으로 그린 반짝이(+ 모양 선 4개) 하나 — 네컷형 제목 양옆.
class Sparkle {
  final double centerX;
  final double centerY;
  final double sizeMm;

  /// true면 버터색, false면 흰색.
  final bool butter;

  const Sparkle({required this.centerX, required this.centerY, required this.sizeMm, required this.butter});
}

/// 공책형(공유·화면용, 6차-2 P-1) 첫 장 — 3:4 판 좌표. 책 쪽([DiaryEntryPage])과
/// 따로 배치한다(원고지 8칸, 각진 머리 칸, 인쇄체 사이 손글씨 날짜).
class NotebookSheetPage extends BookPage {
  final String diaryId;
  final MmRect headerRect;
  final double headerDividerX;

  /// "2026 년 11 월 29 일 일 요일" — 숫자·요일 글자는 손글씨.
  final MmRect dateRect;
  final List<DatePart> dateParts;
  final MmRect weatherLabelRect;
  final List<WeatherIconSlot> weatherIcons;

  /// 고른 날씨에 손으로 그린 동그라미(없으면 null).
  final WeatherMark? weatherMark;

  final MmRect activityLabelRect;
  final MmRect activityTextRect;
  final String activityText;
  final double activityLineStartX;
  final double activityLineEndX;
  final double activityLineY;

  /// 사진이 없으면 null(그 자리를 원고지가 쓴다).
  final MmRect? pictureBox;
  final List<PhotoSlot> photos;

  /// 사진 1장일 때: 흰 테두리 인화 사진(바깥 사각형)과 기울기, 위 두 모서리 테이프.
  final MmRect? printRect;
  final double printRotationDeg;
  final List<TapeStrip> tapes;

  final ManuscriptGrid grid;

  const NotebookSheetPage({
    required int pageNumber,
    required this.diaryId,
    required this.headerRect,
    required this.headerDividerX,
    required this.dateRect,
    required this.dateParts,
    required this.weatherLabelRect,
    required this.weatherIcons,
    required this.weatherMark,
    required this.activityLabelRect,
    required this.activityTextRect,
    required this.activityText,
    required this.activityLineStartX,
    required this.activityLineEndX,
    required this.activityLineY,
    required this.pictureBox,
    required this.photos,
    required this.printRect,
    required this.printRotationDeg,
    required this.tapes,
    required this.grid,
  }) : super(pageNumber);

  @override
  bool get hasLowResolutionPhoto => photos.any((p) => p.lowResolution);
}

/// 공책형(공유·화면용) 원고지가 넘친 다음 장 — 머리 칸은 날짜와 "(이어서)"만, 원고지 8칸.
class NotebookSheetContinuationPage extends BookPage {
  final String diaryId;
  final String dateLabel;
  final MmRect headerRect;
  final ManuscriptGrid grid;

  const NotebookSheetContinuationPage({
    required int pageNumber,
    required this.diaryId,
    required this.dateLabel,
    required this.headerRect,
    required this.grid,
  }) : super(pageNumber);
}

/// 사진카드형(코드 이름 polaroid, 6차-2 P-2) — 크림 모눈종이 위 즉석사진 카드 한 장
/// (첫 사진만), 아래 여백 마커 손글씨 한 줄, 테이프·스티커·고무도장.
class PolaroidPage extends BookPage {
  final String diaryId;

  /// 카드(틀)와 기울기(틀 가운데 기준, 시계 방향 +).
  final MmRect frame;
  final double rotationDeg;
  final PhotoSlot photo;

  /// 아래 여백의 캡션 자리(캡션이 없으면 null)와 한 줄 글.
  final MmRect? captionRect;
  final List<String> captionLines;
  final double captionEmMm;

  final List<TapeStrip> tapes;
  final List<Sticker> stickers;

  /// 고무도장(이중 원)의 외접 사각형과 글자("2026" / "11.29").
  final MmRect stampRect;
  final String stampYear;
  final String stampDate;

  final bool captionFromActivities;
  final bool captionTruncated;

  const PolaroidPage({
    required int pageNumber,
    required this.diaryId,
    required this.frame,
    required this.rotationDeg,
    required this.photo,
    required this.captionRect,
    required this.captionLines,
    required this.captionEmMm,
    required this.tapes,
    required this.stickers,
    required this.stampRect,
    required this.stampYear,
    required this.stampDate,
    required this.captionFromActivities,
    required this.captionTruncated,
  }) : super(pageNumber);

  @override
  bool get textTruncated => captionTruncated;

  @override
  bool get hasLowResolutionPhoto => photo.lowResolution;
}

class BookLayout {
  final List<BookPage> pages;

  const BookLayout(this.pages);

  int get pageCount => pages.length;

  /// 해상도 경고가 달린 쪽들(물리 위치, 표지 = 1).
  List<int> get lowResolutionPageNumbers =>
      [for (final p in pages) if (p.hasLowResolutionPhoto) p.pageNumber];

  /// 해상도 경고가 달린 쪽들의 인쇄 이름("표지", "3쪽").
  List<String> get lowResolutionPageNames => [for (final p in pages) if (p.hasLowResolutionPhoto) p.displayName];
}

sealed class BookLayoutResult {
  const BookLayoutResult();
}

class BookLayoutOk extends BookLayoutResult {
  final BookLayout layout;

  const BookLayoutOk(this.layout);
}

/// 기간 안에 일기가 한 편도 없다.
class BookLayoutEmpty extends BookLayoutResult {
  const BookLayoutEmpty();
}

/// 최대 쪽수를 넘는다 — 자동으로 줄이지 않고 그대로 알린다.
class BookLayoutTooManyPages extends BookLayoutResult {
  final int pageCount;
  final int maxPages;

  const BookLayoutTooManyPages({required this.pageCount, required this.maxPages});
}

/// 네컷형에서 사진 대신 칸을 채우는 크림색 날짜 카드(사진 3장이면 넷째 칸,
/// 2장인데 글이 없으면 아래 두 칸을 합친 자리).
class FourCutDateCard {
  final MmRect rect;
  final String year;
  final String date;
  final WeatherIconSlot? weatherIcon;

  const FourCutDateCard({required this.rect, required this.year, required this.date, required this.weatherIcon});
}

/// 네컷형 사진 2장일 때 아래 두 칸을 합친 크림색 글 카드(글 앞부분 2줄).
class FourCutTextCard {
  final MmRect rect;
  final List<String> lines;
  final double emMm;

  const FourCutTextCard({required this.rect, required this.lines, required this.emMm});
}

/// 네컷형 — 네이비 프레임, 위쪽 2×2 사진 칸(가로 4:3), 아래 띠에 버터색 손글씨
/// 제목·작은 정보 줄·글 한 줄.
class FourCutPage extends BookPage {
  final String diaryId;

  /// 사진 칸 — 일기의 사진 순서 그대로(최대 4장).
  final List<PhotoSlot> photos;
  final FourCutDateCard? dateCard;
  final FourCutTextCard? textCard;

  final MmRect titleRect;
  final String title;

  /// "2026.11.29 · 맑음 · 산책".
  final MmRect infoRect;
  final String infoText;

  /// 제목 아래 글 한 줄(글이 없거나 글 카드에 이미 넣었으면 null).
  final MmRect? lineRect;
  final String? line;
  final double lineEmMm;

  final bool truncated;

  /// 제목 양옆 반짝이.
  final List<Sparkle> sparkles;

  const FourCutPage({
    required int pageNumber,
    required this.diaryId,
    required this.photos,
    required this.dateCard,
    required this.textCard,
    required this.titleRect,
    required this.title,
    required this.infoRect,
    required this.infoText,
    required this.lineRect,
    required this.line,
    required this.lineEmMm,
    required this.truncated,
    this.sparkles = const [],
  }) : super(pageNumber);

  @override
  bool get textTruncated => truncated;

  @override
  bool get hasLowResolutionPhoto => photos.any((p) => p.lowResolution);
}

// ── 사진관형(코드 이름 photoStrip) — 셀프사진관 네컷 인화지(세로 띠 2줄) ─────────

/// 컷 바탕 톤(사진이 덜 차거나 사진을 못 읽었을 때 보이는 색) — 버터·연파랑·크림·연초록.
enum StripTone { butter, blue, cream, mint }

/// 손그림 낙서 종류 — 하트(선) 또는 반짝이(+).
enum DoodleKind { heart, sparkle }

/// 낙서 색 — 네이비·진한 버터·연파랑만.
enum DoodleTone { navy, butter, blue }

/// 컷 모서리의 손그림 낙서 하나 — 판 좌표(인화지 기울이기 전), 가운데·크기·기울기.
class Doodle {
  final DoodleKind kind;
  final DoodleTone tone;
  final double centerX;
  final double centerY;
  final double sizeMm;
  final double rotationDeg;

  const Doodle({
    required this.kind,
    required this.tone,
    required this.centerX,
    required this.centerY,
    required this.sizeMm,
    required this.rotationDeg,
  });

  MmRect get bounds => MmRect(centerX - sizeMm / 2, centerY - sizeMm / 2, sizeMm, sizeMm);
}

/// 띠 하나의 컷 하나 — 사진, 또는 크림 날짜 카드·글 카드. [rect]는 판 좌표(기울이기 전).
class PhotoStripCut {
  final int index;
  final MmRect rect;
  final StripTone tone;
  final PhotoSlot? photo;
  final FourCutDateCard? dateCard;
  final FourCutTextCard? textCard;
  final List<Doodle> doodles;

  const PhotoStripCut({
    required this.index,
    required this.rect,
    required this.tone,
    this.photo,
    this.dateCard,
    this.textCard,
    this.doodles = const [],
  });
}

/// 세로 띠 하나 — 컷 4개 + 아래 손글씨 제목·날짜.
class PhotoStripLane {
  final MmRect rect;
  final List<PhotoStripCut> cuts;
  final MmRect titleRect;
  final MmRect dateRect;

  const PhotoStripLane({required this.rect, required this.cuts, required this.titleRect, required this.dateRect});
}

/// 사진관형 — 회백색 종이 위 흰 인화지(기울임·옅은 그림자)에 같은 띠 두 줄, 가운데
/// 자르는 점선, 위 가운데 마스킹테이프. 좌표는 판 기준(인화지는 [paper] 가운데를 축으로
/// [rotationDeg]만큼 돌려 그린다 — 띠·컷·낙서는 인화지와 같이 돈다, 테이프는 이미 돌린 좌표).
class PhotoStripPage extends BookPage {
  final String diaryId;
  final MmRect paper;
  final double rotationDeg;

  /// 왼쪽·오른쪽 띠 — 오른쪽은 왼쪽을 가로로 옮긴 것(내용 같음).
  final List<PhotoStripLane> lanes;

  /// 가운데 자르는 점선(x, 위·아래 y).
  final double cutLineX;
  final double cutLineTop;
  final double cutLineBottom;

  /// 띠 아래 손글씨 제목(1줄, 넘치면 "…")과 글자 크기, 날짜("2026.12.03").
  final String title;
  final double titleEmMm;
  final String dateText;

  final TapeStrip tape;
  final bool truncated;

  const PhotoStripPage({
    required int pageNumber,
    required this.diaryId,
    required this.paper,
    required this.rotationDeg,
    required this.lanes,
    required this.cutLineX,
    required this.cutLineTop,
    required this.cutLineBottom,
    required this.title,
    required this.titleEmMm,
    required this.dateText,
    required this.tape,
    required this.truncated,
  }) : super(pageNumber);

  @override
  bool get textTruncated => truncated;

  @override
  bool get hasLowResolutionPhoto => lanes.first.cuts.any((c) => c.photo?.lowResolution ?? false);
}
