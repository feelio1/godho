import 'package:flutter_riverpod/legacy.dart';

/// 하단 탭 순서(7차 S-4) — 홈 / 우리 아이 / 병원 / 쇼핑 / 내 정보. 메인 화면의
/// 탭 화면([IndexedStack])과 하단 막대는 둘 다 이 enum 순서대로 만든다 — 호출부는
/// 숫자를 직접 쓰지 않고 `.index`를 쓴다(순서가 또 바뀌어도 깨지지 않게).
///
/// `map`은 과거 "지도" 탭 시절 이름 그대로지만 라벨은 "병원"이다(검색 중심 화면,
/// 지도는 그 안의 보기 하나).
enum AppTab { home, pet, map, shop, my }

/// 하단 막대 라벨.
String appTabLabel(AppTab tab) => switch (tab) {
      AppTab.home => '홈',
      AppTab.pet => '우리 아이',
      AppTab.map => '병원',
      AppTab.shop => '쇼핑',
      AppTab.my => '내 정보',
    };

/// Index of the selected bottom-tab.
final selectedTabProvider = StateProvider<int>((ref) => AppTab.home.index);
