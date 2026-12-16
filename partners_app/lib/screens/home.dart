import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:share_plus/share_plus.dart';

import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/balance_cards.dart';
import '../widgets/ui.dart';
import 'accounts.dart';
import 'operations.dart';
import 'payouts.dart';
import 'shell.dart';

class HomeTab extends ConsumerWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final me = s.me;
    final bal = map(me['balances']);
    final usd = map(bal['usd']);
    final curs = maps(bal['currencies']);
    List<(String, double)> lines(String k) => [
          for (final c in curs)
            if (num0(c[k]).abs() > 0) (str(c['currency']), num0(c[k])),
        ];
    final cards = [
      BalanceCardData(title: ref.tr('available'), usd: num0(usd['available']), lines: lines('available'), icon: kCardIcons.available),
      BalanceCardData(title: ref.tr('pending'), usd: num0(usd['pending']), lines: lines('pending'), icon: kCardIcons.pending),
      BalanceCardData(title: ref.tr('earned'), usd: num0(usd['earned']), lines: lines('earned'), icon: kCardIcons.earned),
      BalanceCardData(title: ref.tr('paid'), usd: num0(usd['paid']), lines: lines('paid'), icon: kCardIcons.paid),
    ];
    final code = str(s.partner['code']);
    final held = num0(usd['held']);
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: Fy.primary,
        onRefresh: () async {
          ref.invalidate(opsProvider);
          await ref.read(sessionProvider.notifier).reload();
        },
        child: ListView(
          padding: const EdgeInsets.only(bottom: 110),
          children: [
            TabHeader(ref.tr('appName')),
            if (s.offline)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                child: Text(ref.tr('offline'), style: const TextStyle(color: Fy.warning, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ),
            const SizedBox(height: 8),
            BalanceCards(cards: cards),
            if (held > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${ref.tr('held')}: ${fmtUsd(held)}', textAlign: TextAlign.center,
                    style: TextStyle(color: context.fy.text2, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            const SizedBox(height: 18),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: _CodeCard(code: code)),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(children: [
                Expanded(
                  child: QuickAction(
                    icon: HugeIcons.strokeRoundedMoneySend02,
                    label: ref.tr('requestPayout'),
                    highlight: true,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutRequestScreen())),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: QuickAction(
                    icon: HugeIcons.strokeRoundedTransactionHistory,
                    label: ref.tr('payouts'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutsScreen())),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: QuickAction(
                    icon: HugeIcons.strokeRoundedBank,
                    label: ref.tr('payoutAccounts'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AccountsScreen())),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              child: Text(
                '${ref.tr('minPayout', {'v': fmtUsd(num0(bal['min_payout_usd']))})} · ${ref.tr('ratesNote')}',
                style: TextStyle(color: context.fy.text3, fontSize: 11.5, height: 1.5),
              ),
            ),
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
