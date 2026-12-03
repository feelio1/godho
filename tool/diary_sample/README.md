# 그림일기 견본 도구 (`tool/diary_sample`)

## 앱 견본 그림일기 장 — `make_sample_page.dart`

빈 일기 화면의 견본 그림일기 장(`assets/diary/sample_page.png`, 1x·2x)과 사진카드·사진관(`sample_photo_strip.png`, 공유판) 견본 PNG를 만든다. 양식 견본은 앱 에셋이 아니다(기본 `build/diary_samples/`).

```bash
dart run tool/diary_sample/make_sample_page.dart [양식 견본 폴더]
```

## 견본 인쇄용 PDF — `make_print_samples.dart` (9차)

구름이 견본 일기로 **중철 40쪽·무선 40쪽** 인쇄용 파일을 만든다. 운영자가 북토리(중철)·와우프레스(무선)에
견본 1권씩 주문해 색·종이·제본·책등을 확인하는 용도다(앱 에셋 아님, 저장소에 넣지 않음).

```bash
dart run tool/diary_sample/make_print_samples.dart tool/shop_admin/book_pricing.example.json
```

- 첫 인자는 Firestore `config/book_pricing`과 같은 형식의 가격표 json — 무선 책등 두께
  (`print.perfect.spineMmPerPage × 내지 쪽수 + spineMmBase`)를 여기서 읽는다. 예시 파일의 숫자는 예시일 뿐이니
  와우프레스 값으로 고친 파일을 넣는다.
- 결과(기본 `build/print_samples/`, 두 번째 인자로 바꿀 수 있음):
  - `saddle_40/interior.pdf` — 표지 포함 전체 40쪽, 쪽 순서대로
  - `perfect_40/interior.pdf` — 40쪽(앞표지 그림이 첫 내지 쪽에도 들어간다) + `perfect_40/cover.pdf` — 펼침면
    (도련 3 + 뒤표지 148 + 책등 + 앞표지 148 + 도련 3mm, 높이 216mm). 책등이 6mm보다 좁으면 책등 글자 없음.
    뒤표지는 크림 바탕만(펫클·바코드·가격 없음).
- 모든 쪽은 도련 3mm를 더한 154×216mm, 배경은 도련까지 채운다. 견본이라 사진 자리에 구름이 그림이 들어간다
  (사용자 책에는 넣지 않는다). 견본 사진이 PNG라 파일이 크다(실제 주문은 일기 사진 JPEG을 그대로 넣어 훨씬 작다).
