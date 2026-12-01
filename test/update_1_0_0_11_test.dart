import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';

BookDiaryEntry _entry(int i) => BookDiaryEntry(
      id: 'd$i',
      date: DateTime(2026, 1, 1).add(Duration(days: i)),
      weather: null,
      activities: const [],
      text: '',
      photos: const [],
    );

BookInput _input(int diaries) => BookInput(
      petName: '구름이',
      title: '',
      periodStart: DateTime(2026, 1, 1),
      periodEnd: DateTime(2026, 12, 31),
      entries: [for (var i = 0; i < diaries; i++) _entry(i)],
    );

void main() {
  group('9차 V-1 제본별 쪽수 규칙', () {
    test('버전 1.0.0+11, intl 0.20.3 그대로', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('\nversion: 1.0.0+11\n'));
      expect(pubspec, contains('\n  intl: 0.20.3\n'));
    });

    test('미리보기 기본값은 무선(짝수, 120쪽) 그대로', () {
      expect(BookSpec.a5.binding, BookBinding.perfect);
      expect(BookSpec.a5.maxPages, 120);
      expect(BookSpec.a5.withBinding(BookBinding.saddle).maxPages, 64);
      expect(BookSpec.a5.withBinding(BookBinding.perfect).maxPages, 120);
      expect(BookSpec.a5.printWidthMm, 154);
      expect(BookSpec.a5.printHeightMm, 216);
    });

    test('중철은 4의 배수까지 메모로 채우고, 무선은 짝수', () {
      // 표지 + 일기 n쪽 + 함께한 날들 = n + 2쪽.
      for (final n in [1, 2, 3, 4, 5, 9, 37]) {
        final saddle = layoutBook(_input(n), spec: BookSpec.a5.withBinding(BookBinding.saddle));
        final perfect = layoutBook(_input(n), spec: BookSpec.a5.withBinding(BookBinding.perfect));
        final s = (saddle as BookLayoutOk).layout;
        final p = (perfect as BookLayoutOk).layout;
        expect(s.pageCount % 4, 0, reason: 'n=$n');
        expect(p.pageCount.isEven, isTrue, reason: 'n=$n');
        expect(s.pageCount, greaterThanOrEqualTo(n + 2));
        expect(s.pageCount - (n + 2), lessThan(4));
        // 일기는 하나도 빠지지 않는다.
        expect(s.pages.whereType<DiaryEntryPage>().length, n);
        expect(p.pages.whereType<DiaryEntryPage>().length, n);
        expect(s.pages.last, isA<SummaryPage>());
      }
    });

    test('중철 64쪽·무선 120쪽을 넘으면 일기를 빼지 않고 오류', () {
      // 62편 → 64쪽: 중철 가능. 63편 → 65 → 68쪽: 중철 불가, 무선(66쪽) 가능.
      expect(layoutBook(_input(62), spec: BookSpec.a5.withBinding(BookBinding.saddle)), isA<BookLayoutOk>());
      final over = layoutBook(_input(63), spec: BookSpec.a5.withBinding(BookBinding.saddle));
      expect(over, isA<BookLayoutTooManyPages>());
      expect((over as BookLayoutTooManyPages).pageCount, 68);
      expect(over.maxPages, 64);
      expect(layoutBook(_input(63), spec: BookSpec.a5.withBinding(BookBinding.perfect)), isA<BookLayoutOk>());
      final both = layoutBook(_input(119), spec: BookSpec.a5.withBinding(BookBinding.perfect));
      expect(both, isA<BookLayoutTooManyPages>());
      expect((both as BookLayoutTooManyPages).maxPages, 120);
    });
  });
}
