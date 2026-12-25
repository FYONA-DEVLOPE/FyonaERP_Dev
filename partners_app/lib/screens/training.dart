import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/tutorial_player.dart';
import '../widgets/tutorial_reels.dart';
import '../widgets/ui.dart';
import 'sara.dart';

/// «الشروحات التعليمية» (owner 22-12c): the videos the administration put
/// for marketers — the phone's system (personal and business), the
/// computer's system (business) and this app itself. They are written in
/// FYONA Control, in the marketers' own place, apart from the users' ones.
final tutorialsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final r = map(await ref.watch(apiProvider).get('/partners/tutorials'));
  return maps(r['lists']);
});

/// Before signing in: this app's own lessons only (owner 25-12c).
final openTutorialsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final r = map(await ref.watch(apiProvider).get('/partners/tutorials/open'));
  return maps(r['lists']);
});

/// Replaced in tests: what plays a video.
EngineFactory? tutorialEngine;

/// Whose lessons, and the lists behind each door: his own app first, then
/// what he explains to merchants — the users' app on each device and section.
const kTutorialGroups = <(String, List<String>)>[
  ('app', ['partners_app']),
  ('users', ['business_mobile', 'personal', 'business_desktop']),
];

class TrainingScreen extends ConsumerStatefulWidget {
  const TrainingScreen({super.key, this.open = false});

  /// Opened from the sign-in page: no filter, this app's lessons only.
  final bool open;
  @override
  ConsumerState<TrainingScreen> createState() => _TrainingScreenState();
}

