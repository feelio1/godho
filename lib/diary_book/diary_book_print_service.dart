import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'book_layout.dart';
import 'book_print_settings.dart';
import 'book_spec.dart';
import 'diary_book_pdf_service.dart';
import 'render/book_pdf_renderer.dart';

export 'book_print_settings.dart';

/// 인쇄용 파일 — interior.pdf(늘, 표지 포함 레이아웃 전체 쪽 = 주문 쪽수)와 cover.pdf(무선은 표지
/// 펼침면, 중철 별도 표지 설정이면 앞표지 한 쪽).
class BookPrintFiles {
  final File interior;
  final File? cover;
  final int interiorPages;

  const BookPrintFiles({required this.interior, this.cover, required this.interiorPages});
}

/// 인쇄용 PDF를 만든다(9차 N-1) — 미리보기와 같은 레이아웃·렌더러를 쓰고 배치를 다시 계산하지
/// 않는다. 인쇄용만: 도련 3mm 포함 쪽 크기(154×216mm), 워터마크 없음(워터마크는 미리보기 화면
/// 오버레이일 뿐 PDF에는 원래 없다), 사진은 원본(이미지 디스크 캐시의 2048px), 래스터 상한 없음.
/// 결과는 앱 캐시 `book_print/{orderId}/`에 두고, 업로드가 끝나면 지운다.
class DiaryBookPrintService {
  const DiaryBookPrintService();

  Future<Directory> _dir(String orderId) async {
    final base = await getApplicationCacheDirectory();
    return Directory('${base.path}/book_print/$orderId');
  }

  Future<BookPrintFiles> generate(
    BookLayout layout, {
    required BookSpec spec,
    required BookPrintSettings settings,
    required String orderId,
    void Function(DiaryBookProgress progress)? onProgress,
  }) async {
    final dir = await _dir(orderId);
    await dir.create(recursive: true);
    final photoPaths = await resolveBookPhotoFiles(bookLayoutPhotoIds(layout.pages), onProgress);
    final fonts = BookRenderFonts(
      handwriting: (await rootBundle.load(DiaryBookPdfService.handwritingFontAsset)).buffer.asUint8List(),
      label: (await rootBundle.load(DiaryBookPdfService.labelFontAsset)).buffer.asUint8List(),
    );
    final interior = File('${dir.path}/interior.pdf');
    await renderDiaryBookInIsolate(
      DiaryBookRenderJob(
        layout: layout,
        spec: spec,
        fonts: fonts,
        photoPaths: photoPaths,
        outPath: interior.path,
        printBleedMm: spec.bleedMm,
      ),
      onProgress,
    );
    File? cover;
    if (settings.needsCover(spec.binding)) {
      final coverPage = layout.pages.whereType<CoverPage>().first;
      final out = File('${dir.path}/cover.pdf');
      final spine = settings.spineMm(layout.pageCount);
      if (spec.binding == BookBinding.perfect && spine == null) {
        throw StateError('책등 두께 설정(config/book_pricing.print.perfect)이 없어요');
      }
      final bytes = await Isolate.run(() => renderPrintCover(coverPage, spec, fonts, photoPaths, spine));
      await out.writeAsBytes(bytes, flush: true);
      cover = out;
    }
    return BookPrintFiles(interior: interior, cover: cover, interiorPages: layout.pageCount);
  }

  /// 이 주문의 인쇄용 파일을 지운다(업로드 뒤·로그아웃·탈퇴).
  Future<void> clear(String orderId) async {
    try {
      final dir = await _dir(orderId);
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('[DiaryBookPrintService] 정리 실패(무시): $e');
    }
  }
}

/// 표지 파일 — [spineMm]이 있으면(무선) 펼침면, 없으면(중철 별도 표지) 앞표지 한 쪽(도련 포함).
Future<Uint8List> renderPrintCover(
  CoverPage cover,
  BookSpec spec,
  BookRenderFonts fonts,
  Map<String, String> photoPaths,
  double? spineMm,
) {
  Uint8List? load(String id) {
    final path = photoPaths[id];
    if (path == null) return null;
    try {
      return File(path).readAsBytesSync();
    } catch (_) {
      return null;
    }
  }

  if (spineMm != null && spec.binding == BookBinding.perfect) {
    return renderBookCoverSpreadPdf(cover, spec: spec, fonts: fonts, loadPhoto: load, spineMm: spineMm);
  }
  return renderBookPdf(
    BookLayout([cover]),
    spec: spec,
    fonts: fonts,
    loadPhoto: load,
    pageNumbers: false,
    printBleedMm: spec.bleedMm,
  );
}
