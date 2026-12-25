import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/report_pdf.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/ui.dart';
import 'operations.dart';
import 'shell.dart';

/// Period of the report: today, this week, this month or two chosen dates.
class Period {
  const Period(this.key, this.from, this.to);
  final String key;
  final DateTime from, to;
}

Period periodFor(String key, [DateTime? at]) {
  final now = at ?? DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  return switch (key) {
    'month' => Period(key, DateTime(now.year, now.month, 1), DateTime(now.year, now.month + 1, 0)),
    _ => Period('day', day, day),
  };
}

String periodLabel(Period p, String lang) => switch (p.key) {
      'day' => fmtDate(p.from, lang),
      'month' => DateFormat('MMMM y', lang == 'en' ? 'en' : 'ar').format(p.from),
      _ => '${fmtDate(p.from, lang)} — ${fmtDate(p.to, lang)}',
    };

final reportPeriod = StateProvider<Period>((_) => periodFor('month'));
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

  Future<void> _pickDay(BuildContext context, WidgetRef ref) async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime.now(),
      initialDate: ref.read(reportPeriod).from,
      builder: (c, child) => Theme(data: Theme.of(c).copyWith(colorScheme: Theme.of(c).colorScheme.copyWith(primary: Fy.primary)), child: child!),
    );
    if (d != null) ref.read(reportPeriod.notifier).state = periodFor('day', d);
  }

  Future<void> _pickMonth(BuildContext context, WidgetRef ref) async {
    final lang = ref.read(localeProvider);
    final now = DateTime.now();
    final months = [for (var i = 0; i < 24; i++) DateTime(now.year, now.month - i, 1)];
    final m = await sheet<DateTime>(context, title: ref.tr('chooseMonth'), builder: (c) => SizedBox(
          height: MediaQuery.sizeOf(c).height * .5,
          child: ListView(children: [
            for (final d in months)
              ListTile(
                title: Text(DateFormat('MMMM y', lang == 'en' ? 'en' : 'ar').format(d), style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(c).pop(d),
              ),
          ]),
        ));
    if (m != null) ref.read(reportPeriod.notifier).state = periodFor('month', m);
  }

  Future<void> _pdf(BuildContext context, WidgetRef ref) async {
    final lang = ref.read(localeProvider);
    final period = ref.read(reportPeriod);
    final status = ref.read(reportStatus);
    final r = ref.read(reportProvider).valueOrNull;
    if (r == null) return;
    try {
      final bytes = await buildReportPdf(lang: lang, report: r, periodText: periodLabel(period, lang), statusKey: status);
      await Printing.sharePdf(bytes: bytes, filename: 'FYONA-Partners-${isoDay(period.from)}_${isoDay(period.to)}.pdf');
    } catch (e) {
      if (context.mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final period = ref.watch(reportPeriod);
    final v = ref.watch(reportProvider);
    return SafeArea(
      bottom: false,
      child: FyonaRefresh(
        color: Fy.primary,
        onRefresh: () async => ref.invalidate(reportProvider),
        child: ListView(padding: const EdgeInsets.only(bottom: 110), children: [
          TabHeader(ref.tr('reports')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: PillRow(
              items: {'day': ref.tr('aDay'), 'month': ref.tr('aMonth'), 'range': ref.tr('between')},
              value: period.key,
              onChanged: (k) => switch (k) {
                'range' => _pickRange(context, ref),
                'day' => _pickDay(context, ref),
                _ => _pickMonth(context, ref),
              },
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
              Expanded(
                child: Text(periodLabel(period, lang), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.fy.text2, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
            child: Btn(ref.tr('pdfExport'),
                key: const ValueKey('report-pdf'),
                icon: HugeIcons.strokeRoundedPdf02,
                onPressed: v.hasValue ? () => _pdf(context, ref) : null),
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
            child: Text(fmtMoneyF(num0(a['amount']), str(a['currency'])), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          ),
        if (amounts.isEmpty) Text('—', style: TextStyle(color: context.fy.text3)),
      ]),
    );
  }
}
