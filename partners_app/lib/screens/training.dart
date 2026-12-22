import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'sara.dart';

/// «الفيديوهات التعليمية» (owner 22-12c): what the administration wants a
/// marketer to watch before he starts — the system's features, how to use
/// it, how to deal with merchants. The list is written in FYONA Control.
final trainingProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final r = map(await ref.watch(apiProvider).get('/partners/training'));
  return [if (r['items'] is List) for (final x in r['items'] as List) if (x is Map) map(x)];
});

/// Opens a video outside the app (replaced in tests).
Future<bool> Function(Uri) openVideo = (u) => launchUrl(u, mode: LaunchMode.externalApplication);

class TrainingScreen extends ConsumerWidget {
  const TrainingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final lang = ref.watch(localeProvider);
    final data = ref.watch(trainingProvider);
    Widget askSara() => Box(
          key: const ValueKey('training-ask-sara'),
          padding: const EdgeInsets.all(12),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaraScreen())),
          child: Row(children: [
            const SaraFace(size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ref.tr('trainingAskSara'), style: const TextStyle(fontWeight: FontWeight.w900, height: 1.4)),
                Text(ref.tr('saraEntrySub'), style: TextStyle(color: p.text2, fontSize: 12, height: 1.4)),
              ]),
            ),
            Icon(lang == 'en' ? Icons.chevron_right : Icons.chevron_left, color: p.text3),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('training'))),
      body: SafeArea(
        child: RefreshIndicator(
          color: Fy.primary,
          onRefresh: () async => ref.invalidate(trainingProvider),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            Text(ref.tr('trainingSub'), style: TextStyle(color: p.text2, fontWeight: FontWeight.w700, height: 1.5)),
            const SizedBox(height: 12),
            ...data.when(
              loading: () => [const Loading()],
              error: (e, _) => [ErrorView(e.toString(), retryLabel: ref.tr('retry'), onRetry: () => ref.invalidate(trainingProvider))],
              data: (items) => [
                if (items.isEmpty) Empty(ref.tr('trainingEmpty'), icon: HugeIcons.strokeRoundedVideo01),
                for (var i = 0; i < items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Box(
                      key: ValueKey('video-$i'),
                      padding: const EdgeInsets.all(10),
                      onTap: () async {
                        final u = Uri.tryParse(str(items[i]['url']));
                        var ok = false;
                        try {
                          ok = u != null && await openVideo(u);
                        } catch (_) {}
                        if (!ok && context.mounted) toast(context, ref.tr('trainingOpenFail'), error: true);
                      },
                      child: Row(children: [
                        Container(
                          width: 76,
                          height: 58,
                          decoration: BoxDecoration(color: const Color(0xFF131418), borderRadius: BorderRadius.circular(14)),
                          child: Stack(alignment: Alignment.center, children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: const BoxDecoration(color: Fy.primary, shape: BoxShape.circle),
                              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 24),
                            ),
                            PositionedDirectional(
                              top: 5,
                              start: 7,
                              child: Text('${i + 1}', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, fontSize: 12)),
                            ),
                          ]),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(str(items[i][lang == 'en' ? 'title_en' : 'title_ar'], str(items[i]['title_ar'])),
                                style: const TextStyle(fontWeight: FontWeight.w900, height: 1.4)),
                            if (lang != 'en' && str(items[i]['about_ar']).isNotEmpty)
                              Text(str(items[i]['about_ar']), style: TextStyle(color: p.text2, fontSize: 12, height: 1.45)),
                            if (num0(items[i]['minutes']) > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Row(mainAxisSize: MainAxisSize.min, children: [
                                  Ic(HugeIcons.strokeRoundedClock01, size: 13, color: p.text3),
                                  const SizedBox(width: 4),
                                  Text(ref.tr('minutesN', {'n': '${num0(items[i]['minutes']).toInt()}'}), style: TextStyle(color: p.text3, fontSize: 12, fontWeight: FontWeight.w700)),
                                ]),
                              ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            askSara(),
          ]),
        ),
      ),
    );
  }
}
