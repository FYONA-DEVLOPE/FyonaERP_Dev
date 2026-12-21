import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/ui.dart';
import 'shell.dart';

final opsStatus = StateProvider<String>((_) => 'all');
final opsProduct = StateProvider<String>((_) => 'all');
final opsQuery = StateProvider<String>((_) => '');

final opsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final st = ref.watch(opsStatus);
  final pr = ref.watch(opsProduct);
  final q = ref.watch(opsQuery).trim();
  final d = map(await ref.watch(apiProvider).get('/partners/operations', query: {
    if (st != 'all') 'status': st,
    if (pr != 'all') 'product': pr,
    if (q.isNotEmpty) 'q': q,
    'limit': 200,
  }));
  return maps(d['items']);
});

final recentOpsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.watch(opsProvider.select((_) => 0)); // refreshed together
  final d = map(await ref.watch(apiProvider).get('/partners/operations', query: {'limit': 5}));
  return maps(d['items']);
});

Color statusColor(String s) => switch (s) {
      'approved' || 'paid' => Fy.success,
      'pending_review' || 'requested' => Fy.warning,
      'approved_payout' => Fy.info,
      'rejected' => Fy.danger,
      _ => Colors.grey,
    };

class OperationsTab extends ConsumerWidget {
  const OperationsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(opsProvider);
    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TabHeader(ref.tr('operations')),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: TextField(
            textInputAction: TextInputAction.search,
            onSubmitted: (q) => ref.read(opsQuery.notifier).state = q,
            onChanged: (q) {
              if (q.isEmpty) ref.read(opsQuery.notifier).state = '';
            },
            decoration: InputDecoration(hintText: ref.tr('searchOps'), prefixIcon: const Icon(Icons.search)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: PillRow(
            items: {
              'all': ref.tr('all'),
              'pending_review': ref.tr('st_pending_review'),
              'approved': ref.tr('st_approved'),
              'rejected': ref.tr('st_rejected'),
              'refunded': ref.tr('st_refunded'),
            },
            value: ref.watch(opsStatus),
            onChanged: (x) => ref.read(opsStatus.notifier).state = x,
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: PillRow(
            items: {'all': ref.tr('all'), 'mobile': ref.tr('mobile'), 'desktop': ref.tr('desktop')},
            value: ref.watch(opsProduct),
            onChanged: (x) => ref.read(opsProduct.notifier).state = x,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: FyonaRefresh(
            color: Fy.primary,
            onRefresh: () async => ref.invalidate(opsProvider),
            child: v.when(
              skipLoadingOnRefresh: true,
              loading: () => ListView(children: const [Loading()]),
              error: (e, _) => ListView(children: [ErrorView('$e', onRetry: () => ref.invalidate(opsProvider), retryLabel: ref.tr('retry'))]),
              data: (items) => items.isEmpty
                  ? ListView(children: [Empty(ref.tr('noOps'), icon: HugeIcons.strokeRoundedInvoice01)])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 110),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => OpTile(o: items[i]),
                    ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// One marketing operation (list row).
class OpTile extends ConsumerWidget {
  const OpTile({super.key, required this.o});
  final Map<String, dynamic> o;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    final st = str(o['status']);
    final cur = str(o['currency']);
    final c = statusColor(st);
    // A team member's operation that paid this marketer (the leader) a share.
    final team = str(o['kind']) == 'team';
    return Box(
      padding: const EdgeInsets.all(14),
      onTap: () => showOperation(context, ref, o),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: c.withValues(alpha: .13), borderRadius: BorderRadius.circular(14)),
          child: Center(
            child: Ic(
              team ? HugeIcons.strokeRoundedUserGroup : switch (st) {
                'approved' => HugeIcons.strokeRoundedCheckmarkCircle02,
                'rejected' || 'refunded' => HugeIcons.strokeRoundedCancelCircle,
                _ => HugeIcons.strokeRoundedHourglass,
              },
              color: c,
              size: 22,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(team ? ref.tr('teamOpTitle', {'name': str(o['member_name'], '—')}) : str(o['customer_name'], ref.tr('customer')),
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
              ),
              Text(fmtMoneyF(num0(o['commission']), cur), style: TextStyle(fontWeight: FontWeight.w900, color: st == 'approved' ? Fy.success : p.text)),
            ]),
            const SizedBox(height: 2),
            Row(children: [
              Text(str(o['ref_no']), textDirection: TextDirection.ltr, style: TextStyle(color: p.text3, fontSize: 12, fontWeight: FontWeight.w700)),
              const SizedBox(width: 6),
              Flexible(
                child: Text('· ${ref.tr('plan_${o['plan']}')} · ${ref.tr(str(o['product']) == 'desktop' ? 'desktop' : 'mobile')}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.text2, fontSize: 12)),
              ),
              const SizedBox(width: 6),
              Chip2(ref.tr('st_$st'), color: c),
            ]),
          ]),
        ),
      ]),
    );
  }
}

