import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../diary_book/providers/diary_book_switch.dart';
import '../../diary_book/screens/diary_page_screen.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../utils/network_error.dart';
import '../../widgets/inline_error_message.dart';
import '../diary_photo_display.dart';
import '../diary_photo_display_merge.dart';
import '../diary_photo_display_widgets.dart';
import '../diary_photo_upload_queue.dart';
import '../diary_photo_upload_queue_service.dart';
import '../models/diary.dart';
import '../providers/diary_providers.dart';
import 'diary_form_screen.dart';
import 'diary_weather_icons.dart';

/// 일기 상세("방향 개편" 지시서 D) — 사진 좌우 넘김(탭하면 전체 화면),
/// 날짜·날씨·태그·글, 수정/삭제. 백그라운드 업로드 대기열이 바뀌면
/// (`DiaryPhotoUploadQueueService.instance.changeTick`, "일기 재수정"
/// 지시서 2-3) 일기 문서·대기열 조회를 다시 불러 "올리는 중" 표시를
/// 서버 사진으로 자동 교체한다.
class DiaryDetailScreen extends ConsumerStatefulWidget {
  final String diaryId;

  const DiaryDetailScreen({super.key, required this.diaryId});

  @override
  ConsumerState<DiaryDetailScreen> createState() => _DiaryDetailScreenState();
}

class _DiaryDetailScreenState extends ConsumerState<DiaryDetailScreen> {
  @override
  void initState() {
    super.initState();
    DiaryPhotoUploadQueueService.instance.changeTick.addListener(_onQueueChanged);
  }

  @override
  void dispose() {
    DiaryPhotoUploadQueueService.instance.changeTick.removeListener(_onQueueChanged);
    super.dispose();
  }

  void _onQueueChanged() {
    if (!mounted) return;
    ref.invalidate(diaryProvider(widget.diaryId));
    ref.invalidate(diaryPendingPhotosProvider(widget.diaryId));
  }

  @override
  Widget build(BuildContext context) {
    final diaryAsync = ref.watch(diaryProvider(widget.diaryId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('일기'),
        actions: [
          diaryAsync.maybeWhen(
            data: (diary) => diary == null
                ? const SizedBox.shrink()
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () async {
                          final saved = await Navigator.of(context).push<bool>(
                            MaterialPageRoute(builder: (_) => DiaryFormScreen(existing: diary)),
                          );
                          if (saved == true) ref.invalidate(diaryProvider(widget.diaryId));
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _confirmDelete(context, ref, diary),
                      ),
                    ],
                  ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: diaryAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => InlineErrorMessage(
          error: error,
          onRetry: () => ref.invalidate(diaryProvider(widget.diaryId)),
        ),
        data: (diary) =>
            diary == null ? const Center(child: Text('일기를 찾을 수 없어요')) : _DiaryDetailBody(diary: diary),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref, Diary diary) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('일기 삭제'),
        content: const Text('이 일기와 첨부한 사진을 삭제합니다. 이 작업은 되돌릴 수 없습니다.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('취소')),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('삭제', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final uid = ref.read(authStateProvider).value?.uid;
    if (uid == null) return;
    try {
      await ref.read(diaryRepositoryProvider).deleteDiary(uid, diary.id);
      // 아직 이 기기 대기열에 남아 올라가는 중이던 사진·로컬 파일도
      // 함께 치운다("일기 재수정" 지시서 2-6).
      await DiaryPhotoUploadQueueService.instance.cancelForDiary(diary.id);
      ref.invalidate(diariesPageProvider);
      if (context.mounted) Navigator.of(context).pop();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(actionFailureMessage(e, '삭제'))),
        );
      }
    }
  }
}

class _DiaryDetailBody extends ConsumerWidget {
  final Diary diary;

  const _DiaryDetailBody({required this.diary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localPending = diary.pendingPhotoCount > 0
        ? ref.watch(diaryPendingPhotosProvider(diary.id)).value ?? const <DiaryPhotoQueueItem>[]
        : const <DiaryPhotoQueueItem>[];
    final displayPhotos = mergeDiaryPhotosForDisplay(
      uploaded: diary.photos,
      localPending: localPending,
      pendingPhotoCount: diary.pendingPhotoCount,
    );
    final hasGivenUp = displayPhotos.any((p) => p.kind == DiaryDisplayPhotoKind.localPending && p.givenUp);

    // Android 15 edge-to-edge(7차 S-6): 목록 끝이 제스처 막대에 가리지 않게 아래 여백에
    // 시스템 막대 높이를 더한다.
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.page,
        AppSpacing.page,
        AppSpacing.page,
        AppSpacing.page + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (displayPhotos.isNotEmpty) ...[
          _PhotoPager(photos: displayPhotos),
          if (hasGivenUp) ...[
            const SizedBox(height: 10),
            _RetryUploadBanner(diaryId: diary.id),
          ],
          const SizedBox(height: AppSpacing.section),
        ],
        // 그림일기 장으로 보기(4차 업데이트 K-2) — 그림일기 스위치가 열렸을 때만.
        if (ref.watch(diaryBookVisibleProvider)) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('diary_page_view'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => DiaryPageScreen(diary: diary)),
              ),
              icon: const Icon(Icons.menu_book_outlined, size: 20),
              label: const Text('그림일기 장으로 보기'),
            ),
          ),
          const SizedBox(height: AppSpacing.section),
        ],
        Row(
          children: [
            Text(
              DateFormat('yyyy.MM.dd (E)', 'ko_KR').format(diary.date),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (diary.weather != null) ...[
              const SizedBox(width: 8),
              Icon(diaryWeatherIcon(diary.weather!), size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 2),
              Text(diary.weather!.label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            ],
          ],
        ),
        if (diary.activities.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: diary.activities
                .map((a) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.pill)),
                      child: Text(a.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primaryTextTone)),
                    ))
                .toList(),
          ),
        ],
        if (diary.text.trim().isNotEmpty) ...[
          const SizedBox(height: AppSpacing.section),
          Text(diary.text, style: const TextStyle(fontSize: 14.5, height: 1.6, color: AppColors.textPrimary)),
        ],
      ],
    );
  }
}

