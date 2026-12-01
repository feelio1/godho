import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../config/kakao_map_config.dart';

/// 주소 검색 결과 한 줄 — 도로명 주소·지번 주소·우편번호(도로명 주소의 zone_no).
class AddressResult {
  final String roadAddress;
  final String jibunAddress;
  final String zip;

  const AddressResult({required this.roadAddress, required this.jibunAddress, required this.zip});
}

/// 검색을 쓸 수 없다(키 없음·호출 실패) — 주문서는 직접 입력으로 연다.
class AddressSearchUnavailable implements Exception {
  const AddressSearchUnavailable();
}

/// 주소 검색(8차 T-7) — 검색어·결과는 저장하지 않는다.
abstract class AddressSearch {
  /// 이 기기에서 검색을 쓸 수 있는지(키 설정 여부). false면 주문서가 바로 직접 입력으로.
  bool get isAvailable;

  Future<List<AddressResult>> search(String query);
}

/// 카카오 로컬 주소 검색 API(`/v2/local/search/address.json`) — 이미 쓰는 `KAKAO_REST_KEY`,
/// 새 패키지 없이 `http`로.
class KakaoAddressSearch implements AddressSearch {
  final http.Client? client;

  const KakaoAddressSearch({this.client});

  static final Uri _endpoint = Uri.parse('https://dapi.kakao.com/v2/local/search/address.json');

  @override
  bool get isAvailable => isKakaoRestConfigured;

  @override
  Future<List<AddressResult>> search(String query) async {
    if (!isAvailable) throw const AddressSearchUnavailable();
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final c = client ?? http.Client();
      final res = await c
          .get(_endpoint.replace(queryParameters: {'query': q, 'size': '30'}),
              headers: {'Authorization': 'KakaoAK $kakaoRestKey'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) throw const AddressSearchUnavailable();
      return parseKakaoAddressResults(res.body);
    } on AddressSearchUnavailable {
      rethrow;
    } catch (_) {
      throw const AddressSearchUnavailable();
    }
  }
}

/// 카카오 응답 → 결과. 우편번호가 있는 도로명 주소만(배송에 우편번호가 필요하다).
List<AddressResult> parseKakaoAddressResults(String body) {
  final json = jsonDecode(body) as Map<String, dynamic>;
  final docs = (json['documents'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
  final results = <AddressResult>[];
  for (final d in docs) {
    final road = d['road_address'] as Map<String, dynamic>?;
    final jibun = d['address'] as Map<String, dynamic>?;
    final zip = road?['zone_no'] as String? ?? '';
    final roadName = road?['address_name'] as String? ?? '';
    if (zip.isEmpty || roadName.isEmpty) continue;
    final building = road?['building_name'] as String? ?? '';
    results.add(AddressResult(
      roadAddress: building.isEmpty ? roadName : '$roadName ($building)',
      jibunAddress: jibun?['address_name'] as String? ?? '',
      zip: zip,
    ));
  }
  return results;
}

final addressSearchProvider = Provider<AddressSearch>((ref) => const KakaoAddressSearch());
