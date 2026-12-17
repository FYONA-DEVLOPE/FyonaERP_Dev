import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/api.dart';
import '../core/currencies.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../widgets/fyona_refresh.dart';
import '../widgets/bank.dart';
import '../widgets/ui.dart';
import 'payouts.dart';

/// {bank, currencies, agreement_expires_on, balances}
final accountsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  return map(await ref.watch(apiProvider).get('/partners/accounts'));
});

/// Owner 17-12: «بنكي» — colourful, moving, exact. His one bank (typed by the
/// administration), every currency in it with its flag and share, how near he
/// is to a payout, his rates and his agreement's end. Currencies are never
/// added by hand: each joins with its first commission.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(accountsProvider);
    final ar = ref.watch(localeProvider) != 'en';
    final me = ref.watch(sessionProvider).me;
    return Scaffold(
      appBar: AppBar(title: Text(ref.tr('myBank'))),
      body: v.when(
        skipLoadingOnRefresh: true,
        loading: () => const Loading(),
        error: (e, _) => ErrorView('$e', onRetry: () => ref.invalidate(accountsProvider), retryLabel: ref.tr('retry')),
        data: (d) {
          final bank = map(d['bank']);
          final bal = map(d['balances']).isEmpty ? map(me['balances']) : map(d['balances']);
          final curs = maps(bal['currencies']);
          final usd = map(bal['usd']);
          final rates = map(me['rates']);
          final min = num0(bal['min_payout_usd']);
          final availUsd = num0(usd['available']);
          final display = map(bal['display']);
          final shares = <String, double>{
            for (final c in curs) str(c['currency']): num0(c['available']) * num0(c['usd_rate']),
          };
          final totalUsd = shares.values.fold<double>(0, (a, b) => a + math.max(0, b));
          return FyonaRefresh(
            color: Fy.primary,
            onRefresh: () async {
              ref.invalidate(accountsProvider);
              await ref.read(sessionProvider.notifier).reload();
            },
            child: ListView(padding: const EdgeInsets.fromLTRB(18, 6, 18, 34), children: [
              _BankHero(
                bank: bank,
                ar: ar,
                total: num0(display['available']) + num0(display['held']),
                totalCur: str(display['currency'], 'USD'),
                label: ref.tr('bankTotal'),
                empty: ref.tr('noBank'),
              ),
              const SizedBox(height: 18),
              _PayoutProgress(
                availUsd: availUsd,
                minUsd: min,
                title: ref.tr('toPayout'),
                ready: ref.tr('payoutReady'),
                left: ref.tr('payoutLeft', {'v': fmtUsd(math.max(0, min - availUsd))}),
                action: ref.tr('requestPayout'),
                onRequest: availUsd >= min && availUsd > 0
                    ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PayoutRequestScreen()))
                    : null,
              ),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(child: Text(ref.tr('currencies'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
                Text('${curs.length}', style: TextStyle(color: context.fy.text3, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 4),
              Text(ref.tr('currenciesAuto'), style: TextStyle(color: context.fy.text3, fontSize: 12)),
              const SizedBox(height: 12),
              if (curs.isNotEmpty && totalUsd > 0) ...[
                _ShareBar(shares: shares, total: totalUsd),
                const SizedBox(height: 12),
              ],
              if (curs.isEmpty) Empty(ref.tr('noCurrencies'), icon: HugeIcons.strokeRoundedMoney03),
              for (var i = 0; i < curs.length; i++)
                _Stagger(
                  i: i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CurrencyTile(
                      c: curs[i],
                      ar: ar,
                      share: totalUsd > 0 ? (shares[str(curs[i]['currency'])] ?? 0) / totalUsd : 0,
                      color: _palette[i % _palette.length],
                      labels: (pending: ref.tr('pending'), earned: ref.tr('earnedLbl'), paid: ref.tr('paid')),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: _InfoTile(
                    icon: HugeIcons.strokeRoundedSmartPhone01,
                    color: const Color(0xFF7C3AED),
                    value: '${str(rates['mobile'], '—')}%',
                    label: ref.tr('rateMobile'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _InfoTile(
                    icon: HugeIcons.strokeRoundedComputer,
                    color: const Color(0xFF0891B2),
                    value: '${str(rates['desktop'], '—')}%',
                    label: ref.tr('rateDesktop'),
                  ),
                ),
              ]),
              if (str(d['agreement_expires_on']).isNotEmpty) ...[
                const SizedBox(height: 10),
                _InfoTile(
                  icon: HugeIcons.strokeRoundedContracts,
                  color: Fy.primary,
                  value: fmtDate(date(d['agreement_expires_on']), ar ? 'ar' : 'en'),
                  label: ref.tr('agreementUntil'),
                ),
              ],
            ]),
          );
        },
      ),
    );
  }
}

const _palette = [Color(0xFFA01530), Color(0xFF2563EB), Color(0xFF16A34A), Color(0xFFD97706), Color(0xFF7C3AED), Color(0xFF0891B2), Color(0xFFDB2777)];

/// Entrance one after the other.
class _Stagger extends StatelessWidget {
  const _Stagger({required this.i, required this.child});
  final int i;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 380 + 90 * math.min(i, 8)),
        curve: Curves.easeOutCubic,
        builder: (_, t, c) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 18 * (1 - t)), child: c)),
        child: child,
      );
}

