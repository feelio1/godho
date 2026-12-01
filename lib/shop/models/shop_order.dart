import 'package:cloud_firestore/cloud_firestore.dart';

/// 주문 상태("쇼핑 기초" 지시서 2, 8차) — 정상 경로는 `pendingPayment → paid →
/// preparing → shipped → delivered`, 분기로 취소(`cancelRequested →
/// cancelled`)·반품(`returnRequested → returned → refunded`)이 있고, 결제하지 않고
/// 24시간이 지난 결제 대기 주문은 `expired`(목록에 보이지 않음). 8차부터 주문은
/// 서버(createShopOrder)만 만들고, 상태 전이도 전부 서버/관리자 몫이다
/// (`firestore.rules`: orders는 클라이언트 create/update/delete 불가).
enum OrderStatus {
  pendingPayment,
  paid,
  preparing,
  shipped,
  delivered,
  cancelRequested,
  cancelled,
  returnRequested,
  returned,
  refunded,
  expired;

  /// 주문 내역 목록에 보이는지 — 결제 전(`pendingPayment`)·만료(`expired`)는 뺀다.
  bool get isVisibleInHistory => this != OrderStatus.pendingPayment && this != OrderStatus.expired;

  /// 배송·취소·환불이 아직 진행 중인 주문 — 있으면 회원 탈퇴를 막는다(8차 T-9).
  bool get isInProgress => const {
        OrderStatus.paid,
        OrderStatus.preparing,
        OrderStatus.shipped,
        OrderStatus.cancelRequested,
        OrderStatus.returnRequested,
        OrderStatus.returned,
      }.contains(this);

  static OrderStatus fromFirestore(String? value) => OrderStatus.values.firstWhere(
        (e) => e.name == value,
        orElse: () => OrderStatus.pendingPayment,
      );
}

/// 주문 시점 스냅샷 한 줄 — 상품 가격이 나중에 바뀌어도 이미 낸 주문의
/// 금액은 바뀌지 않는다.
class OrderItem {
  final String productId;
  final String sellerId;
  final String nameSnapshot;
  final String? optionName;
  final int unitPrice;
  final int quantity;
  final int lineTotal;

  const OrderItem({
    required this.productId,
    required this.sellerId,
    required this.nameSnapshot,
    this.optionName,
    required this.unitPrice,
    required this.quantity,
    required this.lineTotal,
  });