/// "사진을 올리지 못했어요 · 다시 시도" 안내("일기 재수정" 지시서 2-4) —
/// 누르면 이 일기의 대기열 항목을 전부 초기화하고 바로 다시 올린다.
class _RetryUploadBanner extends ConsumerStatefulWidget {
  final String diaryId;

  const _RetryUploadBanner({required this.diaryId});

  @override
  ConsumerState<_RetryUploadBanner> createState() => _RetryUploadBannerState();
}

class _RetryUploadBannerState extends ConsumerState<_RetryUploadBanner> {
  bool _retrying = false;

  Future<void> _retry() async {
    setState(() => _retrying = true);
    await DiaryPhotoUploadQueueService.instance.retryDiary(widget.diaryId);
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceLight,
        borderRadius: BorderRadius.circular(AppRadius.field),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('사진을 올리지 못했어요', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: _retrying ? null : _retry,
            child: Text(_retrying ? '다시 시도 중…' : '다시 시도'),
          ),
        ],
      ),
    );
  }
}

class _PhotoPager extends StatefulWidget {
  final List<DiaryDisplayPhoto> photos;

  const _PhotoPager({required this.photos});

  @override
  State<_PhotoPager> createState() => _PhotoPagerState();
}

class _PhotoPagerState extends State<_PhotoPager> {
  late final PageController _controller;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
    // 상세에 들어오자마자 첫 장·다음 장 원본을 미리 받아 둔다("일기
    // 수정" 지시서 2-2) — 레이아웃이 끝난 뒤라야 context로 안전하게
    // precache할 수 있다. 서버에 올라간 사진만 precache 대상이다(로컬
    // 파일·자리표시는 네트워크 요청이 아니다).
    WidgetsBinding.instance.addPostFrameCallback((_) => _precacheAround(0));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _precacheAround(int index) {
    if (!mounted) return;
    for (final i in diaryPhotoPrecacheIndices(index: index, total: widget.photos.length)) {
      final path = widget.photos[i].networkPath;
      if (path == null) continue;
      precacheImage(
        CachedNetworkImageProvider(path),
        context,
        onError: (exception, stackTrace) {},
      );
    }
  }

  void _openFullScreen(int index) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _FullScreenPhotoViewer(photos: widget.photos, initialIndex: index)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 실제로 보이는 너비(기기 배율 포함) 기준으로만 디코딩한다 — 목록
    // 썸네일과 같은 절약("일기 수정" 지시서 2-3). 전체화면만 이 한도
    // 없이 원본 그대로 디코딩한다.
    final memCacheWidth = (MediaQuery.of(context).size.width * MediaQuery.of(context).devicePixelRatio).round();

    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: SizedBox(
            height: 280,
            child: PageView.builder(
              controller: _controller,
              itemCount: widget.photos.length,
              onPageChanged: (i) {
                setState(() => _page = i);
                _precacheAround(i);
              },
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => _openFullScreen(i),
                child: DiaryDisplayImage(
                  photo: widget.photos[i],
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: 280,
                  memCacheWidth: memCacheWidth,
                ),
              ),
            ),
          ),
        ),
        if (widget.photos.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < widget.photos.length; i++)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i == _page ? AppColors.primary : AppColors.borderInput,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _FullScreenPhotoViewer extends StatefulWidget {
  final List<DiaryDisplayPhoto> photos;
  final int initialIndex;

  const _FullScreenPhotoViewer({required this.photos, required this.initialIndex});

  @override
  State<_FullScreenPhotoViewer> createState() => _FullScreenPhotoViewerState();
}

class _FullScreenPhotoViewerState extends State<_FullScreenPhotoViewer> {
  late final PageController _controller;

  @override
  void initState() {
    super.initState();
    _controller = PageController(initialPage: widget.initialIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) => _precacheAround(widget.initialIndex));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _precacheAround(int index) {
    if (!mounted) return;
    for (final i in diaryPhotoPrecacheIndices(index: index, total: widget.photos.length)) {
      final path = widget.photos[i].networkPath;
      if (path == null) continue;
      precacheImage(
        CachedNetworkImageProvider(path),
        context,
        onError: (exception, stackTrace) {},
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, iconTheme: const IconThemeData(color: Colors.white)),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.photos.length,
        onPageChanged: _precacheAround,
        itemBuilder: (context, i) => InteractiveViewer(
          child: Center(
            // 전체화면은 원본 해상도 그대로 디코딩한다(memCacheWidth 없음,
            // 확대해서 볼 수 있어야 하므로 — "일기 수정" 지시서 2-3).
            child: DiaryDisplayImage(photo: widget.photos[i], fit: BoxFit.contain),
          ),
        ),
      ),
    );
  }
}
