import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../data/address_search.dart';
import '../models/shop_order.dart';
import '../screens/address_search_screen.dart';

const _memoNone = '선택 안 함';
const _memoDirect = '직접 입력';
const _memoPresets = [_memoNone, '문 앞에 놓아 주세요', '경비실에 맡겨 주세요', '배송 전에 연락 주세요', _memoDirect];

/// 배송지 입력 상태 — 쇼핑 주문서와 그림일기 책 주문서(9차)가 같이 쓴다.
class ShippingAddressFormController extends ChangeNotifier {
  final name = TextEditingController();
  final phone = TextEditingController();
  final zip = TextEditingController();
  final address1 = TextEditingController();
  final address2 = TextEditingController();
  final memo = TextEditingController();
  final zipFocus = FocusNode();
  final address2Focus = FocusNode();

  /// 주소 검색을 쓸 수 없을 때(키 없음·호출 실패)만 우편번호·기본 주소 칸을 직접 입력하게 연다.
  bool manualAddress = false;
  String? memoPreset;

  List<TextEditingController> get _all => [name, phone, zip, address1, address2, memo];

  /// 하나라도 적었는지(작성 중 확인용).
  bool get hasAnyText => _all.any((c) => c.text.trim().isNotEmpty);

  /// 필수 칸(받는 사람·연락처·우편번호·기본 주소)을 다 채웠는지 — 우편번호가 비면 결제 버튼 비활성.
  bool get isFilled =>
      name.text.trim().isNotEmpty &&
      phone.text.trim().isNotEmpty &&
      zip.text.trim().isNotEmpty &&
      address1.text.trim().isNotEmpty;

  ShippingAddress get address => ShippingAddress(
        name: name.text.trim(),
        phone: phone.text.trim(),
        zip: zip.text.trim(),
        address1: address1.text.trim(),
        address2: address2.text.trim(),
        memo: memo.text.trim(),
      );

  void changed() => notifyListeners();

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    zipFocus.dispose();
    address2Focus.dispose();
    super.dispose();
  }
}

/// 배송지 입력칸 묶음 — 받는 사람·연락처·주소(카카오 주소 검색, 8차 T-7)·배송 메모. 카드 안에 넣는다.
class ShippingAddressForm extends ConsumerWidget {
  final ShippingAddressFormController controller;

  const ShippingAddressForm({super.key, required this.controller});

  /// [주소 검색] — 고르면 우편번호·기본 주소가 채워지고 상세 주소 칸에 포커스. 키가 없거나 호출이
  /// 실패하면 직접 입력으로 연다(앱이 막히지 않게). 검색어·결과는 저장하지 않는다.
  Future<void> _openAddressSearch(BuildContext context, WidgetRef ref) async {
    final search = ref.read(addressSearchProvider);
    if (!search.isAvailable) {
      _openManualAddress(context);
      return;
    }
    final result = await Navigator.of(
      context,
    ).push<AddressResult>(MaterialPageRoute(builder: (_) => const AddressSearchScreen()));
    if (!context.mounted || result == null) return;
    if (identical(result, AddressSearchScreen.unavailable) || result.zip.isEmpty) {
      _openManualAddress(context);
      return;
    }
    controller.zip.text = result.zip;
    controller.address1.text = result.roadAddress;
    controller.changed();
    controller.address2Focus.requestFocus();
  }

  void _openManualAddress(BuildContext context) {
    controller.manualAddress = true;
    controller.changed();
    controller.zipFocus.requestFocus();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('주소 검색을 쓸 수 없어요. 우편번호와 주소를 직접 입력해 주세요.')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _FieldLabel('받는 사람'),
            _AddressField(controller: c.name, hint: '이름', onChanged: c.changed),
            const _FieldLabel('연락처'),
            _AddressField(
              controller: c.phone,
              hint: '010-0000-0000',
              keyboardType: TextInputType.phone,
              onChanged: c.changed,
            ),
            const _FieldLabel('주소'),
            Row(
              children: [
                Expanded(
                  child: _AddressField(
                    controller: c.zip,
                    hint: '우편번호',
                    keyboardType: TextInputType.number,
                    readOnly: !c.manualAddress,
                    focusNode: c.zipFocus,
                    onChanged: c.changed,
                  ),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.field)),
                    ),
                    onPressed: () => _openAddressSearch(context, ref),
                    child: const Text('주소 검색'),
                  ),
                ),
              ],
            ),
            _AddressField(
              controller: c.address1,
              hint: c.manualAddress ? '기본 주소' : '주소 검색으로 채워져요',
              readOnly: !c.manualAddress,
              onChanged: c.changed,
            ),
            _AddressField(
              controller: c.address2,
              hint: '상세주소 (동·호수, 선택)',
              focusNode: c.address2Focus,
              onChanged: c.changed,
            ),
            const _FieldLabel('배송 메모', optional: true),
            DropdownButtonFormField<String>(
              initialValue: c.memoPreset,
              isExpanded: true,
              hint: const Text('선택 안 함'),
              items: [for (final preset in _memoPresets) DropdownMenuItem(value: preset, child: Text(preset))],
              onChanged: (value) {
                c.memoPreset = value;
                if (value != _memoDirect) c.memo.text = value == _memoNone ? '' : (value ?? '');
                if (value == _memoDirect) c.memo.clear();
                c.changed();
              },
            ),
            if (c.memoPreset == _memoDirect) ...[
              const SizedBox(height: 10),
              _AddressField(controller: c.memo, hint: '배송 메모를 적어 주세요', onChanged: c.changed),
            ],
          ],
        );
      },
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  final bool optional;

  const _FieldLabel(this.text, {this.optional = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text.rich(
        TextSpan(
          text: text,
          children: [
            if (optional)
              const TextSpan(
                text: ' (선택)',
                style: TextStyle(fontWeight: FontWeight.w400, color: AppColors.textSecondary),
              ),
          ],
        ),
        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
      ),
    );
  }
}

class _AddressField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final TextInputType? keyboardType;
  final VoidCallback onChanged;
  final bool readOnly;
  final FocusNode? focusNode;

  const _AddressField({
    required this.controller,
    required this.hint,
    this.keyboardType,
    required this.onChanged,
    this.readOnly = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        readOnly: readOnly,
        focusNode: focusNode,
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          hintText: hint,
          // 읽기 전용(주소 검색으로 채워지는 칸)은 옅은 회색 바탕.
          fillColor: readOnly ? AppColors.softPanel : null,
        ),
      ),
    );
  }
}