  factory OrderItem.fromFirestore(Map<String, dynamic> data) => OrderItem(
        productId: data['productId'] as String? ?? '',
        sellerId: data['sellerId'] as String? ?? '',
        nameSnapshot: data['nameSnapshot'] as String? ?? '',
        optionName: data['optionName'] as String?,
        unitPrice: (data['unitPrice'] as num?)?.toInt() ?? 0,
        quantity: (data['quantity'] as num?)?.toInt() ?? 0,
        lineTotal: (data['lineTotal'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toFirestore() => {
        'productId': productId,
        'sellerId': sellerId,
        'nameSnapshot': nameSnapshot,
        'optionName': optionName,
        'unitPrice': unitPrice,
        'quantity': quantity,
        'lineTotal': lineTotal,
      };
}

/// 배송지 — 주문서에서 카카오 주소 검색(8차 T-7) 또는 직접 입력.
class ShippingAddress {
  final String name;
  final String phone;
  final String zip;
  final String address1;
  final String address2;
  final String memo;

  const ShippingAddress({
    required this.name,
    required this.phone,
    required this.zip,
    required this.address1,
    this.address2 = '',
    this.memo = '',
  });

  /// 제주 배송비 추가 판정("쇼핑 기초" 지시서 4 pricing) — 주소 문자열
  /// 기준의 아주 단순한 판정이다. 정밀한 우편번호 기반 판정은 실제
  /// 주소 검색 연동 때 교체한다.
  bool get isJeju => address1.contains('제주') || zip.startsWith('63');

  factory ShippingAddress.fromFirestore(Map<String, dynamic> data) => ShippingAddress(
        name: data['name'] as String? ?? '',
        phone: data['phone'] as String? ?? '',
        zip: data['zip'] as String? ?? '',
        address1: data['address1'] as String? ?? '',
        address2: data['address2'] as String? ?? '',
        memo: data['memo'] as String? ?? '',
      );

  Map<String, dynamic> toFirestore() => {
        'name': name,
        'phone': phone,
        'zip': zip,
        'address1': address1,
        'address2': address2,
        'memo': memo,
      };
}

/// 결제 정보 — 서버(confirmShopPayment·웹훅·취소)가 승인 응답에서 필요한 필드만
/// 채운다(8차 T-4). 토스 응답 원문은 저장하지 않는다.
class PaymentInfo {
  final String? provider;
  final String? paymentKey;
  final String? method;
  final DateTime? approvedAt;
  final String? receiptUrl;
  final int? totalAmount;
  final int? canceledAmount;
  final DateTime? canceledAt;

  const PaymentInfo({
    this.provider,
    this.paymentKey,
    this.method,
    this.approvedAt,
    this.receiptUrl,
    this.totalAmount,
    this.canceledAmount,
    this.canceledAt,
  });

  bool get isEmpty => provider == null && paymentKey == null && method == null && approvedAt == null;

  factory PaymentInfo.fromFirestore(Map<String, dynamic>? data) {
    if (data == null) return const PaymentInfo();
    return PaymentInfo(
      provider: data['provider'] as String?,
      paymentKey: data['paymentKey'] as String?,
      method: data['method'] as String?,
      approvedAt: (data['approvedAt'] as Timestamp?)?.toDate(),
      receiptUrl: data['receiptUrl'] as String?,
      totalAmount: (data['totalAmount'] as num?)?.toInt(),
      canceledAmount: (data['canceledAmount'] as num?)?.toInt(),
      canceledAt: (data['canceledAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'provider': provider,
        'paymentKey': paymentKey,
        'method': method,
        'approvedAt': approvedAt != null ? Timestamp.fromDate(approvedAt!) : null,
        'receiptUrl': receiptUrl,
        'totalAmount': totalAmount,
        'canceledAmount': canceledAmount,
        'canceledAt': canceledAt != null ? Timestamp.fromDate(canceledAt!) : null,
      };
}

/// 판매자별 송장 — `sellerId`별로 따로 둔다(직판형에선 판매자가 한
/// 곳이지만, 따로 배송 상품은 공급사가 별도 발송한다).
class ShipmentInfo {
  final String? carrier;
  final String? trackingNo;
  final DateTime? shippedAt;

  const ShipmentInfo({this.carrier, this.trackingNo, this.shippedAt});

  factory ShipmentInfo.fromFirestore(Map<String, dynamic> data) => ShipmentInfo(
        carrier: data['carrier'] as String?,
        trackingNo: data['trackingNo'] as String?,
        shippedAt: (data['shippedAt'] as Timestamp?)?.toDate(),
      );

  Map<String, dynamic> toFirestore() => {
        'carrier': carrier,
        'trackingNo': trackingNo,
        'shippedAt': shippedAt != null ? Timestamp.fromDate(shippedAt!) : null,
      };
}

/// `orders/{orderId}` 문서 — 8차부터 서버(createShopOrder)만 만든다. 결제 승인·상태
/// 변경·배송 등록은 Cloud Functions/관리 도구(tool/shop_admin) 몫이다.
class ShopOrder {
  final String id;
  final String uid;
  final OrderStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<OrderItem> items;

  /// 판매자별 배송비 — key는 sellerId.
  final Map<String, int> shippingFees;
  final int itemsTotal;
  final int shippingTotal;
  final int grandTotal;
  final ShippingAddress shippingAddress;
  final PaymentInfo payment;

  /// 판매자별 송장 — key는 sellerId.
  final Map<String, ShipmentInfo> shipments;

  /// 토스 주문명("첫 상품 이름 외 n건") — 서버가 만든다.
  final String orderName;

  const ShopOrder({
    required this.id,
    required this.uid,
    this.status = OrderStatus.pendingPayment,
    required this.createdAt,
    required this.updatedAt,
    required this.items,
    this.shippingFees = const {},
    required this.itemsTotal,
    required this.shippingTotal,
    required this.grandTotal,
    required this.shippingAddress,
    this.payment = const PaymentInfo(),
    this.shipments = const {},
    this.orderName = '',
  });

  factory ShopOrder.fromFirestore(String id, Map<String, dynamic> data) => ShopOrder(
        id: id,
        uid: data['uid'] as String? ?? '',
        status: OrderStatus.fromFirestore(data['status'] as String?),
        createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        updatedAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        items: (data['items'] as List<dynamic>? ?? const [])
            .map((e) => OrderItem.fromFirestore(e as Map<String, dynamic>))
            .toList(),
        shippingFees: (data['shippingFees'] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, (v as num).toInt())),
        itemsTotal: (data['itemsTotal'] as num?)?.toInt() ?? 0,
        shippingTotal: (data['shippingTotal'] as num?)?.toInt() ?? 0,
        grandTotal: (data['grandTotal'] as num?)?.toInt() ?? 0,
        shippingAddress:
            ShippingAddress.fromFirestore(data['shippingAddress'] as Map<String, dynamic>? ?? const {}),
        payment: PaymentInfo.fromFirestore(data['payment'] as Map<String, dynamic>?),
        shipments: (data['shipments'] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, ShipmentInfo.fromFirestore(v as Map<String, dynamic>))),
        orderName: data['orderName'] as String? ?? '',
      );

  Map<String, dynamic> toFirestore() => {
        'uid': uid,
        'status': status.name,
        'createdAt': Timestamp.fromDate(createdAt),
        'updatedAt': Timestamp.fromDate(updatedAt),
        'items': items.map((e) => e.toFirestore()).toList(),
        'shippingFees': shippingFees,
        'itemsTotal': itemsTotal,
        'shippingTotal': shippingTotal,
        'grandTotal': grandTotal,
        'shippingAddress': shippingAddress.toFirestore(),
        'payment': payment.toFirestore(),
        'shipments': shipments.map((k, v) => MapEntry(k, v.toFirestore())),
        'orderName': orderName,
      };
}
