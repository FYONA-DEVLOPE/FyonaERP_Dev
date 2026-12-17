import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/push.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/gift.dart';
import '../widgets/ui.dart';

final notificationsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final d = map(await ref.watch(apiProvider).get('/partners/notifications', query: {'limit': 100}));
  return maps(d['items']);
});

/// The notification centre (everything the administration sent).
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});
  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    // Opening the centre marks everything as read (the badge goes away).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await ref.read(apiProvider).post('/partners/notifications/read', {'all': true});
        await ref.read(sessionProvider.notifier).reload();
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(notificationsProvider);
    final lang = ref.watch(localeProvider);
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('notifications'))),
      body: FyonaRefresh(
        color: Fy.primary,
        onRefresh: () async => ref.invalidate(notificationsProvider),
        child: v.when(
          skipLoadingOnRefresh: true,
          loading: () => ListView(children: const [Loading()]),
          error: (e, _) => ListView(children: [ErrorView('$e', onRetry: () => ref.invalidate(notificationsProvider), retryLabel: ref.tr('retry'))]),
          data: (items) => items.isEmpty
              ? ListView(children: [Empty(ref.tr('noNotifications'), icon: HugeIcons.strokeRoundedNotification03)])
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 30),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final n = items[i];
                    final gift = str(n['kind']) == 'gift';
                    final c = gift ? const Color(0xFFD9A93E) : soundColor(str(n['sound']));
                    final box = Box(
                      color: n['read'] == true ? null : c.withValues(alpha: context.fy.dark ? .1 : .06),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(13)),
                          child: Center(
                            child: Ic(
                              gift ? HugeIcons.strokeRoundedGift : switch (str(n['sound'])) {
                                'money' => HugeIcons.strokeRoundedMoneyReceive02,
                                'reject' => HugeIcons.strokeRoundedCancelCircle,
                                'review' => HugeIcons.strokeRoundedHourglass,
                                _ => HugeIcons.strokeRoundedNotification03,
                              },
                              color: c,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(str(n['title']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                            const SizedBox(height: 3),
                            Text(str(n['body']), style: TextStyle(color: context.fy.text2, height: 1.5)),
                            const SizedBox(height: 4),
                            Text(fmtDateTime(date(n['created_at']), lang), style: TextStyle(color: context.fy.text3, fontSize: 11.5)),
                          ]),
                        ),
                      ]),
                    );
                    // A gift opens its celebration page again.
                    return gift ? GestureDetector(onTap: () => openGiftNotice(context, ref, n), child: box) : box;
                  },
                ),
        ),
      ),
    );
  }
}
