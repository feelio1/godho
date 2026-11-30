import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ads/global_banner_ad.dart';
import '../../providers/nav_provider.dart';
import '../../shop/models/product.dart';
import '../../shop/providers/shop_providers.dart';
import '../../shop/screens/shop_home_screen.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../widgets/home_shop_recommendation.dart';
import '../home_screen.dart' show HomeHeader;
import 'home_shortcut_panel.dart';

/// 쇼핑 홈(7차 S-3) — 쇼핑 스위치가 열렸을 때만 이 홈을 그린다([HomeScreen]이
/// 닫힘·로딩·오류면 동물병원 홈으로). 순서: 배송 안내 띠 → 우리 아이에게 맞는
/// (Pet 프로필만 근거) 또는 일반 추천 → 카테고리 칩(상품 있는 것만, 누르면 쇼핑
/// 탭) → 새로 들어왔어요(2열, 최대 6) + [쇼핑 전체 보기] → 바로가기 → 직판 고지 →
/// 광고. 병원 데이터 카드는 넣지 않고, 과장 배지·취소선·"마감 임박"도 없다.
class ShopHome extends ConsumerWidget {
  const ShopHome({super.key});

  static const newProductLimit = 6;

  void _openShop(WidgetRef ref, {ProductCategory? category}) {
    ref.read(shopCategoryFilterProvider.notifier).state = category;
    ref.read(selectedTabProvider.notifier).state = AppTab.shop.index;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(homeShopPreviewWithBasisProvider).value;
    final recommended = preview?.products ?? const <Product>[];
    final available = ref.watch(availableShopCategoriesProvider).value ?? const <ProductCategory>{};
    final categories = visibleShopCategories(available);
    final newProducts = ref.watch(shopNewProductsProvider(newProductLimit)).value ?? const <Product>[];

    const page = EdgeInsets.symmetric(horizontal: AppSpacing.page);
    return ListView(
      key: const ValueKey('shop_home'),
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 16),
      children: [
        const Padding(padding: page, child: HomeHeader(trailing: ShopCartButton())),
        const SizedBox(height: 16),
        const ShopShippingStrip(),
        if (recommended.isNotEmpty) ...[
          Padding(
            padding: page,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  preview?.petName != null
                      ? '${preview!.petName}에게 맞는'
                      : preview?.basis != null
                          ? '우리 아이에게 맞는'
                          : '이런 용품이 있어요',
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
                if (preview?.basis != null) ...[
                  const SizedBox(height: 2),
                  Text('${preview!.basis} 기준이에요', style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            key: const ValueKey('shop_home_recommended'),
            height: 150 + ShopProductCard.textAreaHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: page,
              itemCount: recommended.length,
              separatorBuilder: (context, i) => const SizedBox(width: 12),
              itemBuilder: (context, i) => SizedBox(width: 150, child: ShopProductCard(product: recommended[i])),
            ),
          ),
        ],
        if (categories.isNotEmpty) ...[
          const SizedBox(height: 8),
          SizedBox(
            key: const ValueKey('shop_home_categories'),
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: page,
              itemCount: categories.length,
              separatorBuilder: (context, i) => const SizedBox(width: 8),
              itemBuilder: (context, i) => OutlinedButton(
                onPressed: () => _openShop(ref, category: categories[i]),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: Text(categories[i].label),
              ),
            ),
          ),
        ],
        if (newProducts.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Padding(
            padding: page,
            child: Text(
              '새로 들어왔어요',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: page,
            child: LayoutBuilder(
              builder: (context, constraints) {
                const spacing = 16.0;
                final cardWidth = (constraints.maxWidth - spacing) / 2;
                return GridView.builder(
                  key: const ValueKey('shop_home_new'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: newProducts.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: spacing,
                    crossAxisSpacing: spacing,
                    mainAxisExtent: cardWidth + ShopProductCard.textAreaHeight(context),
                  ),
                  itemBuilder: (context, i) => ShopProductCard(product: newProducts[i]),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 16),
        Padding(
          padding: page,
          child: OutlinedButton(
            key: const ValueKey('shop_home_all'),
            onPressed: () => _openShop(ref),
            child: const Text('쇼핑 전체 보기'),
          ),
        ),
        const SizedBox(height: 28),
        Padding(
          padding: page,
          child: HomeShortcutPanel(
            items: [
              HomeShortcut(
                icon: Icons.sticky_note_2_outlined,
                label: '우리 아이 그림일기',
                onTap: () => ref.read(selectedTabProvider.notifier).state = AppTab.pet.index,
              ),
              HomeShortcut(
                icon: Icons.add_box_outlined,
                label: '동물병원 확인하기',
                onTap: () => ref.read(selectedTabProvider.notifier).state = AppTab.map.index,
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(AppSpacing.page, AppSpacing.section, AppSpacing.page, 0),
          child: Text(
            '판매자는 아깽이상점이고, 상품은 공급업체에서 직접 보내요.',
            style: TextStyle(fontSize: 13.5, height: 1.5, color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpacing.section),
        const GlobalBannerAd(inline: true),
      ],
    );
  }
}
