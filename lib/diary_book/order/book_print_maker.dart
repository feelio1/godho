import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../book_layout.dart';
import '../book_spec.dart';
import '../diary_book_pdf_service.dart';
import '../diary_book_print_service.dart';

/// 인쇄용 파일 만들기 — 테스트에서 바꿔 끼운다.
abstract class BookPrintFileMaker {
  Future<BookPrintFiles> make(
    BookLayout layout, {
    required BookSpec spec,
    required BookPrintSettings settings,
    required String orderId,
    void Function(DiaryBookProgress progress)? onProgress,
  });

  Future<void> clear(String orderId);
}

class DefaultBookPrintFileMaker implements BookPrintFileMaker {
  const DefaultBookPrintFileMaker();

  @override
  Future<BookPrintFiles> make(
    BookLayout layout, {
    required BookSpec spec,
    required BookPrintSettings settings,
    required String orderId,
    void Function(DiaryBookProgress progress)? onProgress,
  }) =>
      const DiaryBookPrintService().generate(layout, spec: spec, settings: settings, orderId: orderId, onProgress: onProgress);

  @override
  Future<void> clear(String orderId) => const DiaryBookPrintService().clear(orderId);
}

final bookPrintFileMakerProvider = Provider<BookPrintFileMaker>((ref) => const DefaultBookPrintFileMaker());
