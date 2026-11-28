/// 일기 한 장 보기·공유의 양식과 3:4 판(6차 업데이트 M-1) — 순수 Dart.
///
/// 책(PDF 미리보기·인쇄 파일)은 계속 공책형만 쓴다. 이 양식들은 일기 한 편을
/// 그림일기 장 한 장으로 보여 주고 공유할 때만 쓴다.
library;

import 'book_layout.dart';
import 'book_spec.dart';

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