class _TrainingScreenState extends ConsumerState<TrainingScreen> {
  String? _group, _track;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final lang = ref.watch(localeProvider);
    final source = widget.open ? openTutorialsProvider : tutorialsProvider;
    final data = ref.watch(source);
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('training'))),
      body: SafeArea(
        child: RefreshIndicator(
          color: Fy.primary,
          onRefresh: () async => ref.invalidate(source),
          child: data.when(
            loading: () => ListView(children: const [SizedBox(height: 120), Loading()]),
            error: (e, _) => ListView(padding: const EdgeInsets.all(16), children: [ErrorView(e.toString(), retryLabel: ref.tr('retry'), onRetry: () => ref.invalidate(source))]),
            data: (lists) {
              final by = {for (final l in lists) str(l['track']): maps(l['sections'])};
              final groups = [for (final g in kTutorialGroups) if (g.$2.any(by.containsKey)) g];
              if (groups.isEmpty) {
                return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                  Empty(ref.tr('trainingEmpty'), icon: HugeIcons.strokeRoundedVideo01),
                  const SizedBox(height: 12),
                  if (!widget.open) _askSara(context, lang),
                ]);
              }
              final group = groups.firstWhere((g) => g.$1 == _group, orElse: () => groups.first);
              final tracks = [for (final t in group.$2) if (by.containsKey(t)) t];
              final track = tracks.contains(_track) ? _track! : tracks.first;
              final sections = by[track]!;
              return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                Text(ref.tr('trainingSub'), style: TextStyle(color: p.text2, fontWeight: FontWeight.w700, height: 1.5)),
                const SizedBox(height: 12),
                if (groups.length > 1)
                Row(children: [
                  for (var i = 0; i < groups.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: _Door(
                        key: ValueKey('group-${groups[i].$1}'),
                        icon: groups[i].$1 == 'app' ? HugeIcons.strokeRoundedUserGroup : HugeIcons.strokeRoundedStore01,
                        label: ref.tr('tutGroup_${groups[i].$1}'),
                        count: [for (final t in groups[i].$2) for (final s in by[t] ?? const <Map<String, dynamic>>[]) maps(s['videos']).length].fold<int>(0, (a, b) => a + b),
                        on: groups[i].$1 == group.$1,
                        onTap: () => setState(() {
                          _group = groups[i].$1;
                          _track = null;
                        }),
                      ),
                    ),
                  ],
                ]),
                if (group.$1 == 'users') ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [
                      for (final t in tracks)
                        Expanded(
                          child: GestureDetector(
                            key: ValueKey('track-$t'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _track = t);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
                              decoration: BoxDecoration(color: t == track ? p.surface : Colors.transparent, borderRadius: BorderRadius.circular(11), border: Border.all(color: t == track ? p.border : Colors.transparent)),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                HugeIcon(icon: t == 'business_desktop' ? HugeIcons.strokeRoundedComputer : HugeIcons.strokeRoundedSmartPhone01, size: 20, color: t == track ? Fy.primaryLight : p.text2),
                                const SizedBox(height: 4),
                                FittedBox(fit: BoxFit.scaleDown, child: Text(ref.tr('tutTrack_$t'), maxLines: 1, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: t == track ? Fy.primaryLight : p.text2))),
                              ]),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ],
                const SizedBox(height: 6),
                for (final s in sections) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 8),
                    child: Row(children: [
                      Container(width: 4, height: 20, decoration: BoxDecoration(color: Fy.primary, borderRadius: BorderRadius.circular(2))),
                      const SizedBox(width: 8),
                      Expanded(child: Text(str(s[lang == 'en' ? 'title_en' : 'title_ar'], str(s['title_ar'])), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, height: 1.4, color: Fy.primaryLight))),
                      Text('${maps(s['videos']).length}', style: TextStyle(color: p.text3, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                  for (final v in maps(s['videos']))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: TutorialTile(
                        key: ValueKey('video-${v['id']}'),
                        video: v,
                        lang: lang,
                        onTap: () {
                          final all = maps(s['videos']);
                          final at = all.indexWhere((x) => x['id'] == v['id']);
                          Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
                            builder: (_) => TutorialReelsScreen(videos: all, index: at < 0 ? 0 : at, lang: lang, accent: Fy.primary, engine: tutorialEngine ?? (id, l) => WebTutorialEngine(id, lang: l)),
                          ));
                        },
                      ),
                    ),
                ],
                const SizedBox(height: 14),
                if (!widget.open) _askSara(context, lang),
              ]);
            },
          ),
        ),
      ),
    );
  }

  Widget _askSara(BuildContext context, String lang) => Box(
        key: const ValueKey('training-ask-sara'),
        padding: const EdgeInsets.all(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaraScreen())),
        child: Row(children: [
          const SaraFace(size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ref.tr('trainingAskSara'), style: const TextStyle(fontWeight: FontWeight.w900, height: 1.4)),
              Text(ref.tr('saraEntrySub'), style: TextStyle(color: context.fy.text2, fontSize: 12, height: 1.4)),
            ]),
          ),
          Icon(Icons.chevron_right, color: context.fy.text3),
        ]),
      );
}

/// «الشروحات»: the same button on his home page and on the sign-in page.
class TrainingButton extends ConsumerWidget {
  const TrainingButton({super.key, this.open = false});
  final bool open;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
        color: Fy.primary,
        borderRadius: BorderRadius.circular(23),
        child: InkWell(
          borderRadius: BorderRadius.circular(23),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrainingScreen(open: open)));
          },
          child: Container(
            height: 46,
            padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const HugeIcon(icon: HugeIcons.strokeRoundedPlayCircle, color: Colors.white, size: 24),
                const SizedBox(width: 8),
                Text(ref.tr(open ? 'trainingOpen' : 'trainingShort'), maxLines: 1, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15.5)),
              ]),
            ),
          ),
        ),
      );
}

class _Door extends StatelessWidget {
  const _Door({super.key, required this.icon, required this.label, required this.count, required this.on, required this.onTap});
  final List<List<dynamic>> icon;
  final String label;
  final int count;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Material(
      color: on ? Fy.primary : p.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? Fy.primary : p.border)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            HugeIcon(icon: icon, color: on ? Colors.white : Fy.primaryLight, size: 24),
            const SizedBox(height: 6),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: on ? Colors.white : p.text))),
            Text('$count', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5, color: on ? Colors.white70 : p.text3)),
          ]),
        ),
      ),
    );
  }
}
