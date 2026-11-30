import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';

void main() {
  group('S-0 스티커 모래색', () {
    test('스티커 모래색 #D9C8A8, 렌더러 버전 8, 버전 1.0.0+9', () {
      expect(BookPalette.stickerSand.toInt() & 0xFFFFFF, 0xD9C8A8);
      expect(BookPalette.templateColors, contains(BookPalette.stickerSand));
      expect(kBookRendererVersion, 8);
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('\nversion: 1.0.0+9\n'));
      expect(pubspec, contains('\n  intl: 0.20.3\n'));
    });
  });
}
