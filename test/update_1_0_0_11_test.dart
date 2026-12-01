import 'dart:convert';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_test/flutter_test.dart';

import 'package:petcliniccheck/diary_book/diary_book_pdf_service.dart';
import 'package:petcliniccheck/diary_book/diary_book_print_service.dart' show BookPrintFiles;
import 'package:petcliniccheck/diary_book/order/book_order.dart';
import 'package:petcliniccheck/diary_book/order/book_order_messages.dart';
import 'package:petcliniccheck/diary_book/order/book_order_service.dart';
import 'package:petcliniccheck/diary_book/order/book_pricing.dart' as bp;
import 'package:petcliniccheck/diary_book/order/book_print_maker.dart';
import 'package:petcliniccheck/diary_book/providers/diary_book_switch.dart';
import 'package:petcliniccheck/diary_book/screens/book_order_complete_screen.dart';
import 'package:petcliniccheck/diary_book/screens/book_order_history_screen.dart';
import 'package:petcliniccheck/diary_book/screens/book_order_screen.dart';
import 'package:petcliniccheck/diary_book/screens/diary_page_screen.dart' show eventHashtagProvider;
import 'package:petcliniccheck/providers/auth_provider.dart';
import 'package:petcliniccheck/screens/info_screens.dart' show ordersBlockingAccountDeletion;
import 'package:petcliniccheck/shop/data/address_search.dart';
import 'package:petcliniccheck/shop/data/shop_functions.dart';
import 'package:petcliniccheck/shop/data/shop_repository.dart';
import 'package:petcliniccheck/shop/models/shop_order.dart';
import 'package:petcliniccheck/shop/payment/payment_gateway.dart';
import 'package:petcliniccheck/theme/app_colors.dart';

