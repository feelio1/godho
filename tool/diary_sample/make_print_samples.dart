// 견본 인쇄용 PDF(9차 N-1) — 구름이 견본 일기로 중철 40쪽·무선 40쪽 인쇄용 파일을 만든다.
// 운영자가 북토리(중철)·와우프레스(무선)에 견본 1권씩 주문해 색·종이·제본·책등을 확인하는 용도다
// (앱 에셋 아님, 저장소에 넣지 않음).
//
//   dart run tool/diary_sample/make_print_samples.dart <가격표 json> [출력 폴더]
//
// 가격표 json은 Firestore config/book_pricing과 같은 형식(예: tool/shop_admin/book_pricing.example.json) —
// 무선 책등 두께(print.perfect.spineMmPerPage·spineMmBase)를 여기서 읽는다(코드에 숫자를 박지 않는다).
// 출력: <출력 폴더>/saddle_40/interior.pdf, perfect_40/interior.pdf + cover.pdf (기본 build/print_samples).
//
// 견본이라 사진 자리에 구름이 그림을 쓴다(사용자 책에는 마스코트를 넣지 않는다).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/book_print_settings.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';

const _mascot = 'assets/mascot/janggureum.png';

const _texts = [
  '낙엽 위를 걸으니 바스락 소리가 났다. 신나서 꼬리를 흔들었다.',
  '오늘은 간식을 두 개나 먹었다. 엄마가 웃었다.',
  '비가 와서 창밖만 보았다. 빗소리를 들으며 낮잠을 잤다.',
  '공원에서 새 친구를 만났다. 같이 뛰다가 금방 지쳤다.',
  '목욕을 했다. 처음엔 싫었는데 수건이 따뜻해서 좋았다.',
];

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('사용법: dart run tool/diary_sample/make_print_samples.dart <가격표 json> [출력 폴더]');
    exit(64);
  }
  final pricing = jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;
  final perfect = (pricing['print'] as Map<String, dynamic>?)?['perfect'] as Map<String, dynamic>?;
  final settings = BookPrintSettings(
    spineMmPerPage: (perfect?['spineMmPerPage'] as num?)?.toDouble(),
    spineMmBase: (perfect?['spineMmBase'] as num?)?.toDouble(),
  );
  final outDir = args.length > 1 ? args[1] : 'build/print_samples';
  final fonts = BookRenderFonts(
    handwriting: File('assets/fonts/nanum_pen_script/NanumPenScript-Regular.ttf').readAsBytesSync(),
    label: File('assets/fonts/IBMPlexSansKR-Regular.ttf').readAsBytesSync(),
  );
  // 표지 + 일기 38쪽 + 함께한 날들 = 40쪽(중철 4의 배수, 무선 짝수 둘 다 맞음).
  final input = BookInput(
    petName: '구름이',
    title: '구름이의 그림일기',
    periodStart: DateTime(2026, 9, 1),
    periodEnd: DateTime(2026, 11, 30),
    coverPhotoId: _mascot,
    entries: [
      for (var i = 0; i < 38; i++)
        BookDiaryEntry(
          id: 'sample-$i',
          date: DateTime(2026, 9, 1).add(Duration(days: i * 2)),
          weather: BookWeather.values[i % BookWeather.values.length],
          activities: const [
            ['산책', '간식'],
            ['낮잠'],
            ['놀이', '목욕'],
          ][i % 3],
          text: _texts[i % _texts.length],
          photos: [if (i.isEven) const BookPhoto(id: _mascot, widthPx: 0, heightPx: 0)],
        ),
    ],
  );
  Uint8List? load(String id) => File(id).existsSync() ? File(id).readAsBytesSync() : null;

  for (final binding in BookBinding.values) {
    final spec = BookSpec.a5.withBinding(binding);
    final result = layoutBook(input, spec: spec);
    if (result is! BookLayoutOk) throw StateError('견본 배치 실패: $result');
    final layout = result.layout;
    final dir = Directory('$outDir/${binding.name}_${layout.pageCount}')..createSync(recursive: true);
    final interior = await renderBookPdf(layout, spec: spec, fonts: fonts, loadPhoto: load, printBleedMm: spec.bleedMm);
    File('${dir.path}/interior.pdf').writeAsBytesSync(interior);
    stdout.writeln('wrote ${dir.path}/interior.pdf (${layout.pageCount}쪽, 154×216mm)');
    if (binding == BookBinding.perfect) {
      final spine = settings.spineMm(layout.pageCount);
      if (spine == null) throw StateError('가격표에 print.perfect.spineMmPerPage·spineMmBase가 없어요');
      final cover = await renderBookCoverSpreadPdf(
        layout.pages.whereType<CoverPage>().first,
        spec: spec,
        fonts: fonts,
        loadPhoto: load,
        spineMm: spine,
      );
      File('${dir.path}/cover.pdf').writeAsBytesSync(cover);
      stdout.writeln('wrote ${dir.path}/cover.pdf (책등 ${spine.toStringAsFixed(2)}mm)');
    }
  }
}
