import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/ui.dart';
import 'operations.dart';
import 'shell.dart';

final custProduct = StateProvider<String>((_) => 'mobile');

final customersProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final d = map(await ref.watch(apiProvider).get('/partners/customers', query: {'product': ref.watch(custProduct)}));
  return maps(d['items']);
});

class CustomersTab extends ConsumerWidget {
  const CustomersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(customersProvider);
    final lang = ref.watch(localeProvider);
    return SafeArea(
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TabHeader(ref.tr('customers')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: SegmentedButton<String>(
            style: SegmentedButton.styleFrom(selectedBackgroundColor: Fy.primary, selectedForegroundColor: Colors.white),
            segments: [
              ButtonSegment(value: 'mobile', label: Text(ref.tr('mobileCustomers')), icon: const Icon(Icons.phone_iphone)),
              ButtonSegment(value: 'desktop', label: Text(ref.tr('desktopCustomers')), icon: const Icon(Icons.computer)),
            ],
            selected: {ref.watch(custProduct)},
            onSelectionChanged: (s) => ref.read(custProduct.notifier).state = s.first,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: FyonaRefresh(
            color: Fy.primary,
            onRefresh: () async => ref.invalidate(customersProvider),
            child: v.when(
              skipLoadingOnRefresh: true,
              loading: () => ListView(children: const [Loading()]),
              error: (e, _) => ListView(children: [ErrorView('$e', onRetry: () => ref.invalidate(customersProvider), retryLabel: ref.tr('retry'))]),
              data: (items) => items.isEmpty
                  ? ListView(children: [Empty(ref.tr('noCustomers'), icon: HugeIcons.strokeRoundedUserGroup)])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 110),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final c = items[i];
                        final st = str(c['last_status']);
                        final comm = maps(c['commission']).map((x) => fmtMoneyF(num0(x['amount']), str(x['currency']))).join(' + ');
                        return Box(
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: Fy.primary.withValues(alpha: .14),
                              child: Text(str(c['name'], '?').characters.first, style: const TextStyle(color: Fy.primary, fontWeight: FontWeight.w900)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(str(c['name'], '—'), style: const TextStyle(fontWeight: FontWeight.w800)),
                                if (str(c['phone']).isNotEmpty)
                                  Text(str(c['phone']), textDirection: TextDirection.ltr, style: TextStyle(color: context.fy.text2, fontSize: 12)),
                                Text('${ref.tr('plan_${c['last_plan']}')} · ${ref.tr('opsCount', {'n': '${c['operations']}'})} · ${fmtDate(date(c['last_at']), lang)}',
                                    style: TextStyle(color: context.fy.text2, fontSize: 12)),
                              ]),
                            ),
                            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Chip2(ref.tr('st_$st'), color: statusColor(st)),
                              if (comm.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(comm, style: const TextStyle(color: Fy.success, fontWeight: FontWeight.w800, fontSize: 12.5)),
                              ],
                            ]),
                          ]),
                        );
                      },
                    ),
            ),
          ),
        ),
      ]),
    );
  }
}
