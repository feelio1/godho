// 소개 홈페이지(토스페이먼츠 심사용) — legal_site/public 빌드 결과 검사.
// 빌드는 `cd legal_site && python build.py`(markdown 패키지 필요). 이 테스트는
// 커밋된 결과물만 읽는다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _pages = ['index', 'shipping-refund', 'terms', 'privacy', 'delete-account'];

String _read(String slug) => File('legal_site/public/$slug.html').readAsStringSync();

void main() {
  test('다섯 페이지가 모두 있다(index·shipping-refund 포함)', () {
    for (final slug in _pages) {
      expect(File('legal_site/public/$slug.html').existsSync(), isTrue, reason: slug);
    }
  });

  test('모든 페이지 바닥에 사업자 정보(사업자등록번호·통신판매업·결제대행·공정위 확인 링크)', () {
    for (final slug in _pages) {
      final html = _read(slug);
      final footer = html.substring(html.indexOf('<footer>'));
      expect(footer, contains('상호 아깽이상점 · 대표 박수연'), reason: slug);
      expect(footer, contains('사업자등록번호 105-28-52433'), reason: slug);
      expect(footer, contains('통신판매업 신고 제2026-인천검단-0037호'), reason: slug);
      expect(footer, contains('인천광역시 검단구 솔모랭이길10, 301호'), reason: slug);
      expect(footer, contains('010-4447-1891'), reason: slug);
      expect(footer, contains('결제대행 토스페이먼츠 주식회사'), reason: slug);
      expect(footer, contains('https://www.ftc.go.kr/bizCommPop.do?wrkr_no=1052852433'), reason: slug);
    }
  });

  test('머리 메뉴: 홈 / 배송·교환·환불 / 이용약관 / 개인정보처리방침 / 계정 삭제 요청 순서', () {
    for (final slug in _pages) {
      final html = _read(slug);
      final hrefs = RegExp(r'<nav>(.*?)</nav>', dotAll: true).firstMatch(html)!.group(1)!;
      final order = RegExp(r'href="([^"]+)\.html"').allMatches(hrefs).map((m) => m.group(1)).toList();
      expect(order, _pages, reason: slug);
    }
  });

  test('첫 화면은 소개 페이지: 플레이 스토어 링크·앱에서만 결제 안내, 리다이렉트 아님', () {
    final index = _read('index');
    expect(index, contains('https://play.google.com/store/apps/details?id=com.petcheck.petcliniccheck'));
    expect(index, contains('상품 주문과 결제는 펫클 앱에서 할 수 있어요'));
    expect(index, contains('href="shipping-refund.html"'));
    expect(index, isNot(contains('http-equiv="refresh"')));
    // 평가·할인 연출 없음.
    for (final word in ['최저가', '할인가', '<del', '<s>', '좋은 병원', '평점']) {
      expect(index, isNot(contains(word)), reason: word);
    }
  });

  test('privacy·terms·delete-account는 리다이렉트가 아니고 본문이 있다', () {
    for (final slug in ['privacy', 'terms', 'delete-account']) {
      final html = _read(slug);
      expect(html, isNot(contains('http-equiv="refresh"')), reason: slug);
      expect(html, contains('<h1>'), reason: slug);
    }
  });

  test('배송·교환·환불: 배송비 숫자는 build_catalog.py 값 그대로, 빈 자리 없음', () {
    final html = _read('shipping-refund');
    final catalog = File('tool/shop_import/build_catalog.py').readAsStringSync();
    int read(String name) => int.parse(RegExp('^$name\\s*=\\s*(\\d+)', multiLine: true).firstMatch(catalog)!.group(1)!);
    String won(int n) => '${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}원';
    expect(html, contains(won(read('SHIP_FEE'))));
    expect(html, contains(won(read('FREE_OVER'))));
    expect(html, contains(won(read('BULKY_FEE'))));
    expect(html, contains('영업일 기준 1~3일'));
    expect(html, contains('한국소비자원'));
    expect(html, isNot(contains('[ ]')));
    expect(html, isNot(contains('{{')));
  });

  test('추적·분석 스크립트 없음, 외부 리소스는 구글 폰트뿐, app-ads.txt 그대로', () {
    for (final slug in _pages) {
      final html = _read(slug);
      expect(html, isNot(contains('<script')), reason: slug);
      // 리소스(src=·<link href>)만 본다 — a href 링크는 리소스가 아니다.
      expect(RegExp(r'src="https?://').hasMatch(html), isFalse, reason: slug);
      expect(RegExp(r'<link[^>]+href="https?://(?!fonts\.googleapis\.com)').hasMatch(html), isFalse, reason: slug);
    }
    expect(File('legal_site/public/app-ads.txt').existsSync(), isTrue);
  });
}
