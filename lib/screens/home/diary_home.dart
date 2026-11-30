import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../ads/global_banner_ad.dart';
import '../../diary/diary_daily_question.dart';
import '../../diary/models/diary.dart';
import '../../diary/providers/diary_providers.dart';
import '../../diary/screens/diary_detail_screen.dart';
import '../../diary/screens/diary_form_screen.dart';
import '../../diary/screens/on_this_day_diary_card.dart';
import '../../diary/screens/sample_diary_page_image.dart';
import '../../diary/screens/today_diary_row.dart';
import '../../diary_book/diary_page_image_service.dart';
import '../../diary_book/page_templates.dart';
import '../../diary_book/providers/diary_book_switch.dart';
import '../../diary_book/screens/diary_book_setup_screen.dart';
import '../../diary_book/screens/diary_page_screen.dart';
import '../../models/pet.dart';
import '../../providers/auth_provider.dart';
import '../../providers/effective_pets_provider.dart';
import '../../providers/nav_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../theme/app_text_styles.dart';
import '../../utils/keep_words.dart';
import '../../utils/pet_guard.dart';
import '../../widgets/mascot_image.dart';
import '../../widgets/our_pet_card.dart';
import '../fee_overview_screen.dart';
import '../home_screen.dart' show HomeHeader;
import '../login_screen.dart';
import 'home_shortcut_panel.dart';

/// 그림일기 홈(7차 S-3) — 시작 고르기에서 "우리 아이 그림일기"를 고른 홈.
///
/// - 로그인 + 반려동물: 버터색 "오늘" 카드 → 그림일기 장 모음(장 수 · 최근 장
///   썸네일 · [그림일기 만들기]) → 1년 전 오늘 → 다가오는 예약·진료기록 →
///   바로가기 → 광고.
/// - 로그인 + 0마리: 견본 장 → 등록 안내 + [반려동물 등록] → 바로가기 → 광고.
/// - 게스트: 견본 장 + 손글씨 한 줄 + [로그인하고 일기 쓰기] → 바로가기 → 광고
///   ("우리 아이" 탭의 게스트 규칙은 그대로 — 견본은 앱 에셋이라 보여 줘도 된다).
/// - 그림일기 스위치가 닫히면 견본·썸네일·만들기 버튼 없이 최근 일기 3편 요약.
///
/// "연속 ○일"·목표·남은 개수 같은 압박 장치는 쓰지 않는다.
class DiaryHome extends ConsumerWidget {
  const DiaryHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    final pets = user == null ? null : ref.watch(effectivePetsProvider).value;
    final book = ref.watch(diaryBookVisibleProvider);

    final List<Widget> body;
    if (user == null) {
      body = [_GuestCard(book: book)];
    } else if (pets == null) {
      body = const [];
    } else if (pets.isEmpty) {
      body = [_NoPetCard(book: book)];
    } else {
      final pet = pets.first;
      body = [
        _TodayCard(pet: pet),
        const SizedBox(height: 14),
        book ? _PagesCard(pet: pet) : _RecentDiariesCard(pet: pet),
        const OnThisDayDiaryCard(),
        const Padding(padding: EdgeInsets.only(top: 14), child: OurPetCard()),
      ];
    }

    return ListView(
      key: const ValueKey('diary_home'),
      padding: const EdgeInsets.fromLTRB(AppSpacing.page, 12, AppSpacing.page, 16),
      children: [
        const HomeHeader(),
        const SizedBox(height: 16),
        ...body,
        const SizedBox(height: 28),
        HomeShortcutPanel(
          items: [
            HomeShortcut(
              icon: Icons.add_box_outlined,
              label: '동물병원 확인하기',
              caption: user == null ? '로그인 없이' : null,
              onTap: () => ref.read(selectedTabProvider.notifier).state = AppTab.map.index,
            ),
            HomeShortcut(
              icon: Icons.bar_chart_outlined,
              label: '동네 진료비 보기',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FeeOverviewScreen())),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.section),
        const GlobalBannerAd(inline: true),
      ],
    );
  }
}

class _ButterCard extends StatelessWidget {
  final Widget child;

