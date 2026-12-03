import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../ads/app_open_ad_suppression.dart';
import '../../diary/models/diary.dart';
import '../../providers/auth_provider.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens.dart';
import '../../providers/effective_pets_provider.dart';
import '../diary_page_image_service.dart';
import '../diary_page_template_prefs.dart';
import '../page_templates.dart';
import '../providers/diary_book_switch.dart';
import 'diary_book_setup_screen.dart';

/// 공유 시트 호출 — 테스트에서 바꿔 끼운다.
typedef DiaryPageSharer = Future<void> Function(List<XFile> files);

final diaryPageSharerProvider = Provider<DiaryPageSharer>(
  (ref) => (files) async {
    await SharePlus.instance.share(ShareParams(files: files));
  },
);

/// 이벤트 해시태그(9차) — Firestore `config/event.hashtag`가 비어 있지 않은 문자열일 때만(100자 이하),
/// 문서·필드 없음·오류·로딩이면 null.
final eventHashtagProvider = StreamProvider<String?>((ref) {
  try {
    return ref
        .watch(diaryBookFirestoreProvider)
        .collection('config')
        .doc('event')
        .snapshots()
        .map((d) {
          final v = d.data()?['hashtag'];
          return v is String && v.trim().isNotEmpty && v.trim().length <= 100 ? v.trim() : null;
        })
        .transform(StreamTransformer<String?, String?>.fromHandlers(handleError: (e, s, sink) => sink.add(null)));
  } catch (_) {
    return Stream.value(null);
  }
});

