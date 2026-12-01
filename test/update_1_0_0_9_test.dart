import 'dart:async';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:petcliniccheck/ads/global_banner_ad.dart';
import 'package:petcliniccheck/data/app_analytics.dart';
import 'package:petcliniccheck/data/bundle_loader.dart';
import 'package:petcliniccheck/data/start_focus_prefs.dart';
import 'package:petcliniccheck/data/user_repository.dart';
import 'package:petcliniccheck/main.dart';
import 'package:petcliniccheck/diary/data/diary_repository.dart';
import 'package:petcliniccheck/diary/models/diary.dart';
import 'package:petcliniccheck/diary/providers/diary_providers.dart';
import 'package:petcliniccheck/diary/screens/today_diary_row.dart';
import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/diary_page_image_service.dart';
import 'package:petcliniccheck/diary_book/page_templates.dart';
import 'package:petcliniccheck/diary_book/providers/diary_book_switch.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';
import 'package:petcliniccheck/models/hospital_bundle.dart';
import 'package:petcliniccheck/models/pet.dart';
import 'package:petcliniccheck/providers/auth_provider.dart';
import 'package:petcliniccheck/providers/bundle_provider.dart';
import 'package:petcliniccheck/providers/effective_pets_provider.dart';
import 'package:petcliniccheck/providers/location_provider.dart';
import 'package:petcliniccheck/providers/nav_provider.dart';
import 'package:petcliniccheck/providers/start_focus_provider.dart';
import 'package:petcliniccheck/screens/home_screen.dart';
import 'package:petcliniccheck/screens/onboarding_gate.dart';
import 'package:petcliniccheck/shop/data/shop_repository.dart';
import 'package:petcliniccheck/shop/models/cart_item.dart';
import 'package:petcliniccheck/shop/models/product.dart';
import 'package:petcliniccheck/shop/models/seller.dart';
import 'package:petcliniccheck/shop/providers/shop_providers.dart';
import 'package:petcliniccheck/start_focus/start_focus_setting.dart';
import 'package:petcliniccheck/utils/keep_words.dart';
import 'package:petcliniccheck/widgets/fee_summary_card.dart';
import 'package:petcliniccheck/widgets/home_shop_recommendation.dart';

class _FakeAnalytics extends AppAnalytics {
  final events = <(String, Map<String, Object>)>[];
  @override
  Future<void> logEvent(String name, Map<String, Object> parameters) async => events.add((name, parameters));
}

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  String? get displayName => '구르미';

  @override
  String? get email => 'member@example.com';

  @override
  bool get isAnonymous => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDiaryRepository implements DiaryRepository {
  final List<Diary> diaries;

  _FakeDiaryRepository(this.diaries);

  @override
  Future<int> countDiariesForPet(String uid, String petId) async => diaries.where((d) => d.petIds.contains(petId)).length;

  @override
  Future<Diary?> fetchDiary(String uid, String diaryId) async => diaries.where((d) => d.id == diaryId).firstOrNull;

  @override
  Future<DiaryPage> fetchDiaries(String uid, {int limit = 20, Object? cursor}) async =>
      DiaryPage(diaries: diaries.take(limit).toList());

  @override
  Future<List<Diary>> fetchDiariesForMonth(String uid, DateTime month) async =>
      diaries.where((d) => d.date.year == month.year && d.date.month == month.month).toList();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('${invocation.memberName}');
}

class _FakePageService extends DiaryPageImageService {
  final Directory dir;

  _FakePageService(this.dir);

  @override
  Future<List<File>> generate(
    BookDiaryEntry entry, {
    required bool share,
    BookSpec spec = BookSpec.a5,
    DiaryPageTemplate template = DiaryPageTemplate.notebook,
    String petName = '',
  }) async {
    final f = File('${dir.path}/${entry.id}_view_0.png');
    f.writeAsBytesSync(img.encodePng(img.Image(width: 3, height: 4)));
    return [f];
  }
}

class _FakeShopRepository implements ShopRepository {
  final List<Product> products;

  _FakeShopRepository(this.products);

  @override
  Future<ProductPage> fetchProducts({
    ProductCategory? category,
    PetTypeTag? petType,
    LifeStageTag? lifeStage,
    int limit = 20,
    Object? cursor,
  }) async =>
      ProductPage(products: [for (final p in products) if (category == null || p.category == category) p]);

