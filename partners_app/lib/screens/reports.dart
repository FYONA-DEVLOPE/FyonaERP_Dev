import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';
import 'operations.dart';
import 'shell.dart';

/// Period of the report: today, this week, this month or two chosen dates.
class Period {
  const Period(this.key, this.from, this.to);
  final String key;
  final DateTime from, to;
}

Period periodFor(String key) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return switch (key) {
    'week' => Period(key, today.subtract(Duration(days: (today.weekday + 1) % 7)), today), // week starts Saturday
    'month' => Period(key, DateTime(now.year, now.month, 1), today),
    _ => Period('today', today, today),
  };
}

final reportPeriod = StateProvider<Period>((_) => periodFor('today'));
final reportStatus = StateProvider<String>((_) => 'all');

final reportProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final p = ref.watch(reportPeriod);
  final st = ref.watch(reportStatus);
  return map(await ref.watch(apiProvider).get('/partners/report', query: {
    'from': isoDay(p.from),
    'to': isoDay(p.to),
    if (st != 'all') 'status': st,
  }));
});

class ReportsTab extends ConsumerWidget {
  const ReportsTab({super.key});

  Future<void> _pickRange(BuildContext context, WidgetRef ref) async {
    final cur = ref.read(reportPeriod);
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: cur.from, end: cur.to),
      builder: (c, child) => Theme(
        data: Theme.of(c).copyWith(colorScheme: Theme.of(c).colorScheme.copyWith(primary: Fy.primary)),
        child: child!,
      ),
    );
    if (r != null) ref.read(reportPeriod.notifier).state = Period('range', r.start, r.end);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final period = ref.watch(reportPeriod);
    final v = ref.watch(reportProvider);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: Fy.primary,
        onRefresh: () async => ref.invalidate(reportProvider),
        child: ListView(padding: const EdgeInsets.only(bottom: 110), children: [
          TabHeader(ref.tr('reports')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: PillRow(
              items: {'today': ref.tr('today'), 'week': ref.tr('thisWeek'), 'month': ref.tr('thisMonth'), 'range': ref.tr('between')},
              value: period.key,
              onChanged: (k) => k == 'range' ? _pickRange(context, ref) : ref.read(reportPeriod.notifier).state = periodFor(k),
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: PillRow(
              items: {
                'all': ref.tr('all'),
                'approved': ref.tr('st_approved'),
                'pending_review': ref.tr('st_pending_review'),
                'rejected': ref.tr('st_rejected'),
                'refunded': ref.tr('st_refunded'),
              },
              value: ref.watch(reportStatus),
              onChanged: (k) => ref.read(reportStatus.notifier).state = k,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 4),
            child: Row(children: [
              Ic(HugeIcons.strokeRoundedCalendar03, size: 18, color: context.fy.text2),
              const SizedBox(width: 6),
              Text('${ref.tr('from')} ${fmtDate(period.from, lang)}  ${ref.tr('to')} ${fmtDate(period.to, lang)}',
                  style: TextStyle(color: context.fy.text2, fontWeight: FontWeight.w700)),
            ]),
          ),
          v.when(
            skipLoadingOnRefresh: true,
            loading: () => const Loading(),
            error: (e, _) => ErrorView('$e', onRetry: () => ref.invalidate(reportProvider), retryLabel: ref.tr('retry')),
            data: (r) {
              final totals = map(r['totals']);
              final items = maps(r['items']);
              if (items.isEmpty) return Empty(ref.tr('noData'), icon: HugeIcons.strokeRoundedChartHistogram);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SizedBox(height: 6),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.55,
                    children: [
                      for (final st in ['approved', 'pending_review', 'rejected', 'refunded'])
                        if (totals.containsKey(st)) _TotalCard(status: st, t: map(totals[st])),
                    ],
                  ),
                  const SizedBox(height: 14),
                  for (final o in items.reversed) Padding(padding: const EdgeInsets.only(bottom: 10), child: OpTile(o: o)),
                ]),
              );
            },
          ),
        ]),
      ),
    );
  }
}

class _TotalCard extends ConsumerWidget {
  const _TotalCard({required this.status, required this.t});
  final String status;
  final Map<String, dynamic> t;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = statusColor(status);
    final amounts = maps(t['by_currency']);
    return Box(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(child: Text(ref.tr('st_$status'), style: const TextStyle(fontWeight: FontWeight.w800))),
          Text('${t['count']}', style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 18)),
        ]),
        const Spacer(),
        for (final a in amounts.take(2))
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(fmtMoney(num0(a['amount']), str(a['currency'])), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          ),
        if (amounts.isEmpty) Text('—', style: TextStyle(color: context.fy.text3)),
      ]),
    );
  }
}
