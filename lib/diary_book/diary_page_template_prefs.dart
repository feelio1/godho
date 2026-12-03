import 'package:shared_preferences/shared_preferences.dart';

import 'page_templates.dart';

/// 마지막으로 고른 그림일기 장 양식(6차 M-4) — 기기 로컬(SharedPreferences,
/// 계정·서버 무관). 읽기·쓰기가 실패해도 예외를 던지지 않는다(공책형으로).
class DiaryPageTemplatePrefs {
  const DiaryPageTemplatePrefs();

  static const _key = 'diary_page_template_v1';

  Future<DiaryPageTemplate?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final name = prefs.getString(_key);
      for (final t in DiaryPageTemplate.values) {
        if (t.name == name) return t;
      }
    } catch (_) {}
    return null;
  }

  Future<void> save(DiaryPageTemplate template) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, template.name);
    } catch (_) {}
  }
}

/// 기억한 양식이 없을 때의 기본 양식 — 사진관형(사진관 지시서, 그 일기에서 못 쓰면 공책형).
const DiaryPageTemplate kDefaultDiaryPageTemplate = DiaryPageTemplate.photoStrip;

/// 이 일기에서 처음 보여 줄 양식 — 기억한 양식이 있으면 이 일기에서 쓸 수 있을 때 그것,
/// 기억이 없으면 사진관형(사진 2장 이상일 때), 그 밖에는 공책형.
DiaryPageTemplate initialDiaryPageTemplate(DiaryPageTemplate? remembered, int photoCount) {
  final wanted = remembered ?? kDefaultDiaryPageTemplate;
  return diaryPageTemplateAvailable(wanted, photoCount) ? wanted : DiaryPageTemplate.notebook;
}

/// 못 쓰는 양식 칩을 눌렀을 때의 회색 안내(공책형은 늘 쓸 수 있어 null).
String? diaryPageTemplateUnavailableNotice(DiaryPageTemplate template) => switch (template) {
      DiaryPageTemplate.notebook => null,
      DiaryPageTemplate.polaroid => '사진이 1장 이상 있을 때 쓸 수 있어요',
      DiaryPageTemplate.fourCut || DiaryPageTemplate.photoStrip => '사진이 2장 이상 있을 때 쓸 수 있어요',
    };

/// 칩 이름 — 폴라로이드형(코드 이름 polaroid)은 "사진카드", 사진관형(photoStrip)은 "사진관".
String diaryPageTemplateLabel(DiaryPageTemplate template) => switch (template) {
      DiaryPageTemplate.notebook => '공책',
      DiaryPageTemplate.polaroid => '사진카드',
      DiaryPageTemplate.fourCut => '네컷',
      DiaryPageTemplate.photoStrip => '사진관',
    };

/// 글이 잘린 양식을 보고 있을 때 이미지 아래 안내.
const String kDiaryPageTruncatedNotice = '글이 길어서 앞부분만 들어가요';