  @override
  Future<Seller?> fetchSeller(String sellerId) async => null;

  @override
  Stream<List<CartItem>> streamCart(String uid) => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError('${invocation.memberName}');
}

/// 위치 권한 요청이 있었는지 센다(앱 시작 시 요청 금지 확인).
class _SpyLocation extends LocationNotifier {
  static int requests = 0;

  @override
  Future<Position?> build() async => null;

  @override
  Future<void> requestAndFetch() async => requests++;
}

const _pet = Pet(id: 'account:p1', name: '구름이', species: PetSpecies.dog);

Diary _diary(String id, DateTime date, {String text = '오늘은 공원에서 낙엽을 밟았다.'}) => Diary(
      id: id,
      date: date,
      petIds: const ['account:p1'],
      weather: DiaryWeather.sunny,
      activities: const [DiaryActivity.walk],
      text: text,
      createdAt: date,
      updatedAt: date,
    );

Product _product(String id, {ProductCategory category = ProductCategory.food, int day = 1}) => Product(
      id: id,
      sellerId: 'aggaeng',
      name: '상품 $id',
      category: category,
      price: 10000,
      status: ProductStatus.active,
      petTypes: const [PetTypeTag.dog],
      createdAt: DateTime(2026, 11, day),
      updatedAt: DateTime(2026, 11, day),
    );