/// 그 일기의 그림일기 장 PNG(1080×1440, 쪽이 여러 장이면 여러 장)를 시스템 공유
/// 시트로 보낸다(4차 업데이트 K-4) — 사용자가 버튼을 눌렀을 때만, 지금 보고 있는
/// 양식([template], 6차 M-4)으로. 렌더링한 이미지라 원본 사진의 EXIF·위치 정보는
/// 들어가지 않는다. 공유 앱에 다녀오는 동안 앱 오프닝 광고가 뜨지 않게 억제한다.
Future<void> shareDiaryPage(
  BuildContext context,
  WidgetRef ref,
  Diary diary, {
  DiaryPageTemplate template = DiaryPageTemplate.notebook,
  String petName = '',
}) async {
  final uid = ref.read(authStateProvider).value?.uid;
  if (uid == null) return;
  final suppression = ref.read(adSuppressionProvider);
  final sharer = ref.read(diaryPageSharerProvider);
  final service = ref.read(diaryPageImageServiceProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  // 9차: 이벤트 해시태그(config/event.hashtag)가 있으면 공유를 누를 때 클립보드에만 복사(팝업·자동
  // 게시 없음). 없거나 못 읽으면 지금 그대로(fail-closed).
  final hashtag = ref.read(eventHashtagProvider).value;
  if (hashtag != null) {
    try {
      await Clipboard.setData(ClipboardData(text: hashtag));
      messenger?.showSnackBar(const SnackBar(content: Text('해시태그를 복사했어요')));
    } catch (e) {
      debugPrint('[shareDiaryPage] 해시태그 복사 실패(무시): $e');
    }
  }
  try {
    await suppression.during(() async {
      final built = await diaryPageEntryFor(diary, uid);
      final files = await service.generate(built.entry, share: true, template: template, petName: petName);
      await sharer([for (final f in files) XFile(f.path, mimeType: 'image/png')]);
    });
  } catch (e) {
    debugPrint('[shareDiaryPage] 공유 실패: $e');
    messenger?.showSnackBar(const SnackBar(content: Text('그림일기 장을 공유하지 못했어요. 다시 시도해 주세요.')));
  }
}

/// 일기 한 편의 그림일기 장 보기(4차 업데이트 K-2) — 위쪽 양식 고르기 칩(사진관·
/// 네컷·사진카드·공책, 6차 M-4·사진관 지시서), 전체 화면 이미지(핀치 확대), 하단 [공유하기]·
/// [그림일기 전체 보기]. 내 일기 한 장 보기라 미리보기 워터마크는 그리지 않는다.
class DiaryPageScreen extends ConsumerStatefulWidget {
  final Diary diary;

  const DiaryPageScreen({super.key, required this.diary});

  @override
  ConsumerState<DiaryPageScreen> createState() => _DiaryPageScreenState();
}

class _DiaryPageScreenState extends ConsumerState<DiaryPageScreen> {
  static const _prefs = DiaryPageTemplatePrefs();

  /// 마지막으로 고른 양식(읽는 중이면 아직 모름).
  DiaryPageTemplate? _remembered;
  bool _prefLoaded = false;

  /// 이 화면에서 고른 양식(아직 안 골랐으면 null → 기억한 양식/사진관형/공책형).
  DiaryPageTemplate? _picked;

  /// 못 쓰는 양식 칩을 눌렀을 때의 회색 안내.
  String? _blockedNotice;

  Diary get diary => widget.diary;

  @override
  void initState() {
    super.initState();
    _prefs.load().then((t) {
      if (!mounted) return;
      setState(() {
        _remembered = t;
        _prefLoaded = true;
      });
    });
  }

  /// 이 일기의 반려동물 이름 — 목록을 아직 불러오는 중이면 null(빈 이름으로 한 번 그렸다가
  /// 다시 그리지 않게 기다린다). 못 불러오면 빈 이름.
  String? _petName() {
    final petsAsync = ref.watch(effectivePetsProvider);
    if (!petsAsync.hasValue && !petsAsync.hasError) return null;
    final pets = petsAsync.value ?? const [];
    return pets.where((p) => diary.petIds.contains(p.id)).firstOrNull?.name ?? '';
  }

  void _onChip(DiaryPageTemplate template, int photoCount) {
    if (!diaryPageTemplateAvailable(template, photoCount)) {
      setState(() => _blockedNotice = diaryPageTemplateUnavailableNotice(template));
      return;
    }
    setState(() {
      _picked = template;
      _blockedNotice = null;
    });
    _prefs.save(template);
  }

  @override
  Widget build(BuildContext context) {
    // 공유할 때 복사할 이벤트 해시태그를 미리 구독해 둔다(9차, 없으면 null).
    ref.watch(eventHashtagProvider);
    final uid = ref.watch(authStateProvider).value?.uid;
    final entryAsync = uid == null ? null : ref.watch(diaryPageEntryProvider((diary: diary, uid: uid)));
    final photoCount = entryAsync?.value?.entry.photos.length;
    final ready = uid != null && _prefLoaded && photoCount != null;
    final template = ready ? (_picked ?? initialDiaryPageTemplate(_remembered, photoCount)) : DiaryPageTemplate.notebook;
    // 이름은 네컷형·사진관형 제목에만 쓴다 — 그때만 반려동물 목록을 읽는다.
    final pendingName = ready && diaryPageTemplateUsesPetName(template) ? _petName() : '';
    final petName = pendingName ?? '';
    final args = (diary: diary, uid: uid ?? '', share: false, template: template, petName: petName);
    final imagesAsync = ready && pendingName != null ? ref.watch(diaryPageImagesProvider(args)) : null;

    Widget loading() => const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('그림일기 장 그리는 중…', style: TextStyle(fontSize: 15, color: AppColors.textSecondary)),
        ],
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('그림일기 장')),
      body: uid == null
          ? const SizedBox.shrink()
          : Column(
              children: [
                if (ready)
                  _TemplateChips(
                    selected: template,
                    photoCount: photoCount,
                    onTap: (t) => _onChip(t, photoCount),
                  ),
                if (_blockedNotice != null) _GrayNotice(key: const ValueKey('diary_page_template_blocked'), text: _blockedNotice!),
                Expanded(
                  child: imagesAsync == null
                      ? loading()
                      : imagesAsync.when(
                          loading: loading,
                          error: (error, _) => Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    '그림일기 장을 만들지 못했어요. 다시 시도해 주세요',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 15, color: AppColors.textSecondary),
                                  ),
                                  const SizedBox(height: 16),
                                  OutlinedButton(
                                    onPressed: () => ref.invalidate(diaryPageImagesProvider(args)),
                                    child: const Text('다시 시도'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          data: (images) => Column(
                            children: [
                              if (images.missingPhotoCount > 0)
                                DiaryPageMissingPhotosNotice(count: images.missingPhotoCount),
                              Expanded(
                                child: PageView(
                                  children: [
                                    for (final file in images.files)
                                      InteractiveViewer(
                                        maxScale: 4,
                                        child: Center(
                                          child: Padding(
                                            padding: const EdgeInsets.all(AppSpacing.page),
                                            child: Image.file(file, fit: BoxFit.contain, semanticLabel: '그림일기 장'),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (images.textTruncated)
                                const _GrayNotice(
                                  key: ValueKey('diary_page_truncated'),
                                  text: kDiaryPageTruncatedNotice,
                                ),
                              if (images.files.length > 1)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '옆으로 넘기면 이어지는 장이 있어요 (${images.files.length}장)',
                                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                                  ),
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.page, 8, AppSpacing.page, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('diary_page_share'),
                  // 이름을 불러오는 중이면 잠깐 막는다(제목에 이름 없이 공유되지 않게).
                  onPressed: pendingName == null
                      ? null
                      : () => shareDiaryPage(context, ref, diary, template: template, petName: petName),
                  icon: const Icon(Icons.ios_share, size: 20),
                  label: const Text('공유하기'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          DiaryBookSetupScreen(initialPetId: diary.petIds.isEmpty ? null : diary.petIds.first),
                    ),
                  ),
                  child: const Text('그림일기 전체 보기'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 양식 고르기 칩 4개(사진관·네컷·사진카드·공책 순) — 작은 미리보기 그림 + 이름. 고른 칩은 네이비 테두리,
/// 이 일기에서 못 쓰는 양식은 회색(눌러도 바뀌지 않고 아래에 안내만).
class _TemplateChips extends StatelessWidget {
  final DiaryPageTemplate selected;
  final int photoCount;
  final ValueChanged<DiaryPageTemplate> onTap;

  const _TemplateChips({required this.selected, required this.photoCount, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.page, 12, AppSpacing.page, 0),
      child: Row(
        children: [
          for (final (i, t) in kDiaryPageTemplateChipOrder.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: _TemplateChip(
                template: t,
                selected: t == selected,
                available: diaryPageTemplateAvailable(t, photoCount),
                onTap: () => onTap(t),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TemplateChip extends StatelessWidget {
  final DiaryPageTemplate template;
  final bool selected;
  final bool available;
  final VoidCallback onTap;

  const _TemplateChip({required this.template, required this.selected, required this.available, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = diaryPageTemplateLabel(template);
    return Semantics(
      button: true,
      selected: selected,
      enabled: available,
      label: '$label 양식',
      child: InkWell(
        key: ValueKey('diary_page_template_${template.name}'),
        borderRadius: BorderRadius.circular(AppRadius.field),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceLight,
            borderRadius: BorderRadius.circular(AppRadius.field),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.borderCard,
              width: selected ? 2 : 1,
            ),
          ),
          child: Opacity(
            opacity: available ? 1 : 0.45,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 30,
                  height: 40,
                  child: CustomPaint(painter: _TemplateThumbPainter(template, available: available)),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: available ? AppColors.textPrimary : AppColors.textPlaceholder,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 칩 안 작은 미리보기 그림(3:4) — 실제 장을 줄인 게 아니라 양식 모양만.
class _TemplateThumbPainter extends CustomPainter {
  final DiaryPageTemplate template;
  final bool available;

  _TemplateThumbPainter(this.template, {required this.available});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = available ? AppColors.notebookLine : AppColors.borderCard;
    final photo = Paint()..color = available ? AppColors.navyTint.withValues(alpha: 0.35) : AppColors.borderCard;
    switch (template) {
      case DiaryPageTemplate.notebook:
        canvas.drawRRect(RRect.fromLTRBR(0, 0, w, h, const Radius.circular(2)), Paint()..color = AppColors.warmBackground);
        canvas.drawRRect(RRect.fromLTRBR(0, 0, w, h, const Radius.circular(2)), outline);
        canvas.drawRect(Rect.fromLTWH(4, 5, w - 8, h * 0.3), photo);
        final grid = Paint()
          ..color = available ? AppColors.primary.withValues(alpha: 0.5) : AppColors.borderCard
          ..strokeWidth = 0.8;
        for (var i = 0; i < 4; i++) {
          final y = h * 0.5 + i * 4.0;
          canvas.drawLine(Offset(4, y), Offset(w - 4, y), grid);
        }
      case DiaryPageTemplate.polaroid:
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = AppColors.softPanel);
        canvas.save();
        canvas.translate(w / 2, h * 0.45);
        canvas.rotate(-0.07);
        final card = Rect.fromCenter(center: Offset.zero, width: w * 0.72, height: h * 0.7);
        canvas.drawRect(card, Paint()..color = Colors.white);
        canvas.drawRect(card, outline);
        canvas.drawRect(Rect.fromLTWH(card.left + 2, card.top + 2, card.width - 4, card.width - 4), photo);
        canvas.drawRect(
          Rect.fromCenter(center: Offset(0, card.top), width: 9, height: 3),
          Paint()..color = available ? AppColors.butter : AppColors.borderCard,
        );
        canvas.restore();
      case DiaryPageTemplate.fourCut:
        canvas.drawRRect(
          RRect.fromLTRBR(0, 0, w, h, const Radius.circular(2)),
          Paint()..color = available ? AppColors.primary : AppColors.textPlaceholder,
        );
        final cell = Paint()..color = available ? AppColors.onNavyCaption : AppColors.borderCard;
        final cw = (w - 9) / 2;
        final ch = cw * 0.75;
        for (var r = 0; r < 2; r++) {
          for (var c = 0; c < 2; c++) {
            canvas.drawRect(Rect.fromLTWH(3 + c * (cw + 3), 3 + r * (ch + 3), cw, ch), cell);
          }
        }
        canvas.drawRect(
          Rect.fromLTWH(w * 0.2, h * 0.72, w * 0.6, 3),
          Paint()..color = available ? AppColors.butter : AppColors.borderCard,
        );
      case DiaryPageTemplate.photoStrip:
        // 회백색 종이 위 살짝 기운 흰 인화지 — 세로 띠 두 줄(컷 4개씩) + 위 테이프.
        canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = AppColors.softPanel);
        canvas.save();
        canvas.translate(w / 2, h / 2);
        canvas.rotate(-0.044);
        final paper = Rect.fromCenter(center: Offset.zero, width: w * 0.78, height: h * 0.88);
        canvas.drawRect(paper, Paint()..color = Colors.white);
        canvas.drawRect(paper, outline);
        final laneW = paper.width / 2;
        final cw = laneW - 3;
        final ch = cw * 0.7;
        for (var lane = 0; lane < 2; lane++) {
          for (var r = 0; r < 4; r++) {
            canvas.drawRect(
              Rect.fromLTWH(paper.left + lane * laneW + 1.5, paper.top + 2.5 + r * (ch + 1.2), cw, ch),
              photo,
            );
          }
        }
        canvas.drawRect(
          Rect.fromCenter(center: Offset(0, paper.top), width: 9, height: 3),
          Paint()..color = available ? AppColors.butter : AppColors.borderCard,
        );
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _TemplateThumbPainter old) => old.template != template || old.available != available;
}

/// 회색 정보 톤 한 줄(빨강·주황 없이).
class _GrayNotice extends StatelessWidget {
  final String text;

  const _GrayNotice({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.page, 8, AppSpacing.page, 0),
      child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
    );
  }
}

/// "사진 n장은 아직 올라가는 중이라 빠졌어요" — 회색 정보 톤, 0장이면 그리지 않는다.
class DiaryPageMissingPhotosNotice extends StatelessWidget {
  final int count;

  const DiaryPageMissingPhotosNotice({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(AppSpacing.page, 12, AppSpacing.page, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: AppColors.softPanel, borderRadius: BorderRadius.circular(12)),
      child: Text(
        '사진 $count장은 아직 올라가는 중이라 빠졌어요',
        style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
      ),
    );
  }
}

/// 첫 장 시트 등에서 쓰는 그림일기 장 썸네일(첫 쪽) — 만드는 중이면 자리만.
class DiaryPageThumbnail extends ConsumerWidget {
  final Diary diary;
  final double height;

  const DiaryPageThumbnail({super.key, required this.diary, this.height = 220});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authStateProvider).value?.uid;
    final images = uid == null
        ? null
        : ref
              .watch(
                diaryPageImagesProvider(
                  (diary: diary, uid: uid, share: false, template: DiaryPageTemplate.notebook, petName: ''),
                ),
              )
              .value;
    final File? first = images == null || images.files.isEmpty ? null : images.files.first;
    return SizedBox(
      height: height,
      child: first == null
          ? const Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)))
          : Image.file(first, fit: BoxFit.contain, semanticLabel: '그림일기 장'),
    );
  }
}