  const _ButterCard({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        decoration: BoxDecoration(color: AppColors.warmBackground, borderRadius: BorderRadius.circular(AppRadius.card)),
        child: child,
      );
}

class _WhiteCard extends StatelessWidget {
  final Widget child;

  const _WhiteCard({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
        decoration: BoxDecoration(color: AppColors.surfaceLight, borderRadius: BorderRadius.circular(AppRadius.card)),
        child: child,
      );
}

const _lockLine = Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(Icons.lock_outline, size: 15, color: AppColors.textSecondary),
    SizedBox(width: 4),
    Text('나만 볼 수 있어요', style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
  ],
);

/// 버터색 "오늘" 카드 — 날짜(오늘 일기가 있으면 날씨까지) · 손글씨 질문 ·
/// [일기 쓰기], 오늘 이미 썼으면 [오늘 일기 보기].
class _TodayCard extends ConsumerWidget {
  final Pet pet;

  const _TodayCard({required this.pet});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = DateTime.now();
    final diary = ref.watch(todayDiaryProvider(pet.id)).value;
    final date = DateFormat('M월 d일 EEEE', 'ko').format(today);
    final weather = diary?.weather?.label;
    final text = diary == null ? diaryDailyQuestionFor(today, pet.name) : '${pet.name}의 오늘 일기를 남겼어요';
    return _ButterCard(
      child: Column(
        key: const ValueKey('diary_home_today'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      weather == null ? date : '$date · $weather',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      keepWords(text),
                      style: AppTextStyles.hand(size: 28, color: AppColors.textPrimary, height: 1.25),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const MascotImage(size: 72),
            ],
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            key: const ValueKey('diary_home_write'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => diary == null
                    ? DiaryFormScreen(defaultPetIds: [pet.id])
                    : DiaryDetailScreen(diaryId: diary.id),
              ),
            ),
            icon: Icon(diary == null ? Icons.edit_outlined : Icons.menu_book_outlined, size: 20),
            label: Text(diary == null ? '일기 쓰기' : '오늘 일기 보기'),
          ),
        ],
      ),
    );
  }
}

/// 그림일기 장 모음 — "그림일기 {n}장이 모였어요 · 나만 볼 수 있어요" + 최근
/// 일기(최대 6편)의 공책형 그림일기 장 썸네일 가로 목록 + [그림일기 만들기].
/// 썸네일은 그림일기 장 이미지 캐시를 다시 쓰고, 만드는 동안·실패하면 일기
/// 사진 썸네일(없으면 크림색 빈 장).
class _PagesCard extends ConsumerWidget {
  final Pet pet;

  const _PagesCard({required this.pet});

  static const maxThumbnails = 6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = homeDiaryPageCount(ref.watch(diaryCountForPetProvider(pet.id)));
    final diaries = (ref.watch(diariesForPetProvider(pet.id)).value ?? const <Diary>[]).take(maxThumbnails).toList();
    return _WhiteCard(
      key: const ValueKey('diary_home_pages'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            count == null ? '그림일기' : '그림일기 $count장이 모였어요',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 6),
          const Align(alignment: Alignment.centerLeft, child: _lockLine),
          const SizedBox(height: 16),
          if (diaries.isEmpty)
            Column(
              children: [
                const SampleDiaryPageImage(width: 150),
                const SizedBox(height: 10),
                Text(
                  keepWords('일기를 쓰면 이렇게 그림일기 장이 돼요'),
                  textAlign: TextAlign.center,
                  style: AppTextStyles.hand(size: 22, color: AppColors.textPrimary),
                ),
              ],
            )
          else
            SizedBox(
              height: _PageThumb.height + 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: diaries.length,
                separatorBuilder: (context, i) => const SizedBox(width: 12),
                itemBuilder: (context, i) => _PageThumb(diary: diaries[i]),
              ),
            ),
          const SizedBox(height: 16),
          OutlinedButton(
            key: const ValueKey('diary_home_make_book'),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiaryBookSetupScreen(initialPetId: pet.id))),
            child: const Text('그림일기 만들기'),
          ),
        ],
      ),
    );
  }
}

class _PageThumb extends ConsumerWidget {
  final Diary diary;

  const _PageThumb({required this.diary});