/// 손글씨 한 줄은 keepWords로 보이지 않는 문자가 섞여 있다 — 빼고 비교한다.
Finder _plain(String text) => find.byWidgetPredicate((w) => w is Text && w.data?.replaceAll('⁠', '') == text);
Finder _plainContaining(String text) => find.byWidgetPredicate(
      (w) => w is Text && (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('\u2060', '').contains(text),
    );

void main() {
  group('S-0 스티커 모래색', () {
    test('스티커 모래색 #D9C8A8, 렌더러 버전 8 이상, 버전 1.0.0+9 이후', () {
      expect(BookPalette.stickerSand.toInt() & 0xFFFFFF, 0xD9C8A8);
      expect(BookPalette.templateColors, contains(BookPalette.stickerSand));
      expect(kBookRendererVersion, greaterThanOrEqualTo(8));
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(int.parse(RegExp(r'\nversion: 1\.0\.0\+(\d+)\n').firstMatch(pubspec)!.group(1)!), greaterThanOrEqualTo(9));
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
      await tester.tap(_plain('우리 아이 그림일기'));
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
        expect(_plain('우리 아이 용품'), visible ? findsOneWidget : findsNothing);
        expect(_plain('동물병원 확인'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('그림일기 스위치가 닫히면 일기 카드는 "우리 아이 일기 · 진료기록"', (tester) async {
      await pumpGate(tester, book: Stream.value(false));
      await tapStart(tester);
      expect(_plain('우리 아이 일기 · 진료기록'), findsOneWidget);
      expect(_plain('일기와 진료기록을 한곳에'), findsOneWidget);
      expect(find.textContaining('그림일기'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await pumpGate(tester, book: Stream.value(true));
      await tapStart(tester);
      expect(_plain('우리 아이 그림일기'), findsOneWidget);
      expect(_plain('사진 한 장으로 그림일기 한 장'), findsOneWidget);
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

  group('S-3 주제별 홈', () {
    late Directory dir;
    late HospitalBundle bundle;
    setUpAll(() async {
      // 병원 번들은 한 번만 읽어 둔다 — rootBundle 캐시가 테스트마다 다른 가짜 시계에 묶이지 않게.
      bundle = await const BundleLoader().load();
      await initializeDateFormatting('ko_KR');
      await initializeDateFormatting('ko');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
        'plugins.flutter.io/google_mobile_ads',
        (message) async => const StandardMethodCodec().encodeSuccessEnvelope(null),
      );
    });
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('s3');
      _SpyLocation.requests = 0;
    });
    tearDown(() => dir.delete(recursive: true));

    final products = [
      _product('p1', day: 1),
      _product('p2', category: ProductCategory.apparel, day: 9),
      _product('p3', day: 5),
    ];

    Future<void> pumpHome(
      WidgetTester tester, {
      required String? focus,
      bool loggedIn = false,
      List<Pet> pets = const [],
      List<Diary> diaries = const [],
      bool book = true,
      Stream<bool>? shop,
    }) async {
      tester.view.physicalSize = const Size(360, 5200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'onboarding_seen_v1': true, StartFocusPrefs.key: ?focus});
      final overrides = <Override>[
        authStateProvider.overrideWith((ref) => Stream<User?>.value(loggedIn ? _FakeUser() : null)),
        effectivePetsProvider.overrideWith((ref) async => pets),
        diaryRepositoryProvider.overrideWithValue(_FakeDiaryRepository(diaries)),
        diaryBookEnabledProvider.overrideWith((ref) => Stream.value(book)),
        shopEnabledProvider.overrideWith((ref) => shop ?? Stream.value(false)),
        shopRepositoryProvider.overrideWithValue(_FakeShopRepository(products)),
        userRepositoryProvider.overrideWithValue(UserRepository(firestore: FakeFirebaseFirestore())),
        diaryPageImageServiceProvider.overrideWithValue(_FakePageService(dir)),
        locationProvider.overrideWith(_SpyLocation.new),
        bundleProvider.overrideWith((ref) async => bundle),
      ];
      await tester.pumpWidget(ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => ref.watch(bundleProvider).hasValue ? const HomeScreen() : const SizedBox(),
          ),
        ),
      ));
      // 병원 번들(에셋 JSON)을 다 읽을 때까지 — 앱에서도 MainShell이 번들을 읽은 뒤 홈을 그린다.
      for (var i = 0; i < 50 && find.byType(HomeScreen).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void expectAdLast(WidgetTester tester, Finder list) {
      final ad = tester.getTopLeft(find.byType(GlobalBannerAd)).dy;
      for (final e in find.descendant(of: list, matching: find.byType(Text)).evaluate()) {
        final box = e.renderObject as RenderBox?;
        if (box == null || !box.attached) continue;
        expect(box.localToGlobal(Offset.zero).dy, lessThan(ad), reason: '${(e.widget as Text).data}');
      }
    }

    testWidgets('값이 없으면 동물병원 홈 — 우리 아이 영역은 바로가기 아래, 쇼핑 추천은 그 뒤, 광고는 맨 끝', (tester) async {
      await pumpHome(tester, focus: null, loggedIn: true, pets: const [_pet], shop: Stream.value(true));
      expect(find.byKey(const ValueKey('hospital_home')), findsOneWidget);
      final shortcuts = tester.getTopLeft(find.byKey(const ValueKey('hospital_home_shortcuts'))).dy;
      final fee = tester.getTopLeft(find.byType(FeeSummaryCard)).dy;
      final diaryRow = tester.getTopLeft(find.byType(TodayDiaryRow)).dy;
      final shopRec = tester.getTopLeft(find.byType(HomeShopRecommendation)).dy;
      final ad = tester.getTopLeft(find.byType(GlobalBannerAd)).dy;
      expect(fee, lessThan(shortcuts));
      expect(shortcuts, lessThan(diaryRow));
      expect(diaryRow, lessThan(shopRec));
      expect(shopRec, lessThan(ad));
      // 쇼핑 추천 바로 위는 병원 데이터 카드가 아니다(우리 아이 영역·바로가기가 사이에).
      expect(shopRec - tester.getBottomLeft(find.byType(FeeSummaryCard)).dy, greaterThan(100));
      expectAdLast(tester, find.byKey(const ValueKey('hospital_home')));
      expect(_SpyLocation.requests, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('그림일기 홈 · 반려동물 있음: 오늘 카드 → 장 모음(장 수·썸네일·만들기) → 바로가기 → 광고', (tester) async {
      final now = DateTime.now();
      final diaries = [for (var i = 1; i <= 8; i++) _diary('d$i', now.subtract(Duration(days: i)))];
      await pumpHome(tester, focus: 'diary', loggedIn: true, pets: const [_pet], diaries: diaries);
      expect(find.byKey(const ValueKey('diary_home')), findsOneWidget);
      expect(find.text('일기 쓰기'), findsOneWidget);
      expect(find.text('그림일기 8장이 모였어요'), findsOneWidget);
      expect(find.text('나만 볼 수 있어요'), findsWidgets);
      expect(find.bySemanticsLabel(RegExp('그림일기 장')), findsWidgets);
      expect(find.text('그림일기 만들기'), findsOneWidget);
      final today = tester.getTopLeft(find.byKey(const ValueKey('diary_home_today'))).dy;
      final pages = tester.getTopLeft(find.byKey(const ValueKey('diary_home_pages'))).dy;
      final panel = tester.getTopLeft(find.byKey(const ValueKey('home_shortcut_panel'))).dy;
      expect(today, lessThan(pages));
      expect(pages, lessThan(panel));
      expect(find.text('동물병원 확인하기'), findsOneWidget);
      expectAdLast(tester, find.byKey(const ValueKey('diary_home')));
      expect(_SpyLocation.requests, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('그림일기 홈 · 오늘 이미 썼으면 [오늘 일기 보기]', (tester) async {
      await pumpHome(tester, focus: 'diary', loggedIn: true, pets: const [_pet], diaries: [_diary('t', DateTime.now())]);
      expect(find.text('오늘 일기 보기'), findsOneWidget);
      expect(find.text('일기 쓰기'), findsNothing);
    });

    testWidgets('그림일기 홈 · 0마리: 견본 + 등록 안내 + [반려동물 등록]', (tester) async {
      await pumpHome(tester, focus: 'diary', loggedIn: true);
      expect(find.text('견본'), findsOneWidget);
      expect(_plain('우리 아이를 등록하면 일기를 쓸 수 있어요'), findsOneWidget);
      expect(find.text('반려동물 등록'), findsOneWidget);
      expect(find.text('동물병원 확인하기'), findsOneWidget);
    });

    testWidgets('그림일기 홈 · 게스트: 견본 + 손글씨 + [로그인하고 일기 쓰기] + 나만 볼 수 있어요', (tester) async {
      await pumpHome(tester, focus: 'diary');
      expect(find.text('견본'), findsOneWidget);
      expect(_plain('일기를 쓰면 이렇게 그림일기 장이 돼요'), findsOneWidget);
      expect(find.text('로그인하고 일기 쓰기'), findsOneWidget);
      expect(find.text('나만 볼 수 있어요'), findsOneWidget);
      expect(_plainContaining('로그인 없이'), findsOneWidget);
      expectAdLast(tester, find.byKey(const ValueKey('diary_home')));
    });

    testWidgets('그림일기 스위치가 닫히면 견본·썸네일·만들기 없이 최근 일기 3편', (tester) async {
      final now = DateTime.now();
      final diaries = [for (var i = 1; i <= 5; i++) _diary('d$i', now.subtract(Duration(days: i)), text: '일기 $i')];
      await pumpHome(tester, focus: 'diary', loggedIn: true, pets: const [_pet], diaries: diaries, book: false);
      expect(find.byKey(const ValueKey('diary_home_recent')), findsOneWidget);
      expect(find.text('일기 1'), findsOneWidget);
      expect(find.text('일기 3'), findsOneWidget);
      expect(find.text('일기 4'), findsNothing);
      expect(find.text('그림일기 만들기'), findsNothing);
      expect(find.text('견본'), findsNothing);
      expect(find.textContaining('그림일기'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await pumpHome(tester, focus: 'diary', book: false);
      expect(find.text('견본'), findsNothing);
      expect(find.text('로그인하고 일기 쓰기'), findsOneWidget);
    });

    testWidgets('쇼핑 홈: 스위치가 닫혔거나 오류면 동물병원 홈', (tester) async {
      for (final shop in [Stream.value(false), Stream<bool>.error(StateError('x')), const Stream<bool>.empty()]) {
        await pumpHome(tester, focus: 'shop', shop: shop);
        expect(find.byKey(const ValueKey('hospital_home')), findsOneWidget);
        expect(find.byKey(const ValueKey('shop_home')), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('쇼핑 홈: 배송 띠 → 추천 → 카테고리 → 새 상품(최신순) → 바로가기 → 직판 고지 → 광고, 병원 데이터 카드 없음', (tester) async {
      await pumpHome(tester, focus: 'shop', loggedIn: true, pets: const [_pet], shop: Stream.value(true));
      expect(find.byKey(const ValueKey('shop_home')), findsOneWidget);
      expect(find.byType(FeeSummaryCard), findsNothing);
      expect(find.text('동물병원 가기 전에\n확인하세요'), findsNothing);
      expect(find.textContaining('인허가 기록'), findsNothing);
      expect(find.text('구름이에게 맞는'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop_home_categories')), findsOneWidget);
      // 상품이 있는 카테고리만: 사료(food)·옷(apparel).
      expect(find.descendant(of: find.byKey(const ValueKey('shop_home_categories')), matching: find.byType(OutlinedButton)),
          findsNWidgets(2));
      final grid = find.byKey(const ValueKey('shop_home_new'));
      final names = find
          .descendant(of: grid, matching: find.textContaining('상품 '))
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .toList();
      expect(names, ['상품 p2', '상품 p3', '상품 p1']);
      expect(find.text('쇼핑 전체 보기'), findsOneWidget);
      expect(find.text('우리 아이 그림일기'), findsOneWidget);
      expect(find.text('판매자는 아깽이상점이고, 상품은 공급업체에서 직접 보내요.'), findsOneWidget);
      for (final bad in ['마감 임박', '%', '특가', '할인']) {
        expect(find.textContaining(bad), findsNothing);
      }
      expectAdLast(tester, find.byKey(const ValueKey('shop_home')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('세 홈 어디에도 "연속" 문구 없음, 시작 시 위치 요청 없음', (tester) async {
      final diaries = [_diary('d1', DateTime.now().subtract(const Duration(days: 1)))];
      for (final focus in ['diary', 'hospital', 'shop']) {
        await pumpHome(tester, focus: focus, loggedIn: true, pets: const [_pet], diaries: diaries, shop: Stream.value(true));
        expect(_plainContaining('연속'), findsNothing);
        expect(_plainContaining('남은'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
      expect(_SpyLocation.requests, 0);
    });
  });

  group('S-4 탭 순서 · S-5 설정 홈 화면', () {
    testWidgets('앱 하단 막대는 enum 순서 그대로 — 홈·우리 아이·병원·쇼핑·내 정보, 시작은 홈 탭', (tester) async {
      SharedPreferences.setMockInitialValues({'onboarding_seen_v1': true});
      await tester.pumpWidget(const ProviderScope(child: PetClinicCheckApp()));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump();
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.destinations.map((d) => (d as NavigationDestination).label), ['홈', '우리 아이', '병원', '쇼핑', '내 정보']);
      expect(bar.destinations.map((d) => (d as NavigationDestination).label), AppTab.values.map(appTabLabel));
      expect(bar.selectedIndex, AppTab.home.index);
      // 병원(지도) 탭은 처음 열 때 만든다 — 시작 때 위치 권한을 묻지 않게.
      expect(find.byType(IndexedStack), findsOneWidget);
      expect(find.text('지도'), findsNothing);
    });

    testWidgets('설정 > 홈 화면: 지금 값 표시, 시트에서 고르면 홈이 바로 바뀐다(용품 카드는 쇼핑 열림일 때만)', (tester) async {
      SharedPreferences.setMockInitialValues({'onboarding_seen_v1': true});
      Future<void> pumpSettings(Stream<bool> shop) async {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            diaryBookEnabledProvider.overrideWith((ref) => Stream.value(true)),
            shopEnabledProvider.overrideWith((ref) => shop),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  const StartFocusSettingTile(),
                  Consumer(builder: (context, ref, _) => Text('홈=${effectiveHomeFocus(ref).name}')),
                ],
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
      }

      await pumpSettings(Stream.value(false));
      expect(find.text('동물병원'), findsOneWidget);
      expect(find.text('홈=hospital'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('settings_home_focus')));
      await tester.pumpAndSettle();
      expect(_plain('우리 아이 용품'), findsNothing);
      await tester.tap(_plain('우리 아이 그림일기'));
      await tester.pumpAndSettle();
      expect(find.text('홈=diary'), findsOneWidget);
      expect(find.text('그림일기'), findsOneWidget);
      expect((await SharedPreferences.getInstance()).getString(StartFocusPrefs.key), 'diary');

      await tester.pumpWidget(const SizedBox());
      await pumpSettings(Stream.value(true));
      await tester.tap(find.byKey(const ValueKey('settings_home_focus')));
      await tester.pumpAndSettle();
      await tester.tap(_plain('우리 아이 용품'));
      await tester.pumpAndSettle();
      expect(find.text('홈=shop'), findsOneWidget);
      expect(find.text('용품'), findsOneWidget);
    });

    test('startFocusProvider: 저장값이 없으면 hospital, 고르면 저장', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(await container.read(startFocusProvider.future), StartFocus.hospital);
      await container.read(startFocusProvider.notifier).select(StartFocus.shop);
      expect(container.read(startFocusProvider).value, StartFocus.shop);
      expect(await const StartFocusPrefs().load(), StartFocus.shop);
    });
  });

  group('7차 버그: 첫 실행에 고른 홈이 바로 뜬다(재시작 없이)', () {
    late Directory dir;
    late HospitalBundle bundle;
    setUpAll(() async {
      bundle = await const BundleLoader().load();
      await initializeDateFormatting('ko_KR');
      await initializeDateFormatting('ko');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler(
        'plugins.flutter.io/google_mobile_ads',
        (message) async => const StandardMethodCodec().encodeSuccessEnvelope(null),
      );
    });
    setUp(() async => dir = await Directory.systemTemp.createTemp('s7bug'));
    tearDown(() => dir.delete(recursive: true));

    List<Override> overrides() => [
          authStateProvider.overrideWith((ref) => Stream<User?>.value(null)),
          effectivePetsProvider.overrideWith((ref) async => const <Pet>[]),
          diaryRepositoryProvider.overrideWithValue(_FakeDiaryRepository(const [])),
          diaryBookEnabledProvider.overrideWith((ref) => Stream.value(true)),
          shopEnabledProvider.overrideWith((ref) => Stream.value(true)),
          shopRepositoryProvider.overrideWithValue(_FakeShopRepository([_product('p1')])),
          userRepositoryProvider.overrideWithValue(UserRepository(firestore: FakeFirebaseFirestore())),
          diaryPageImageServiceProvider.overrideWithValue(_FakePageService(dir)),
          locationProvider.overrideWith(_SpyLocation.new),
          bundleProvider.overrideWith((ref) async => bundle),
          appAnalyticsProvider.overrideWithValue(_FakeAnalytics()),
        ];

    Widget homeWhenBundleReady() => Consumer(
          builder: (context, ref, _) => ref.watch(bundleProvider).hasValue ? const HomeScreen() : const SizedBox(),
        );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    for (final (focus, key) in [(StartFocus.diary, 'diary_home'), (StartFocus.shop, 'shop_home')]) {
      testWidgets('provider를 처음 읽자마자 select(${focus.name}) → 늦게 끝난 첫 로드가 덮어쓰지 않는다', (tester) async {
        SharedPreferences.setMockInitialValues({'onboarding_seen_v1': true});
        // 앱처럼 SharedPreferences는 이미 한 번 읽혀 캐시돼 있다(온보딩 게이트가 먼저 읽음) —
        // 그래야 첫 build()의 읽기가 select의 저장보다 먼저 끝나 덮어쓰기가 재현된다.
        await tester.runAsync(SharedPreferences.getInstance);
        final container = ProviderContainer(overrides: overrides());
        addTearDown(container.dispose);
        // 첫 읽기가 곧 select — build()(SharedPreferences 읽기)가 아직 안 끝났다.
        // 홈처럼 지켜보는 쪽이 있는 상태에서(앱에서는 HomeScreen이 곧 구독한다).
        final sub = container.listen(startFocusProvider, (_, _) {});
        addTearDown(sub.close);
        unawaited(container.read(startFocusProvider.notifier).select(focus));
        for (var i = 0; i < 5; i++) {
          await tester.pump();
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        }
        expect(container.read(startFocusProvider).value, focus);
        expect(await const StartFocusPrefs().load(), focus);

        tester.view.physicalSize = const Size(360, 5200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(UncontrolledProviderScope(
          container: container,
          child: MaterialApp(home: homeWhenBundleReady()),
        ));
        await settle(tester);
        expect(find.byKey(ValueKey(key)), findsOneWidget);
        expect(find.byKey(const ValueKey('hospital_home')), findsNothing);
      });
    }

    for (final (card, key) in [('우리 아이 그림일기', 'diary_home'), ('우리 아이 용품', 'shop_home')]) {
      testWidgets('앱 데이터 없는 첫 실행 → 온보딩 → [시작하기] → "$card" → 메인 홈이 그 주제', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(360, 5200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(ProviderScope(
          overrides: overrides(),
          child: MaterialApp(home: OnboardingGate(child: homeWhenBundleReady())),
        ));
        await settle(tester);
        await tester.tap(find.text('시작하기'));
        await settle(tester);
        await tester.tap(_plain(card));
        await settle(tester);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byKey(ValueKey(key)), findsOneWidget);
        expect(find.byKey(const ValueKey('hospital_home')), findsNothing);
      });
    }
  });
}
