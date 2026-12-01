import '../../shop/payment/payment_messages.dart';
import '../book_spec.dart';
import 'book_pricing.dart';

// 그림일기 책 주문 문구(9차) — 서버가 준 이유 코드로 담담하게. 압박·홍보 표현 없음.

/// 서버 오류 이유 → 문구(책 주문에만 있는 이유 먼저, 나머지는 쇼핑과 같게).
String bookServerMessage(String reason) => switch (reason) {
      'order-closed' || 'pricing' => '지금은 책 주문을 받지 않아요.',
      'page-count' || 'binding' || 'binding-disabled' => '이 제본으로는 만들 수 없는 쪽수예요.',
      'copies' => '권수를 다시 확인해 주세요.',
      'file-missing' || 'file-page-count' || 'file-too-large' => '인쇄용 파일을 확인하지 못했어요. 다시 시도해 주세요.',
      'order-args' => '주문 내용을 다시 확인해 주세요.',
      final r when r.startsWith('coupon-') => '쓸 수 없는 쿠폰이에요 (${couponReasonText(r)})',
      _ => shopServerMessage(reason),
    };

/// 쿠폰을 쓸 수 없는 이유(괄호 안).
String couponReasonText(String reason) => switch (reason) {
      'coupon-used' => '이미 쓴 쿠폰이에요',
      'coupon-expired' => '쓸 수 있는 기간이 지났어요',
      'coupon-binding' => '이 제본에는 쓸 수 없어요',
      'coupon-pages' => '쪽수가 쿠폰 조건보다 많아요',
      'coupon-reserved' => '다른 주문에서 쓰는 중이에요',
      _ => '코드를 다시 확인해 주세요',
    };

/// 적용된 쿠폰 안내 — "무료 제작권이 적용됐어요 · 중철 64쪽까지 · 배송비 포함".
String couponAppliedText(BookCouponTerms terms) {
  final parts = <String>['무료 제작권이 적용됐어요'];
  final kind = switch (terms.binding) {
    'saddle' => '중철',
    'perfect' => '무선',
    _ => null,
  };
  if (terms.maxPages != null) {
    parts.add('${kind == null ? '' : '$kind '}${terms.maxPages}쪽까지');
  } else if (kind != null) {
    parts.add(kind);
  }
  if (terms.includesShipping) parts.add('배송비 포함');
  return parts.join(' · ');
}

/// 제본 이름 — "중철"/"무선".
String bindingKindLabel(BookBinding binding) => binding == BookBinding.saddle ? '중철' : '무선';

/// 제본 한 줄 설명.
String bindingDescription(BookBinding binding) =>
    binding == BookBinding.saddle ? '가볍게 펼쳐 보는 공책' : '책꽂이에 꽂는 책';

/// 쪽수가 넘칠 때 그 제본 카드의 회색 이유.
String bindingTooManyPagesText(BookBinding binding) => '${binding.maxPages}쪽까지 만들 수 있어요';

/// 두 제본 모두 넘칠 때.
const String kBookSplitPeriodText = '기간을 나눠서 만들어 주세요';

/// 필수 동의 1 — 주문 제작 상품 청약철회 제한.
const String kBookCustomConsentTitle = '주문 제작 상품 청약철회 제한에 동의해요';
const String kBookCustomConsentBody =
    '그림일기 책은 고객님의 일기로 한 권씩 만드는 맞춤 제작 상품이라, 제작이 시작된 뒤에는 단순 변심으로 '
    '취소·환불할 수 없어요. 인쇄 불량·파손·잘못된 배송은 다시 만들어 보내 드려요. 제작 시작 전(주문 내역의 '
    "'제작 준비 중' 단계)에는 주문을 취소할 수 있어요.";

/// 필수 동의 2 — 개인정보처리방침 5항 인쇄 업체·택배사 줄과 같은 내용.
const String kBookPrintConsentTitle = '인쇄·배송을 위한 개인정보 처리 위탁 안내 (인쇄 업체·택배사)';
const String kBookPrintConsentBody =
    '받는 곳: 한국학술정보 주식회사(북토리), 와우프레스 주식회사, 택배사\n'
    '전달 항목: 인쇄용 파일, 받는 분 이름·연락처·주소\n'
    '목적: 그림일기 책 인쇄·제본·발송';

/// 제작·판매 안내(작게).
const String kBookMakerLine = '제작: 북토리(중철) · 와우프레스(무선) · 판매: 아깽이상점';