  static const height = 160.0;
  static const width = height * 3 / 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authStateProvider).value?.uid;
    final images = uid == null
        ? null
        : ref
            .watch(diaryPageImagesProvider(
              (diary: diary, uid: uid, share: false, template: DiaryPageTemplate.notebook, petName: ''),
            ))
            .value;
    final File? page = images == null || images.files.isEmpty ? null : images.files.first;
    final photos = sortedDiaryPhotos(diary.photos);
    final Widget picture;
    if (page != null) {
      picture = Image.file(page, fit: BoxFit.cover, semanticLabel: '그림일기 장');
    } else if (photos.isNotEmpty) {
      picture = CachedNetworkImage(
        imageUrl: photos.first.displayThumbPath,
        fit: BoxFit.cover,
        errorWidget: (context, url, error) => const ColoredBox(color: AppColors.warmBackground),
      );
    } else {
      picture = const ColoredBox(color: AppColors.warmBackground);
    }
    return Semantics(
      button: true,
      label: '${DateFormat('M월 d일').format(diary.date)} 그림일기 장',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiaryPageScreen(diary: diary))),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: width,
                height: height,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.borderCard),
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: picture,
              ),
              const SizedBox(height: 8),
              Text(
                DateFormat('MM.dd').format(diary.date),
                style: AppTextStyles.mono(size: 13.5, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 그림일기 스위치가 닫혔을 때 — 최근 일기 3편 요약(날짜 · 첫 줄).
class _RecentDiariesCard extends ConsumerWidget {
  final Pet pet;

  const _RecentDiariesCard({required this.pet});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final diaries = (ref.watch(diariesForPetProvider(pet.id)).value ?? const <Diary>[]).take(3).toList();
    if (diaries.isEmpty) return const SizedBox.shrink();
    return _WhiteCard(
      key: const ValueKey('diary_home_recent'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('최근 일기', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 6),
          const Align(alignment: Alignment.centerLeft, child: _lockLine),
          const SizedBox(height: 8),
          for (final diary in diaries)
            InkWell(
              onTap: () =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => DiaryDetailScreen(diaryId: diary.id))),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 52,
                      child: Text(
                        DateFormat('MM.dd').format(diary.date),
                        style: AppTextStyles.mono(size: 14, color: AppColors.textSecondary),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        diary.text.trim().isEmpty
                            ? diary.activities.map((a) => a.label).join(' · ')
                            : diary.text.trim().split('\n').first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 게스트 — 견본 장 + 손글씨 한 줄 + [로그인하고 일기 쓰기] + "나만 볼 수 있어요".
class _GuestCard extends StatelessWidget {
  final bool book;

  const _GuestCard({required this.book});

  @override
  Widget build(BuildContext context) {
    return _ButterCard(
      child: Column(
        key: const ValueKey('diary_home_guest'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            keepWords(book ? '일기를 쓰면 이렇게 그림일기 장이 돼요' : '우리 아이의 하루를 일기로 남겨 보세요'),
            style: AppTextStyles.hand(size: 26, color: AppColors.textPrimary, height: 1.25),
          ),
          if (book) ...[const SizedBox(height: 16), const Center(child: SampleDiaryPageImage(width: 200))],
          const SizedBox(height: 18),
          FilledButton(
            key: const ValueKey('diary_home_login'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LoginScreen())),
            child: const Text('로그인하고 일기 쓰기'),
          ),
          const SizedBox(height: 10),
          const Center(child: _lockLine),
        ],
      ),
    );
  }
}

/// 로그인 + 반려동물 0마리 — 견본 장 + 등록 안내 + [반려동물 등록](pet_guard).
class _NoPetCard extends ConsumerWidget {
  final bool book;

  const _NoPetCard({required this.book});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _ButterCard(
      child: Column(
        key: const ValueKey('diary_home_no_pet'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (book) ...[const Center(child: SampleDiaryPageImage(width: 200)), const SizedBox(height: 16)],
          Text(
            keepWords('우리 아이를 등록하면 일기를 쓸 수 있어요'),
            textAlign: TextAlign.center,
            style: AppTextStyles.hand(size: 24, color: AppColors.textPrimary, height: 1.25),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('diary_home_register_pet'),
            onPressed: () => ensurePetForWriting(context, ref),
            child: const Text('반려동물 등록'),
          ),
        ],
      ),
    );
  }
}