/// The bank as a real card: logo, name, number, holder, a light that passes;
/// it tilts under the finger.
class _BankHero extends StatefulWidget {
  const _BankHero({required this.bank, required this.ar, required this.total, required this.totalCur, required this.label, required this.empty});
  final Map<String, dynamic> bank;
  final bool ar;
  final double total;
  final String totalCur, label, empty;
  @override
  State<_BankHero> createState() => _BankHeroState();
}

class _BankHeroState extends State<_BankHero> with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..repeat();
  Offset _tilt = Offset.zero;

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bank = widget.bank;
    final no = str(bank['account_no']);
    return GestureDetector(
      onPanUpdate: (d) => setState(() => _tilt = Offset((_tilt.dx + d.delta.dx / 300).clamp(-.18, .18), (_tilt.dy + d.delta.dy / 300).clamp(-.18, .18))),
      onPanEnd: (_) => setState(() => _tilt = Offset.zero),
      child: TweenAnimationBuilder<Offset>(
        tween: Tween(end: _tilt),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
        builder: (_, t, child) => Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .0012)
            ..rotateY(t.dx)
            ..rotateX(-t.dy),
          child: child,
        ),
        child: AspectRatio(
          aspectRatio: 1.62,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFFD0254A), Fy.primary, Color(0xFF5E0C1B), Color(0xFF2A0A10)],
                stops: [0, .35, .75, 1],
              ),
              boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .45), blurRadius: 28, offset: const Offset(0, 14))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(children: [
                Positioned(top: -60, left: -40, child: _circle(180, .08)),
                Positioned(bottom: -80, right: -30, child: _circle(220, .06)),
                AnimatedBuilder(
                  animation: _shine,
                  builder: (_, _) => Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(-1.6 + 3.2 * _shine.value, -1),
                            end: Alignment(-.8 + 3.2 * _shine.value, 1),
                            colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .12), Colors.white.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      BankLogo(bank, size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(bank.isEmpty ? widget.empty : bankTitle(bank, widget.ar), maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                          Text('FYONA Partners',
                              style: TextStyle(color: Colors.white.withValues(alpha: .65), fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                        ]),
                      ),
                      Container(
                        width: 38,
                        height: 28,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          gradient: const LinearGradient(colors: [Color(0xFFF6D27A), Color(0xFFC9A042)]),
                        ),
                        child: CustomPaint(painter: _ChipLines()),
                      ),
                    ]),
                    const Spacer(),
                    Text(widget.label, style: TextStyle(color: Colors.white.withValues(alpha: .7), fontSize: 12, fontWeight: FontWeight.w700)),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: widget.total),
                      duration: const Duration(milliseconds: 1100),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, _) => FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(flagOf(widget.totalCur), style: const TextStyle(fontSize: 22)),
                          const SizedBox(width: 8),
                          Text(fmtMoney(v, widget.totalCur), textDirection: TextDirection.ltr,
                              style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(children: [
                      if (no.isNotEmpty)
                        Expanded(
                          child: Text(no.replaceAllMapped(RegExp(r'(.{4})(?=.)'), (m) => '${m[1]} '), textDirection: TextDirection.ltr,
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 2, fontSize: 15)),
                        )
                      else
                        const Spacer(),
                      Flexible(
                        child: Text(str(bank['holder_name']), maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.white.withValues(alpha: .85), fontWeight: FontWeight.w700, fontSize: 12.5)),
                      ),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _circle(double s, double a) =>
      Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: a)));
}