import 'package:petcliniccheck/diary_book/book_input.dart';
import 'package:petcliniccheck/diary_book/book_layout.dart';
import 'package:petcliniccheck/diary_book/book_layout_engine.dart';
import 'package:petcliniccheck/diary_book/book_spec.dart';
import 'package:petcliniccheck/diary_book/book_print_settings.dart';
import 'package:petcliniccheck/diary_book/render/book_pdf_renderer.dart';
import 'package:pdf/pdf.dart';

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

  group('9차 V-2 인쇄용 PDF', () {
    BookRenderFonts fonts() => BookRenderFonts(
          handwriting: File('assets/fonts/nanum_pen_script/NanumPenScript-Regular.ttf').readAsBytesSync(),
          label: File('assets/fonts/IBMPlexSansKR-Regular.ttf').readAsBytesSync(),
        );

    /// PDF의 쪽 크기(mm) 목록.
    List<(double, double)> mediaBoxesMm(List<int> pdf) => [
          for (final m in RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]').allMatches(String.fromCharCodes(pdf)))
            (double.parse(m.group(1)!) / PdfPageFormat.mm, double.parse(m.group(2)!) / PdfPageFormat.mm),
        ];

    BookLayout layoutOf(int diaries, BookBinding binding) =>
        (layoutBook(_input(diaries), spec: BookSpec.a5.withBinding(binding)) as BookLayoutOk).layout;

    test('렌더러 버전을 올렸다(인쇄용 출력 추가)', () => expect(kBookRendererVersion, greaterThanOrEqualTo(9)));

    test('interior.pdf: 도련 포함 154×216mm, 쪽 수 = 주문 쪽수(표지 포함), 미리보기는 148×210 그대로', () async {
      final layout = layoutOf(5, BookBinding.saddle); // 1 + 5 + 1 = 7 → 8쪽
      final spec = BookSpec.a5.withBinding(BookBinding.saddle);
      final print = await renderBookPdf(layout, spec: spec, fonts: fonts(), loadPhoto: (_) => null, printBleedMm: spec.bleedMm);
      final boxes = mediaBoxesMm(print);
      expect(boxes, hasLength(layout.pageCount));
      expect(layout.pageCount, 8);
      for (final (w, h) in boxes) {
        expect(w, closeTo(154, 0.05));
        expect(h, closeTo(216, 0.05));
      }
      final preview = await renderBookPdf(layout, spec: spec, fonts: fonts(), loadPhoto: (_) => null);
      for (final (w, h) in mediaBoxesMm(preview)) {
        expect(w, closeTo(148, 0.05));
        expect(h, closeTo(210, 0.05));
      }
    });

    test('무선 cover.pdf: 펼침면 폭 = 도련 3 + 뒤표지 148 + 책등 + 앞표지 148 + 도련 3, 높이 216', () async {
      final spec = BookSpec.a5.withBinding(BookBinding.perfect);
      final layout = layoutOf(38, BookBinding.perfect); // 40쪽
      // 책등 계산은 설정값으로(숫자를 앱에 박지 않는다) — 테스트 값.
      const settings = BookPrintSettings(spineMmPerPage: 0.1, spineMmBase: 1);
      final spine = settings.spineMm(layout.pageCount)!;
      expect(spine, closeTo(0.1 * 40 + 1, 1e-9));
      final cover = layout.pages.whereType<CoverPage>().first;
      final pdf = await renderBookCoverSpreadPdf(cover, spec: spec, fonts: fonts(), loadPhoto: (_) => null, spineMm: spine);
      final boxes = mediaBoxesMm(pdf);
      expect(boxes, hasLength(1));
      expect(boxes.single.$1, closeTo(3 + 148 + spine + 148 + 3, 0.05));
      expect(boxes.single.$2, closeTo(216, 0.05));
      final g = coverSpreadGeometry(spec, bleedMm: 3, spineMm: spine);
      expect(g.spineX, 151);
      expect(g.frontX, closeTo(151 + spine, 1e-9));
      expect(kSpineTextMinMm, 6);
    });

    test('표지 파일이 필요한지 — 무선은 늘, 중철은 별도 표지 설정일 때만, 책등 설정 없으면 null', () {
      const none = BookPrintSettings();
      expect(none.needsCover(BookBinding.perfect), isTrue);
      expect(none.needsCover(BookBinding.saddle), isFalse);
      expect(const BookPrintSettings(saddleSeparateCover: true).needsCover(BookBinding.saddle), isTrue);
      expect(none.spineMm(40), isNull);
    });
  });

  group('9차 V-4 앱', () {
    final fixture = jsonDecode(File('functions/test/fixtures/book_pricing_cases.json').readAsStringSync()) as Map<String, dynamic>;
    final pricingRaw = fixture['pricing'] as Map<String, dynamic>;
    final pricing = bp.BookPricing.parse(pricingRaw)!;

    test('가격 픽스처: 앱 계산 = 서버 계산(같은 파일)', () {
      for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
        final coupon = c['coupon'] as Map<String, dynamic>?;
        final (problem, amounts) = bp.quoteBook(
          pricing,
          binding: BookBinding.fromName(c['binding'] as String)!,
          pageCount: c['pageCount'] as int,
          copies: c['copies'] as int,
          isRemote: c['isRemote'] as bool,
          coupon: coupon == null
              ? null
              : bp.BookCouponTerms(
                  binding: coupon['binding'] as String,
                  maxPages: coupon['maxPages'] as int?,
                  includesShipping: coupon['includesShipping'] as bool,
                ),
        );
        if (c['problem'] != null) {
          expect(problem, c['problem'], reason: c['name'] as String);
        } else {
          expect(amounts!.toMap(), c['expected'], reason: c['name'] as String);
        }
      }
      expect(bp.BookPricing.parse({...pricingRaw, 'currency': 'USD'}), isNull);
      expect(bp.BookPricing.parse(null), isNull);
    });

    Future<bool> openWith(Map<String, Map<String, dynamic>?> docs, {bool error = false}) async {
      final fs = FakeFirebaseFirestore();
      for (final e in docs.entries) {
        if (e.value != null) await fs.collection('config').doc(e.key).set(e.value!);
      }
      final container = ProviderContainer(overrides: [
        diaryBookFirestoreProvider.overrideWithValue(fs),
        if (error) bookPricingProvider.overrideWith((ref) => Stream<bp.BookPricing?>.error(StateError('x'))),
      ]);
      addTearDown(container.dispose);
      container.listen(bookOrderOpenProvider, (_, _) {});
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return container.read(bookOrderOpenProvider);
    }

    test('스위치 3개 fail-closed: enabled·orderEnabled·가격표가 다 맞을 때만 주문 열림', () async {
      expect(await openWith({'book': {'enabled': true, 'orderEnabled': true}, 'book_pricing': pricingRaw}), isTrue);
      expect(await openWith({'book': {'enabled': true}, 'book_pricing': pricingRaw}), isFalse);
      expect(await openWith({'book': {'enabled': true, 'orderEnabled': 'true'}, 'book_pricing': pricingRaw}), isFalse);
      expect(await openWith({'book': {'enabled': false, 'orderEnabled': true}, 'book_pricing': pricingRaw}), isFalse);
      expect(await openWith({'book': {'enabled': true, 'orderEnabled': true}}), isFalse);
      expect(await openWith({'book': {'enabled': true, 'orderEnabled': true}, 'book_pricing': {...pricingRaw, 'shippingFee': '3500'}}), isFalse);
      expect(await openWith({'book': {'enabled': true, 'orderEnabled': true}, 'book_pricing': pricingRaw}, error: true), isFalse);
    });

    group('주문서', () {
      late _FakeBookFunctions functions;
      late _FakeUploader uploader;
      late _FakeMaker maker;
      late _FakeGateway? gateway;
      late Directory tmp;

      setUp(() async {
        tmp = await Directory.systemTemp.createTemp('book_order');
      });
      tearDown(() async => tmp.delete(recursive: true));

      Future<void> pump(WidgetTester tester, {int diaries = 5, bool withGateway = true, Map<String, dynamic>? pricingDoc}) async {
        tester.view.physicalSize = const Size(360, 3000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final fs = FakeFirebaseFirestore();
        await fs.collection('config').doc('book').set({'enabled': true, 'orderEnabled': true});
        await fs.collection('config').doc('book_pricing').set(pricingDoc ?? pricingRaw);
        functions = _FakeBookFunctions(bp.BookPricing.parse(pricingDoc ?? pricingRaw)!);
        uploader = _FakeUploader();
        maker = _FakeMaker(tmp);
        gateway = withGateway ? _FakeGateway() : null;
        await tester.pumpWidget(ProviderScope(
          overrides: [
            diaryBookFirestoreProvider.overrideWithValue(fs),
            bookOrderFunctionsProvider.overrideWithValue(functions),
            bookPrintUploaderProvider.overrideWithValue(uploader),
            bookPrintFileMakerProvider.overrideWithValue(maker),
            paymentGatewayProvider.overrideWithValue(gateway),
            addressSearchProvider.overrideWithValue(_NoAddressSearch()),
            authStateProvider.overrideWith((ref) => Stream<User?>.value(_FakeUser())),
          ],
          child: MaterialApp(home: BookOrderScreen(input: _input(diaries), petId: 'account:p1')),
        ));
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> fillAddress(WidgetTester tester) async {
        await tester.enterText(find.widgetWithText(TextField, '이름'), '김구름');
        await tester.enterText(find.widgetWithText(TextField, '010-0000-0000'), '01012345678');
        await tester.tap(find.text('주소 검색'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.widgetWithText(TextField, '우편번호'), '04001');
        await tester.enterText(find.widgetWithText(TextField, '기본 주소'), '서울 마포구 월드컵로 1');
        tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).hideCurrentSnackBar();
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> agreeBoth(WidgetTester tester) async {
        await tester.tap(find.byKey(const ValueKey('book_consent_custom')));
        await tester.tap(find.byKey(const ValueKey('book_consent_print')));
        await tester.pump();
      }

      FilledButton payButton(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const ValueKey('book_order_pay')));

      Future<void> settle(WidgetTester tester) async {
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      testWidgets('제본 카드 2개(쪽수·가격·제작 안내), 동의 2개 없으면 결제 버튼 비활성', (tester) async {
        await pump(tester);
        expect(find.text('그림일기 공책 · 중철'), findsOneWidget);
        expect(find.text('그림일기 책 · 무선'), findsOneWidget);
        expect(find.text('가볍게 펼쳐 보는 공책'), findsOneWidget);
        expect(find.text('책꽂이에 꽂는 책'), findsOneWidget);
        expect(find.text('8쪽'), findsNWidgets(2)); // 1 + 5 + 1 = 7 → 중철 8, 무선 8
        expect(find.descendant(of: find.byKey(const ValueKey('book_binding_saddle')), matching: find.text('20,000원')), findsOneWidget);
        expect(find.descendant(of: find.byKey(const ValueKey('book_binding_perfect')), matching: find.text('30,000원')), findsOneWidget);
        expect(find.text(kBookMakerLine), findsOneWidget);
        expect(find.text('같은 책 한 권 더'), findsOneWidget, reason: '중철은 한 권 더 가격이 있다');
        await fillAddress(tester);
        expect(payButton(tester).onPressed, isNull);
        await tester.tap(find.byKey(const ValueKey('book_consent_custom')));
        await tester.pump();
        expect(payButton(tester).onPressed, isNull);
        await tester.tap(find.byKey(const ValueKey('book_consent_print')));
        await tester.pump();
        expect(payButton(tester).onPressed, isNotNull);
        expect(find.text('23,100원 결제하기'), findsOneWidget);
        // 무선 고르면 한 권 더 칸이 사라진다(extraCopyPrice null).
        await tester.tap(find.byKey(const ValueKey('book_binding_perfect')));
        await settle(tester);
        expect(find.text('같은 책 한 권 더'), findsNothing);
        expect(find.text('33,100원 결제하기'), findsOneWidget);
      });

      testWidgets('동의 문구와 [보기] 내용', (tester) async {
        await pump(tester);
        expect(find.text('주문 제작 상품 청약철회 제한에 동의해요'), findsOneWidget);
        expect(find.text('인쇄·배송을 위한 개인정보 처리 위탁 안내 (인쇄 업체·택배사)'), findsOneWidget);
        expect(kBookCustomConsentBody, contains('제작이 시작된 뒤에는 단순 변심으로 취소·환불할 수 없어요'));
        expect(kBookPrintConsentBody, contains('한국학술정보 주식회사(북토리), 와우프레스 주식회사, 택배사'));
        expect(kBookPrintConsentBody, contains('인쇄용 파일, 받는 분 이름·연락처·주소'));
        for (final w in ['마감', '서두르', '한정', '이벤트', '경품']) {
          expect(find.textContaining(w), findsNothing, reason: w);
        }
      });

      testWidgets('쿠폰 0원 주문: "무료 제작권으로 주문하기" → 결제 화면을 부르지 않고 완료', (tester) async {
        await pump(tester, withGateway: false);
        await fillAddress(tester);
        await tester.enterText(find.byKey(const ValueKey('book_coupon_field')), 'freebk2345');
        await tester.tap(find.byKey(const ValueKey('book_coupon_apply')));
        await settle(tester);
        expect(find.text('무료 제작권이 적용됐어요 · 중철 64쪽까지 · 배송비 포함'), findsOneWidget);
        await agreeBoth(tester);
        expect(find.text('무료 제작권으로 주문하기'), findsOneWidget);
        expect(find.text('결제 준비 중이에요'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('book_order_pay')));
        await settle(tester);
        expect(functions.calls, contains('create:saddle:8:FREEBK2345'));
        expect(uploader.paths.single, endsWith('/interior.pdf'));
        expect(functions.calls, contains('mark'));
        expect(functions.calls.any((c) => c.startsWith('confirm')), isFalse);
        expect(find.byType(BookOrderCompleteScreen), findsOneWidget);
        expect(find.text('주문이 접수됐어요'), findsOneWidget);
        expect(find.text('무료 제작권'), findsOneWidget);
        expect(find.text('보통 영업일 기준 3~5일 안에 출발해요'), findsNothing, reason: 'leadTimeText 없으면 문장 빼기');
      });

      testWidgets('쓸 수 없는 쿠폰은 회색 이유', (tester) async {
        await pump(tester);
        await tester.enterText(find.byKey(const ValueKey('book_coupon_field')), 'USEDCD2345');
        await tester.tap(find.byKey(const ValueKey('book_coupon_apply')));
        await settle(tester);
        expect(find.text('쓸 수 없는 쿠폰이에요 (이미 쓴 쿠폰이에요)'), findsOneWidget);
      });

      testWidgets('결제가 닫혀 있으면 "결제 준비 중이에요"(금액 > 0)', (tester) async {
        await pump(tester, withGateway: false);
        await fillAddress(tester);
        await agreeBoth(tester);
        expect(find.text('결제 준비 중이에요'), findsOneWidget);
        expect(payButton(tester).onPressed, isNull);
      });

      testWidgets('금액 > 0: 만들기 → 인쇄용 파일 → 올리기 → 확인 → 토스 결제 → 승인 → 완료(무선은 표지도)', (tester) async {
        await pump(tester, pricingDoc: {...pricingRaw, 'leadTimeText': '보통 영업일 기준 3~5일 안에 출발해요'});
        await tester.tap(find.byKey(const ValueKey('book_binding_perfect')));
        await settle(tester);
        await fillAddress(tester);
        await agreeBoth(tester);
        await tester.tap(find.byKey(const ValueKey('book_order_pay')));
        await settle(tester);
        expect(uploader.paths.map((p) => p.split('/').last), ['interior.pdf', 'cover.pdf']);
        expect(gateway!.paid.single.amount, 33100);
        expect(gateway!.paid.single.orderName, '그림일기 책 (무선 8쪽)');
        expect(functions.calls.last, 'confirm:pk:33100');
        expect(find.text('주문이 접수됐어요'), findsOneWidget);
        expect(find.text('보통 영업일 기준 3~5일 안에 출발해요'), findsOneWidget);
        expect(maker.cleared, isTrue);
      });

      testWidgets('업로드 실패 → "다시 시도"(청구된 금액 없음), 다시 시도하면 이어서', (tester) async {
        await pump(tester);
        uploader.failTimes = 1;
        await fillAddress(tester);
        await agreeBoth(tester);
        await tester.tap(find.byKey(const ValueKey('book_order_pay')));
        await settle(tester);
        expect(find.text('인쇄용 파일을 올리지 못했어요. 청구된 금액은 없어요.'), findsOneWidget);
        expect(gateway!.paid, isEmpty);
        await tester.tap(find.byKey(const ValueKey('book_upload_retry')));
        await settle(tester);
        expect(gateway!.paid, hasLength(1));
        expect(functions.calls.where((c) => c.startsWith('create')), hasLength(1), reason: '주문은 다시 만들지 않는다');
      });

      testWidgets('중철 64쪽 초과면 그 카드만 회색 + 이유, 둘 다 넘으면 기간 나누기 안내', (tester) async {
        await pump(tester, diaries: 63);
        expect(find.text('64쪽까지 만들 수 있어요'), findsOneWidget);
        expect(find.text('66쪽'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await pump(tester, diaries: 119);
        expect(find.text('64쪽까지 만들 수 있어요'), findsOneWidget);
        expect(find.text('120쪽까지 만들 수 있어요'), findsOneWidget);
        expect(find.text(kBookSplitPeriodText), findsOneWidget);
        expect(payButton(tester).onPressed, isNull);
      });
    });

    test('주문 상태 배지 — 네이비·회색만(빨강·주황 없음), 목록에서 awaitingFile·pendingPayment·expired 숨김', () {
      final allowed = [AppColors.primarySoft, AppColors.primaryTextTone, AppColors.closedBg, AppColors.closedText];
      for (final st in BookOrderStatus.values) {
        final c = bookOrderStatusColors(st);
        expect(allowed, containsAll([c.background, c.foreground]));
        for (final color in [c.background, c.foreground]) {
          final hsv = HSVColor.fromColor(color);
          expect(hsv.saturation > 0.3 && (hsv.hue < 45 || hsv.hue > 330), isFalse, reason: st.name);
        }
      }
      expect(bookOrderStatusLabel(BookOrderStatus.paid), '제작 준비 중');
      expect(bookOrderStatusLabel(BookOrderStatus.printing), '제작 중');
      expect(bookOrderStatusLabel(BookOrderStatus.reprint), '다시 만드는 중');
      for (final st in [BookOrderStatus.awaitingFile, BookOrderStatus.pendingPayment, BookOrderStatus.expired]) {
        expect(st.isVisibleInHistory, isFalse);
      }
      expect(BookOrderStatus.fromFirestore('모르는값'), BookOrderStatus.pendingPayment);
      expect(bookOrderActionFor(BookOrderStatus.paid), BookOrderAction.cancel);
      expect(bookOrderActionFor(BookOrderStatus.printing), BookOrderAction.inquire);
      expect(bookOrderInquiryMail('cs@example.com', 'book_1').toString(), contains('book_1'));
    });

    testWidgets('책 주문 내역 화면도 숨김 상태는 안 보인다', (tester) async {
      BookOrder o(String id, BookOrderStatus st) => BookOrder(
            id: id, uid: 'u1', petName: '구름이', binding: BookBinding.saddle, pageCount: 40, copies: 1,
            diaryFrom: '2026-09-01', diaryTo: '2026-11-30', contentHash: 'h',
            amounts: const bp.BookAmounts(book: 1, extraCopies: 0, shipping: 0, remote: 0, coupon: 0, total: 1),
            paidBy: 'toss', paymentMethod: null, receiptUrl: null,
            shipping: const ShippingAddress(name: 'a', phone: 'b', zip: 'c', address1: 'd'),
            status: st, carrier: null, trackingNo: null, createdAt: DateTime(2026, 12, 1),
          );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          myBookOrdersProvider.overrideWith((ref) => Stream.value([
                o('a', BookOrderStatus.paid),
                o('b', BookOrderStatus.awaitingFile),
                o('c', BookOrderStatus.pendingPayment),
                o('d', BookOrderStatus.expired),
              ])),
        ],
        child: const MaterialApp(home: BookOrderHistoryScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('제작 준비 중'), findsOneWidget);
      expect(find.byType(BookOrderStatusBadge), findsOneWidget);
    });

    test('탈퇴: 진행 중 책 주문이 있으면 쇼핑과 같은 문구로 멈춤', () async {
      expect(await ordersBlockingAccountDeletion(_EmptyShopRepo(), 'u1', bookRepo: _BookRepo([BookOrderStatus.printing])),
          '진행 중인 주문이 있어요. 배송이 끝난 뒤 탈퇴할 수 있어요.');
      expect(await ordersBlockingAccountDeletion(_EmptyShopRepo(), 'u1', bookRepo: _BookRepo([BookOrderStatus.delivered])), isNull);
    });

    test('이벤트 해시태그: 있을 때만 값, 없으면 null(fail-closed)', () async {
      Future<String?> read(FakeFirebaseFirestore fs) async {
        final c = ProviderContainer(overrides: [diaryBookFirestoreProvider.overrideWithValue(fs)]);
        addTearDown(c.dispose);
        c.listen(eventHashtagProvider, (_, _) {});
        for (var i = 0; i < 5; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        return c.read(eventHashtagProvider).value;
      }

      final fs = FakeFirebaseFirestore();
      expect(await read(fs), isNull);
      await fs.collection('config').doc('event').set({'hashtag': ' #펫클그림일기 '});
      expect(await read(fs), '#펫클그림일기');
      await fs.collection('config').doc('event').set({'hashtag': ''});
      expect(await read(fs), isNull);
      expect(Clipboard.kTextPlain, 'text/plain');
    });
  });
}

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAddressSearch implements AddressSearch {
  @override
  bool get isAvailable => false;

  @override
  Future<List<AddressResult>> search(String query) async => const [];
}

class _FakeBookFunctions implements BookOrderFunctions {
  final bp.BookPricing pricing;
  final calls = <String>[];

  _FakeBookFunctions(this.pricing);

  bp.BookCouponTerms? _coupon(String? code) =>
      code == 'FREEBK2345' ? const bp.BookCouponTerms(binding: 'saddle', maxPages: 64, includesShipping: true) : null;

  @override
  Future<BookQuote> quote({
    required BookBinding binding,
    required int pageCount,
    int copies = 1,
    String? zip,
    String? address1,
    String? couponCode,
  }) async {
    final coupon = _coupon(couponCode);
    final (problem, amounts) = bp.quoteBook(pricing,
        binding: binding, pageCount: pageCount, copies: copies, isRemote: (zip ?? '').startsWith('63'), coupon: coupon);
    if (problem != null) throw ShopFunctionsException('FAILED_PRECONDITION', problem);
    return BookQuote(
      amounts: amounts!,
      couponApplied: coupon != null,
      couponReason: couponCode != null && coupon == null ? 'coupon-used' : null,
      coupon: coupon,
    );
  }

  @override
  Future<CreatedBookOrder> create({
    required String petId,
    required String petName,
    required BookBinding binding,
    required int pageCount,
    required int copies,
    required ShippingAddress shipping,
    String? couponCode,
    required DateTime from,
    required DateTime to,
    required String contentHash,
    required int rendererVersion,
  }) async {
    calls.add('create:${binding.name}:$pageCount:${couponCode ?? ''}');
    final q = await quote(binding: binding, pageCount: pageCount, copies: copies, zip: shipping.zip, couponCode: couponCode);
    final kind = binding == BookBinding.saddle ? '중철' : '무선';
    return CreatedBookOrder(
      orderId: 'book_test1',
      amounts: q.amounts,
      orderName: '${pricing.bindings[binding]!.label} ($kind $pageCount쪽)',
      uploadPath: 'book_print/u1/book_test1/',
      needsCover: binding == BookBinding.perfect,
    );
  }

  int _total = 0;

  @override
  Future<BookUploadResult> markUploaded(String orderId) async {
    calls.add('mark');
    final last = calls.lastWhere((c) => c.startsWith('create'));
    final parts = last.split(':');
    final q = await quote(
      binding: BookBinding.fromName(parts[1])!,
      pageCount: int.parse(parts[2]),
      couponCode: parts[3].isEmpty ? null : parts[3],
    );
    _total = q.amounts.total;
    return BookUploadResult(status: _total == 0 ? 'paid' : 'pendingPayment', amount: _total);
  }

  @override
  Future<PaymentConfirmation> confirmPayment({required String paymentKey, required String orderId, required int amount}) async {
    calls.add('confirm:$paymentKey:$amount');
    return PaymentConfirmation(orderId: orderId, status: 'paid', amount: amount, method: '카드');
  }

  @override
  Future<void> cancel({required String orderId, required String reason}) async => calls.add('cancel');
}

class _FakeUploader implements BookPrintUploader {
  final paths = <String>[];
  int failTimes = 0;

  @override
  Future<void> upload(String storagePath, File file, {void Function(double fraction)? onProgress}) async {
    if (failTimes > 0) {
      failTimes--;
      throw StateError('network');
    }
    paths.add(storagePath);
  }
}

class _FakeMaker implements BookPrintFileMaker {
  final Directory dir;
  bool cleared = false;

  _FakeMaker(this.dir);

  @override
  Future<BookPrintFiles> make(
    BookLayout layout, {
    required BookSpec spec,
    required BookPrintSettings settings,
    required String orderId,
    void Function(DiaryBookProgress progress)? onProgress,
  }) async {
    onProgress?.call(DiaryBookProgress(DiaryBookPhase.printPages, 1, layout.pageCount));
    final interior = File('${dir.path}/interior.pdf')..writeAsBytesSync([1]);
    final cover = settings.needsCover(spec.binding) ? (File('${dir.path}/cover.pdf')..writeAsBytesSync([2])) : null;
    return BookPrintFiles(interior: interior, cover: cover, interiorPages: layout.pageCount);
  }

  @override
  Future<void> clear(String orderId) async => cleared = true;
}

class _FakeGateway implements PaymentGateway {
  final paid = <ServerOrder>[];

  @override
  bool get isTestMode => true;

  @override
  Future<PaymentOutcome> pay(BuildContext context, ServerOrder order) async {
    paid.add(order);
    return PaymentSucceeded(paymentKey: 'pk', orderId: order.orderId, amount: order.amount);
  }
}

class _EmptyShopRepo implements ShopRepository {
  @override
  Stream<List<ShopOrder>> streamMyOrders(String uid) => Stream.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _BookRepo implements BookOrderRepository {
  final List<BookOrderStatus> statuses;

  _BookRepo(this.statuses);

  @override
  Stream<List<BookOrder>> streamMyBookOrders(String uid) => Stream.value([
        for (final (i, st) in statuses.indexed)
          BookOrder(
            id: 'b$i', uid: uid, petName: '', binding: BookBinding.saddle, pageCount: 40, copies: 1,
            diaryFrom: '', diaryTo: '', contentHash: '',
            amounts: const bp.BookAmounts(book: 0, extraCopies: 0, shipping: 0, remote: 0, coupon: 0, total: 0),
            paidBy: 'toss', paymentMethod: null, receiptUrl: null,
            shipping: const ShippingAddress(name: '', phone: '', zip: '', address1: ''),
            status: st, carrier: null, trackingNo: null, createdAt: DateTime(2026),
          ),
      ]);

  @override
  Future<BookOrder?> fetch(String orderId) async => null;
}
