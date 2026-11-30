import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:petcliniccheck/diary_book/providers/diary_book_switch.dart';
import 'package:petcliniccheck/shop/providers/shop_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:petcliniccheck/screens/onboarding_gate.dart';
import 'package:petcliniccheck/utils/keep_words.dart';

void main() {
  Widget app() => ProviderScope(
        overrides: [
          diaryBookEnabledProvider.overrideWith((ref) => Stream.value(false)),
          shopEnabledProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: const MaterialApp(home: OnboardingGate(child: Text('메인 화면'))),
      );

  testWidgets('처음 실행이면 온보딩 → [시작하기] → 시작 고르기 → 고르면 본편', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('시작하기'), findsOneWidget);
    expect(find.text('메인 화면'), findsNothing);

    await tester.ensureVisible(find.text('시작하기'));
    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();
    expect(find.text('메인 화면'), findsNothing);
    expect(find.text('건너뛰기'), findsOneWidget);

    await tester.tap(find.text('건너뛰기'));
    await tester.pumpAndSettle();
    expect(find.text('메인 화면'), findsOneWidget);
    expect(find.text('시작하기'), findsNothing);
  });

  testWidgets('이미 온보딩을 본 기기(플래그 true)는 바로 본편을 보여준다', (tester) async {
    SharedPreferences.setMockInitialValues({'onboarding_seen_v1': true});
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('메인 화면'), findsOneWidget);
    expect(find.text('시작하기'), findsNothing);
    expect(find.text('건너뛰기'), findsNothing);
  });

  testWidgets('온보딩은 한 장 — 펫클·한 줄·공공데이터 안내·로그인', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('펫클'), findsOneWidget);
    expect(find.text(keepWords('우리 아이 기록과\n동물병원 정보를 한곳에')), findsOneWidget);
    expect(find.text('공공데이터 기반 · 병원으로부터 비용을 받지 않아요'), findsOneWidget);
    expect(find.text('이미 계정이 있어요 · 로그인'), findsOneWidget);
  });
}
