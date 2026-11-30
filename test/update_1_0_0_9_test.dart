import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:petcliniccheck/data/app_analytics.dart';
import 'package:petcliniccheck/data/start_focus_prefs.dart';
import 'package:petcliniccheck/diary_book/providers/diary_book_switch.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';
import 'package:petcliniccheck/screens/onboarding_gate.dart';
import 'package:petcliniccheck/shop/providers/shop_providers.dart';
import 'package:petcliniccheck/utils/keep_words.dart';

class _FakeAnalytics extends AppAnalytics {
  final events = <(String, Map<String, Object>)>[];
  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async => events.add((name, parameters));
}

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

  group('S-1·S-2 온보딩 한 장 + 시작 고르기', () {
    late _FakeAnalytics analytics;

    Future<void> pumpGate(
      WidgetTester tester, {
      Map<String, Object> prefs = const {},
      Stream<bool>? shop,
      Stream<bool>? book,
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      analytics = _FakeAnalytics();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          diaryBookEnabledProvider.overrideWith((ref) => book ?? Stream.value(false)),
          shopEnabledProvider.overrideWith((ref) => shop ?? Stream.value(false)),
          appAnalyticsProvider.overrideWithValue(analytics),
        ],
        child: const MaterialApp(home: OnboardingGate(child: Text('메인 화면'))),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tapStart(WidgetTester tester) async {
      await tester.ensureVisible(find.text('시작하기'));
      await tester.tap(find.text('시작하기'));
      await tester.pumpAndSettle();
    }

    Future<String?> savedFocus() async => (await SharedPreferences.getInstance()).getString(StartFocusPrefs.key);

    testWidgets('온보딩에 "할 수 있는 것 3줄"이 없고, [시작하기]는 시작 고르기로', (tester) async {
      await pumpGate(tester);
      for (final old in ['병원 기록 · 동네 진료비', '우리 아이 일기 · 진료기록', '예약 알림 · 캘린더', '동물병원 가기 전에\n확인하세요']) {
        expect(find.text(old), findsNothing);
      }
      await tapStart(tester);
      expect(find.text(keepWords('무엇부터 해 볼까요?')), findsOneWidget);
      expect(find.text('나중에 내 정보 > 설정에서 바꿀 수 있어요'), findsOneWidget);
      expect(find.text('메인 화면'), findsNothing);
    });

    testWidgets('카드를 누르면 저장하고 본편으로 — 이벤트 start_focus_selected', (tester) async {
      await pumpGate(tester, book: Stream.value(true));
      await tapStart(tester);
      await tester.tap(find.text('우리 아이 그림일기'));
      await tester.pumpAndSettle();
      expect(find.text('메인 화면'), findsOneWidget);
      expect(await savedFocus(), 'diary');
      expect(analytics.events.map((e) => '${e.$1} ${e.$2}'), ['start_focus_selected {focus: diary}']);
      expect((await SharedPreferences.getInstance()).getBool('onboarding_seen_v1'), isTrue);
    });

    testWidgets('[건너뛰기] = hospital, 이벤트 focus: skipped', (tester) async {
      await pumpGate(tester);
      await tapStart(tester);
      await tester.tap(find.text('건너뛰기'));
      await tester.pumpAndSettle();
      expect(find.text('메인 화면'), findsOneWidget);
      expect(await savedFocus(), 'hospital');
      expect(analytics.events.map((e) => '${e.$1} ${e.$2}'), ['start_focus_selected {focus: skipped}']);
    });

    testWidgets('온보딩을 이미 본 기존 사용자는 시작 고르기를 보지 않는다(값 없음 = hospital)', (tester) async {
      await pumpGate(tester, prefs: {'onboarding_seen_v1': true});
      expect(find.text('메인 화면'), findsOneWidget);
      expect(find.text(keepWords('무엇부터 해 볼까요?')), findsNothing);
      expect(await savedFocus(), isNull);
      expect(await const StartFocusPrefs().load(), isNull);
      expect(kDefaultStartFocus, StartFocus.hospital);
    });

    testWidgets('용품 카드는 쇼핑 스위치가 열렸을 때만 — 닫힘·오류·로딩이면 없음', (tester) async {
      for (final (shop, visible) in [
        (Stream.value(true), true),
        (Stream.value(false), false),
        (Stream<bool>.error(StateError('offline')), false),
        (const Stream<bool>.empty(), false),
      ]) {
        await pumpGate(tester, shop: shop);
        await tapStart(tester);
        expect(find.text('우리 아이 용품'), visible ? findsOneWidget : findsNothing);
        expect(find.text('동물병원 확인'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('그림일기 스위치가 닫히면 일기 카드는 "우리 아이 일기 · 진료기록"', (tester) async {
      await pumpGate(tester, book: Stream.value(false));
      await tapStart(tester);
      expect(find.text('우리 아이 일기 · 진료기록'), findsOneWidget);
      expect(find.text('일기와 진료기록을 한곳에'), findsOneWidget);
      expect(find.textContaining('그림일기'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await pumpGate(tester, book: Stream.value(true));
      await tapStart(tester);
      expect(find.text('우리 아이 그림일기'), findsOneWidget);
      expect(find.text('사진 한 장으로 그림일기 한 장'), findsOneWidget);
    });

    testWidgets('온보딩·시작 고르기에 혜택·"무료"·압박 문구 없음', (tester) async {
      await pumpGate(tester, shop: Stream.value(true), book: Stream.value(true));
      bool bait() => ['무료', '혜택', '이벤트', '할인', '지금 바로', '연속']
          .any((w) => find.textContaining(w).evaluate().isNotEmpty);
      expect(bait(), isFalse);
      await tapStart(tester);
      expect(bait(), isFalse);
    });
  });
}
