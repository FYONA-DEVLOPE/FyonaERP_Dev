import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/desktop/desktop_edition.dart';
import '../../core/network/api_client.dart' show serverBaseUrlProvider;
import '../../core/network/dio_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/connectivity_widgets.dart';
import 'tutorial_player.dart';
import 'tutorial_reels.dart';

/// «الشروحات التعليمية» (owner 22-12c): the videos the administration wrote
/// in FYONA Control. A phone shows the personal section's tutorials and the
/// business section's phone tutorials; the computer shows its own business
/// tutorials. Each list appears only when the administration switched it on.
final tutorialsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final desktop = DesktopEdition.enabled;
  final r = await ref.watch(apiClientProvider).getSafe<dynamic>('/tutorials', queryParameters: {'platform': desktop ? 'desktop' : 'mobile'});
  final lists = maps(map(r.data)['lists']);
  // The computer has the Business section only (owner 11-12).
  return [for (final l in lists) if (!desktop || str(l['track']) != 'personal') l];
});

/// Replaced in tests: what plays a video.
EngineFactory? tutorialEngineForTests;

/// Opens a lesson the reels way, with the rest of its section behind it.
Future<void> openTutorialReels(BuildContext context, WidgetRef ref, List<Map<String, dynamic>> videos, Map<String, dynamic> video, String lang) {
  final api = ref.read(serverBaseUrlProvider);
  final at = videos.indexWhere((x) => x['id'] == video['id']);
  return Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    builder: (_) => TutorialReelsScreen(
      videos: videos,
      index: at < 0 ? 0 : at,
      lang: lang,
      accent: AppColors.primary,
      engine: tutorialEngineForTests ?? (id, l) => defaultTutorialEngine(api, id, l),
    ),
  ));
}

class TutorialsPage extends ConsumerStatefulWidget {
  /// [section]: the section the menu was opened from — 'personal' shows the
  /// personal tutorials only, 'business' the business ones only (owner
  /// 23-12: each section has its own tutorials, never the other's).
  const TutorialsPage({super.key, this.section});
  final String? section;
  @override
  ConsumerState<TutorialsPage> createState() => _TutorialsPageState();
}

class _TutorialsPageState extends ConsumerState<TutorialsPage> {
  String? _track;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final ar = lang != 'en';
    String t(String a, String e) => ar ? a : e;
    final data = ref.watch(tutorialsProvider);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final side = wide ? (width - 1180).clamp(0, 4000) / 2 + 24 : 16.0;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: AppColors.textPrimary),
        title: Text(t('الشروحات التعليمية', 'Tutorials'), style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.textPrimary)),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () async => ref.invalidate(tutorialsProvider),
          child: data.when(
            loading: () => ListView(children: [const SizedBox(height: 140), Center(child: CircularProgressIndicator(color: AppColors.primary))]),
            error: (e, _) => ListView(padding: const EdgeInsets.all(24), children: [
              const SizedBox(height: 60),
              const Center(child: OfflineSignalArt()),
              const SizedBox(height: 12),
              Text(t('تعذر تحميل الشروحات. تحقق من الإنترنت.', 'Could not load the tutorials. Check the internet.'), textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              const SizedBox(height: 14),
              Center(
                child: FilledButton(
                  key: const ValueKey('tutorials-retry'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                  onPressed: () => ref.invalidate(tutorialsProvider),
                  child: Text(t('إعادة المحاولة', 'Retry'), style: const TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
            data: (all) {
              final own = widget.section;
              final lists = [
                for (final l in all)
                  if (own == null || (str(l['track']) == 'personal') == (own == 'personal')) l,
              ];
              // Opened before subscribing (the plans): both sections, each
              // behind its own filter — also when one has no lesson yet.
              if (own == null && lists.isNotEmpty && !DesktopEdition.enabled) {
                for (final tr in const ['business_mobile', 'personal']) {
                  if (!lists.any((l) => str(l['track']) == tr)) lists.add({'track': tr, 'sections': const []});
                }
                lists.sort((a, b) => (str(a['track']) == 'personal' ? 1 : 0) - (str(b['track']) == 'personal' ? 1 : 0));
              }
              if (lists.isEmpty) {
                return ListView(padding: const EdgeInsets.all(24), children: [
                  const SizedBox(height: 80),
                  Icon(Icons.smart_display_outlined, size: 54, color: AppColors.textTertiary),
                  const SizedBox(height: 12),
                  Text(t('الشروحات تنزل هنا قريباً', 'The tutorials will appear here soon'), textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 16, color: AppColors.textPrimary)),
                ]);
              }
              final tracks = [for (final l in lists) str(l['track'])];
              final track = tracks.contains(_track) ? _track!
                  : str(lists.firstWhere((l) => maps(l['sections']).isNotEmpty, orElse: () => lists.first)['track']);
              final sections = maps(lists.firstWhere((l) => str(l['track']) == track)['sections']);
              String name(String tr) => tr == 'personal' ? t('القسم الشخصي', 'Personal') : t('قسم الأعمال', 'Business');
              return ListView(padding: EdgeInsets.fromLTRB(side, 4, side, 28), children: [
                if (tracks.length > 1) ...[
                  const SizedBox(height: 4),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: AppColors.surfaceVariant, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
                        child: Row(children: [
                          for (final tr in tracks)
                            Expanded(
                              child: GestureDetector(
                                key: ValueKey('track-$tr'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _track = tr);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(color: tr == track ? AppColors.primary : Colors.transparent, borderRadius: BorderRadius.circular(12)),
                                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Icon(tr == 'personal' ? Icons.person_rounded : Icons.storefront_rounded, size: 18, color: tr == track ? Colors.white : AppColors.textSecondary),
                                    const SizedBox(width: 6),
                                    Flexible(child: Text(name(tr), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 14, color: tr == track ? Colors.white : AppColors.textSecondary))),
                                  ]),
                                ),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                ],
                if (sections.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 90),
                    child: Column(children: [
                      Icon(Icons.smart_display_outlined, size: 54, color: AppColors.textTertiary),
                      const SizedBox(height: 12),
                      Text(t('شروحات هذا القسم تنزل هنا قريباً', 'The tutorials of this section will appear here soon'), textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.textPrimary)),
                    ]),
                  ),
                for (final s in sections) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 18, bottom: 10),
                    child: Row(children: [
                      Container(width: 4, height: 20, decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(width: 8),
                      Expanded(child: Text(str(s[ar ? 'title_ar' : 'title_en'], str(s['title_ar'])), style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w900, fontSize: 18, height: 1.4, color: AppColors.primary))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                        decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                        child: Text('${maps(s['videos']).length}', style: TextStyle(fontFamily: 'Cairo', color: AppColors.primary, fontWeight: FontWeight.w900, fontSize: 12.5)),
                      ),
                    ]),
                  ),
                  LayoutBuilder(builder: (context, box) {
                    // One column on a phone; two or three on a computer.
                    final cols = box.maxWidth >= 1050 ? 3 : (box.maxWidth >= 680 ? 2 : 1);
                    final w = (box.maxWidth - (cols - 1) * 12) / cols;
                    return Wrap(spacing: 12, runSpacing: 12, children: [
                      for (final v in maps(s['videos']))
                        SizedBox(
                          width: w,
                          child: TutorialTile(
                            key: ValueKey('video-${v['id']}'),
                            video: v,
                            lang: lang,
                            onTap: () => openTutorialReels(context, ref, maps(s['videos']), v, lang),
                          ),
                        ),
                    ]);
                  }),
                ],
              ]);
            },
          ),
        ),
      ),
    );
  }
}