class _ChipLines extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = const Color(0xFF8A6A1F).withValues(alpha: .55)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(s.width / 3, 0), Offset(s.width / 3, s.height), p);
    canvas.drawLine(Offset(2 * s.width / 3, 0), Offset(2 * s.width / 3, s.height), p);
    canvas.drawLine(Offset(0, s.height / 2), Offset(s.width, s.height / 2), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// How far the balance is from the payout limit.
class _PayoutProgress extends StatelessWidget {
  const _PayoutProgress({required this.availUsd, required this.minUsd, required this.title, required this.ready,
      required this.left, required this.action, this.onRequest});
  final double availUsd, minUsd;
  final String title, ready, left, action;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final frac = minUsd <= 0 ? 1.0 : (availUsd / minUsd).clamp(0.0, 1.0);
    final done = frac >= 1 && availUsd > 0;
    final col = done ? Fy.success : Fy.primary;
    return Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: col.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
            child: Center(child: Ic(done ? HugeIcons.strokeRoundedCheckmarkCircle02 : HugeIcons.strokeRoundedTarget02, color: col, size: 21)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
              Text(done ? ready : left, style: TextStyle(color: done ? Fy.success : p.text2, fontSize: 12, fontWeight: FontWeight.w700)),
            ]),
          ),
          Text('${(frac * 100).round()}%', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: col)),
        ]),
        const SizedBox(height: 12),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: frac),
          duration: const Duration(milliseconds: 1200),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => Stack(children: [
            Container(height: 12, decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(99))),
            FractionallySizedBox(
              widthFactor: v,
              child: Container(
                height: 12,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(99),
                  gradient: LinearGradient(colors: done ? const [Color(0xFF34D399), Fy.success] : const [Fy.primaryLight, Fy.primaryDark]),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Text(fmtUsd(availUsd), style: TextStyle(color: p.text2, fontWeight: FontWeight.w800, fontSize: 12)),
          const Spacer(),
          Text(fmtUsd(minUsd), style: TextStyle(color: p.text3, fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
        if (onRequest != null) ...[
          const SizedBox(height: 12),
          Btn(action, icon: HugeIcons.strokeRoundedMoneySend02, onPressed: onRequest),
        ],
      ]),
    );
  }
}

/// One coloured bar split by currency (their value in dollars).
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.shares, required this.total});
  final Map<String, double> shares;
  final double total;
  @override
  Widget build(BuildContext context) {
    final keys = shares.keys.toList();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1000),
      curve: Curves.easeOutCubic,
      builder: (_, t, _) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: 14,
          child: Row(children: [
            for (var i = 0; i < keys.length; i++)
              if ((shares[keys[i]] ?? 0) > 0)
                Flexible(
                  flex: math.max(1, ((shares[keys[i]]! / total) * 1000 * t).round()),
                  child: Container(color: _palette[i % _palette.length]),
                ),
            if (t < 1) Flexible(flex: math.max(1, ((1 - t) * 1000).round()), child: Container(color: context.fy.surface2)),
          ]),
        ),
      ),
    );
  }
}

class _CurrencyTile extends StatelessWidget {
  const _CurrencyTile({required this.c, required this.ar, required this.share, required this.color, required this.labels});
  final Map<String, dynamic> c;
  final bool ar;
  final double share;
  final Color color;
  final ({String pending, String earned, String paid}) labels;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final code = str(c['currency']);
    final avail = num0(c['available']);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: .35)),
        boxShadow: [BoxShadow(color: color.withValues(alpha: p.dark ? .12 : .08), blurRadius: 14, offset: const Offset(0, 6))],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: .12), border: Border.all(color: color.withValues(alpha: .5), width: 1.4)),
            alignment: Alignment.center,
            child: Text(flagOf(code), style: const TextStyle(fontSize: 24, height: 1.15)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(currencyName(code, ar), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: avail),
                duration: const Duration(milliseconds: 1000),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Text(fmtMoney(v, code), textDirection: TextDirection.ltr,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: color)),
              ),
            ]),
          ),
          SizedBox(
            width: 46,
            height: 46,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: share),
              duration: const Duration(milliseconds: 1100),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => Stack(alignment: Alignment.center, children: [
                SizedBox.expand(child: CircularProgressIndicator(value: v, strokeWidth: 5, color: color, backgroundColor: p.surface2, strokeCap: StrokeCap.round)),
                Text('${(v * 100).round()}%', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: p.text2)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          _mini(context, labels.pending, fmtMoney(num0(c['pending']), code), Fy.warning),
          const SizedBox(width: 8),
          _mini(context, labels.paid, fmtMoney(num0(c['paid']), code), Fy.success),
          const SizedBox(width: 8),
          _mini(context, labels.earned, fmtMoney(num0(c['earned']), code), Fy.info),
        ]),
      ]),
    );
  }

  Widget _mini(BuildContext context, String label, String value, Color col) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(color: col.withValues(alpha: .09), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: col, fontSize: 10.5, fontWeight: FontWeight.w800)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(value, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: context.fy.text)),
            ),
          ]),
        ),
      );
}

class _InfoTile extends StatelessWidget {
  const _InfoTile({required this.icon, required this.color, required this.value, required this.label});
  final HIcon icon;
  final Color color;
  final String value, label;
  @override
  Widget build(BuildContext context) => Box(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: color,
              boxShadow: [BoxShadow(color: color.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: Center(child: Ic(icon, size: 20, color: Colors.white)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
              Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.fy.text2, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ]),
          ),
        ]),
      );
}

/// A currency as a flag + its name (used in lists).
class CurFlag extends StatelessWidget {
  const CurFlag(this.code, {super.key, this.ar = true, this.size = 18});
  final String code;
  final bool ar;
  final double size;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(flagOf(code), style: TextStyle(fontSize: size, height: 1.15)),
        const SizedBox(width: 6),
        Text(currencyName(code, ar), style: const TextStyle(fontWeight: FontWeight.w800)),
      ]);
}
