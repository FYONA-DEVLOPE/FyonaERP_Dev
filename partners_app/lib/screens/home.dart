import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/currencies.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/settings_state.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/balance_cards.dart';
import '../widgets/bank.dart';
import '../widgets/earnings.dart';
import '../widgets/switchers.dart';
import '../widgets/ui.dart';
import 'accounts.dart';
import 'centre.dart';
import 'leads.dart';
import 'location.dart';
import 'operations.dart';
import 'payouts.dart';
import 'shell.dart';
import 'training.dart';

class HomeTab extends ConsumerStatefulWidget {
  const HomeTab({super.key});
  @override
  ConsumerState<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends ConsumerState<HomeTab> {
  bool _switching = false;

  Future<void> _display(String c) async {
    setState(() => _switching = true);
    try {
      await ref.read(apiProvider).put('/partners/me/display-currency', {'currency': c});
      await ref.read(sessionProvider.notifier).reload();
    } on ApiError catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(sessionProvider);
    final me = s.me;
    final ar = ref.watch(localeProvider) != 'en';
    final dark = ref.watch(darkProvider);
    final bal = map(me['balances']);
    final bank = map(s.partner['bank']);
    final curs = maps(bal['currencies']);
    final have = [for (final c in curs) str(c['currency'])];
    // One card per currency of his bank (new ones join with their money).
    final cards = [
      for (final c in curs.isEmpty ? [<String, dynamic>{'currency': 'USD'}] : curs)
        BalanceCardData(
          bank: bank,
          bankLabel: bank.isEmpty ? ref.tr('myBank') : bankTitle(bank, ar),
          currency: str(c['currency']),
          currencyName: currencyName(str(c['currency']), ar),
          available: num0(c['available']),
          pending: num0(c['pending']),
        ),
    ];
    final code = str(s.partner['code']);
    return SafeArea(
      bottom: false,
      child: FyonaRefresh(
        color: Fy.primary,
        onRefresh: () async {
          ref.invalidate(opsProvider);
          await ref.read(sessionProvider.notifier).reload();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 110),
          children: [
            TabHeader(ref.tr('appName'), lead: me['tutorials'] == true ? const TrainingButton(key: ValueKey('home-training')) : null, actions: [
              Builder(
                builder: (bc) => RoundIcon(dark ? HugeIcons.strokeRoundedSun03 : HugeIcons.strokeRoundedMoon02,
                    key: const ValueKey('home-theme'), tooltip: ref.tr(dark ? 'light' : 'dark'), onTap: () {
                  final box = bc.findRenderObject() as RenderBox?;
                  SwitchFxHost.of(context)?.toggleTheme(box?.localToGlobal(box.size.center(Offset.zero)));
                }),
              ),
            ]),
            if (s.offline)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Text(ref.tr('offline'), style: const TextStyle(color: Fy.warning, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ),
            const SizedBox(height: 8),
            BalanceCards(cards: cards, pendingLabel: ref.tr('pending'), debtLabel: ref.tr('debt')),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: EarningsPanel(
                display: map(bal['display']),
                currencies: have,
                ar: ar,
                busy: _switching,
                onCurrency: _display,
                labels: (
                  title: ref.tr('earningsTitle'),
                  net: ref.tr('netProfit'),
                  paid: ref.tr('paid'),
                  pending: ref.tr('pending'),
                  available: ref.tr('available'),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                Expanded(
                  child: QuickAction(
                    key: const ValueKey('qa-request'),
                    icon: HugeIcons.strokeRoundedMoneySend02,
                    label: ref.tr('requestPayout'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutRequestScreen())),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: QuickAction(
                    key: const ValueKey('qa-payouts'),
                    icon: HugeIcons.strokeRoundedTransactionHistory,
                    label: ref.tr('payouts'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutsScreen())),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: QuickAction(
                    key: const ValueKey('qa-bank'),
                    icon: HugeIcons.strokeRoundedBank,
                    label: ref.tr('myBank'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountsScreen())),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            // Owner 21-12b: merchants the administration sends him.
            // Owner 24-12c: what the administration publishes to every marketer.
            const Padding(padding: EdgeInsets.symmetric(horizontal: 18), child: CentreButton()),
            const SizedBox(height: 10),
            const Padding(padding: EdgeInsets.symmetric(horizontal: 18), child: LeadsButton()),
            if (map(me['location']).isEmpty) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Box(
                  key: const ValueKey('home-set-location'),
                  color: Fy.warning.withValues(alpha: .1),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LocationScreen())),
                  padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                  child: Row(children: [
                    const Ic(HugeIcons.strokeRoundedLocation05, color: Fy.warning, size: 24),
                    const SizedBox(width: 12),
                    Expanded(child: Text(ref.tr('geoSetNow'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, height: 1.5))),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: _CodeCard(code: code)),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                Expanded(child: Text(ref.tr('recent'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
                TextButton(onPressed: () => ref.read(tabProvider.notifier).state = 1, child: Text(ref.tr('seeAll'))),
              ]),
            ),
            const _Recent(),
          ],
        ),
      ),
    );
  }
}

class _CodeCard extends ConsumerWidget {
  const _CodeCard({required this.code});
  final String code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.fy;
    return Box(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Fy.primaryLight, Fy.primaryDark]),
            boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .35), blurRadius: 12, offset: const Offset(0, 5))],
          ),
          child: const Center(child: Ic(HugeIcons.strokeRoundedMegaphone01, color: Colors.white, size: 24)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(ref.tr('yourCode'), style: TextStyle(color: p.text2, fontSize: 12.5, fontWeight: FontWeight.w700)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(code, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, letterSpacing: 3, color: Fy.primary)),
            ),
            Text(ref.tr('codeHint'), style: TextStyle(color: p.text3, fontSize: 11)),
          ]),
        ),
        IconButton(
          tooltip: ref.tr('copy'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            HapticFeedback.mediumImpact();
            toast(context, ref.tr('copied'));
          },
          icon: Ic(HugeIcons.strokeRoundedCopy01, color: p.text),
        ),
        IconButton(
          tooltip: ref.tr('share'),
          onPressed: () => Share.share(ref.tr('shareText', {'code': code})),
          icon: Ic(HugeIcons.strokeRoundedShare08, color: p.text),
        ),
      ]),
    );
  }
}

class _Recent extends ConsumerWidget {
  const _Recent();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(recentOpsProvider);
    return v.when(
      skipLoadingOnRefresh: true,
      loading: () => const Loading(),
      error: (e, _) => ErrorView('$e', onRetry: () => ref.invalidate(recentOpsProvider), retryLabel: ref.tr('retry')),
      data: (items) => items.isEmpty
          ? Empty(ref.tr('nothingYet'), icon: HugeIcons.strokeRoundedMegaphone01)
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(children: [
                for (final o in items) Padding(padding: const EdgeInsets.only(bottom: 10), child: OpTile(o: o)),
              ]),
            ),
    );
  }
}