void showOperation(BuildContext context, WidgetRef ref, Map<String, dynamic> o) {
  final lang = ref.read(localeProvider);
  final st = str(o['status']);
  final cur = str(o['currency']);
  final team = str(o['kind']) == 'team';
  final cut = str(o['team_cut']);
  sheet(context, title: ref.tr(team ? 'teamOpDetails' : 'opDetails'), builder: (c) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: Chip2(ref.tr('st_$st'), color: statusColor(st))),
      const SizedBox(height: 10),
      Box(
        child: Column(children: [
          Row(children: [
            Expanded(child: KV(ref.tr('opId'), str(o['ref_no']), ltr: true, strong: true)),
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: str(o['ref_no'])));
                toast(c, ref.tr('copied'));
              },
            ),
          ]),
          if (team) KV(ref.tr('teamMember'), str(o['member_name'], '—'), strong: true),
          KV(ref.tr('customer'), str(o['customer_name'], '—')),
          if (str(o['customer_phone']).isNotEmpty) KV(ref.tr('phone'), str(o['customer_phone']), ltr: true),
          KV(ref.tr('product'), ref.tr(str(o['product']) == 'desktop' ? 'desktop' : 'mobile')),
          KV(ref.tr('plan'), ref.tr('plan_${o['plan']}')),
          if (str(o['period']).isNotEmpty) KV(ref.tr('period'), ref.tr(str(o['period']))),
          KV(ref.tr('payMethod'), ref.tr('src_${o['source']}')),
          KV(ref.tr('amountPaid'), o['amount'] == null ? '—' : fmtMoneyF(num0(o['amount']), cur)),
          KV(ref.tr('rate'), '${str(o['rate_percent'])}%'),
          if (team) ...[
            KV(ref.tr('teamMemberCommission'), fmtMoneyF(num0(o['gross_commission']), cur)),
            KV(ref.tr('teamYourPercent'), '${str(o['team_percent'])}%'),
            KV(ref.tr('teamYourCommission'), fmtMoneyF(num0(o['commission']), cur), strong: true, color: st == 'approved' ? Fy.success : null),
          ] else if (cut.isNotEmpty) ...[
            KV(ref.tr('commission'), fmtMoneyF(num0(o['gross_commission']), cur)),
            KV(ref.tr('teamLeaderShare'), '− ${fmtMoneyF(num0(cut), cur)} (${str(o['team_percent'])}%)'),
            KV(ref.tr('teamNet'), fmtMoneyF(num0(o['commission']), cur), strong: true, color: st == 'approved' ? Fy.success : null),
          ] else
            KV(ref.tr('commission'), fmtMoneyF(num0(o['commission']), cur), strong: true, color: st == 'approved' ? Fy.success : null),
          KV(ref.tr('date'), fmtDateTime(date(o['created_at']), lang)),
          if (o['decided_at'] != null) KV(ref.tr('decidedAt'), fmtDateTime(date(o['decided_at']), lang)),
          if (str(o['reject_reason']).isNotEmpty) KV(ref.tr('reason'), str(o['reject_reason']), color: Fy.danger),
        ]),
      ),
    ]);
  });
}
