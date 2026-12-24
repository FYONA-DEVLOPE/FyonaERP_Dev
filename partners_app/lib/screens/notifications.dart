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
import 'bank_change.dart';
import 'centre.dart';
import 'leads.dart';
import 'operations.dart';
import 'payouts.dart';
import 'sara.dart';
import 'team.dart';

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
                                'broadcast' => HugeIcons.strokeRoundedMegaphone01,
                                'contract' => HugeIcons.strokeRoundedCalendar03,
                                'payout' => HugeIcons.strokeRoundedMoneySend02,
                                'welcome' => HugeIcons.strokeRoundedCheckmarkBadge01,
                                'lead' => HugeIcons.strokeRoundedLocation05,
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
                        const SizedBox(width: 4),
                        Icon(Directionality.of(context) == TextDirection.rtl ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
                            size: 20, color: context.fy.text3),
                      ]),
                    );
                    // Owner 17-12c: every notice opens its details (a gift
                    // its celebration page, an operation its full card).
                    return GestureDetector(
                      key: Key('notice-${str(n['id'])}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => openNotice(context, ref, n),
                      child: box,
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// Opens what a notice is about. [n] is a row of the centre (its values
/// under `data`) or a tapped push (the same values flat).
Future<void> openNotice(BuildContext context, WidgetRef ref, Map<String, dynamic> n) async {
  final data = {...n, ...map(n['data'])};
  final kind = str(data['kind'], str(n['payload']));
  if (kind == 'gift') {
    openGiftNotice(context, ref, n);
    return;
  }
  if (kind.startsWith('centre')) {
    // Owner 24-12c: a post of «مركز الإدارة والمراقبة» (or an answer in its
    // discussion) opens the post itself.
    ref.invalidate(centreProvider);
    final id = str(data['post_id']);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => id.isEmpty ? const CentreScreen() : PostScreen(id: id)));
    return;
  }
  if (kind.startsWith('bank_')) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BankChangeScreen()));
    return;
  }
  final opId = str(data['referral_id'], str(data['ref_no']));
  if ((kind.startsWith('referral') || kind.startsWith('team_share')) && opId.isNotEmpty) {
    try {
      final o = map(await ref.read(apiProvider).get('/partners/operations/$opId'));
      if (!context.mounted) return;
      if (o.isNotEmpty) {
        showOperation(context, ref, o);
        return;
      }
    } catch (_) {
      // no connection, or the operation is no longer listed: the text below
    }
    if (!context.mounted) return;
  }
  if (kind.startsWith('lead')) {
    // Owner 21-12b: a merchant sent or passed to him → the request itself.
    ref.invalidate(leadsProvider);
    final id = str(data['lead_id']);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => id.isEmpty ? const LeadsScreen() : LeadScreen(lead: {'id': id, 'ref_no': str(data['ref_no'])})));
    return;
  }
  if (kind.startsWith('team')) {
    // Owner 21-12: a new member, a new level, a changed share → his team page.
    ref.invalidate(teamProvider);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const TeamScreen()));
    return;
  }
  if (kind.startsWith('sara')) {
    // Owner 22-12c: «وقت التسويق» → Sara, with today's advice.
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SaraScreen()));
    return;
  }
  if (kind.startsWith('payout')) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutsScreen()));
    return;
  }
  final title = str(data['title']);
  final body = str(data['body']);
  if (title.isEmpty && body.isEmpty) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    return;
  }
  final when = date(n['created_at']);
  final lang = ref.read(localeProvider);
  sheet(context, title: ref.tr('noticeDetails'), builder: (c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Box(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title.isNotEmpty) Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5, height: 1.45)),
          if (title.isNotEmpty && body.isNotEmpty) const SizedBox(height: 8),
          if (body.isNotEmpty) SelectableText(body, style: TextStyle(color: c.fy.text2, fontSize: 14.5, height: 1.7)),
          if (when != null) ...[
            const SizedBox(height: 10),
            Text(fmtDateTime(when, lang), style: TextStyle(color: c.fy.text3, fontSize: 12)),
          ],
        ]),
      ),
    ]);
  });
}
