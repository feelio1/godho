// 빈 일기 화면의 견본 그림일기 장(assets/diary/sample_page.png, 1x·2x)을 만든다
// (4차 업데이트 K-6, 6차-2부터 공책형 공유판 — 3:4, 원고지 8칸). 앱 실행 중에는 그리지 않고, 이
// 스크립트로 만든 PNG를 에셋으로 넣는다 — 실제 엔진(layoutSingleDiary)·렌더러
// (renderBookPdf)를 그대로 쓰고, PDF → PNG 변환은 poppler의 pdftoppm을 쓴다.
//
//   dart run tool/diary_sample/make_sample_page.dart [양식 견본 폴더]
//
// 사진카드형(폴라로이드형) 견본 PNG(가로 1080px)도 같이 만들어 [양식 견본 폴더]
// (기본 build/diary_samples, 저장소에 넣지 않음)에 둔다 — 앱 에셋에는 넣지 않는다.
// 네컷형 견본은 만들지 않는다(같은 그림 4장이 반복돼 견본으로 어색하다).
//
// 견본이라 사진 자리에 구름이 그림을 쓴다(사용자 일기 장·책에는 마스코트를
// 넣지 않는다).
import 'dart:io';

import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/page_templates.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';

const _mascot = 'assets/mascot/janggureum.png';

Future<void> main(List<String> args) async {
  final samplesDir = args.isNotEmpty ? args.first : 'build/diary_samples';
  final fonts = BookRenderFonts(
    handwriting: File('assets/fonts/nanum_pen_script/NanumPenScript-Regular.ttf').readAsBytesSync(),
    label: File('assets/fonts/IBMPlexSansKR-Regular.ttf').readAsBytesSync(),
  );
  BookDiaryEntry entry(int photos) => BookDiaryEntry(
        id: 'sample',
        date: DateTime(2026, 11, 14),
        weather: BookWeather.sunny,
        activities: const ['산책', '간식'],
        text: '낙엽 위를 걸으니 바스락 소리가 났다. 신나서 꼬리를 흔들었다.',
        photos: [for (var i = 0; i < photos; i++) const BookPhoto(id: _mascot, widthPx: 0, heightPx: 0)],
      );

  Future<void> render(DiaryPageTemplate template, int photos, List<(int, String)> outputs) async {
    // 앱과 같은 공유·화면용 배치(공책형은 원고지 8칸 장, 6차-2).
    final pages = layoutSingleDiary(entry(photos), template: template, petName: '구름이', notebookLayout: NotebookLayout.sheet);
    final pdf = await renderBookPdf(
      BookLayout([pages.first]),
      spec: BookSpec.a5,
      fonts: fonts,
      loadPhoto: (id) => File(id).readAsBytesSync(),
      pageNumbers: false,
      canvas: kDiaryPageCanvas,
    );
    final tmp = await Directory.systemTemp.createTemp('sample_page');
    final pdfFile = File('${tmp.path}/sample.pdf')..writeAsBytesSync(pdf);
    for (final (width, out) in outputs) {
      await File(out).parent.create(recursive: true);
      final result = await Process.run('pdftoppm', [
        '-png',
        '-singlefile',
        '-scale-to-x',
        '$width',
        '-scale-to-y',
        '-1',
        pdfFile.path,
        out,
      ]);
      if (result.exitCode != 0) throw StateError('pdftoppm 실패: ${result.stderr}');
      stdout.writeln('wrote $out.png');
    }
    await tmp.delete(recursive: true);
  }

  // 앱 에셋: 공책형 3:4판.
  await render(DiaryPageTemplate.notebook, 1, [(320, 'assets/diary/sample_page'), (640, 'assets/diary/2.0x/sample_page')]);
  // 완료 보고·SNS 안내용 견본(앱 에셋 아님).
  await render(DiaryPageTemplate.polaroid, 2, [(1080, '$samplesDir/sample_polaroid')]);
}
