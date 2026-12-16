import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/format.dart';
import '../core/theme.dart';
import 'bank.dart';
import 'ui.dart';

/// One card = one currency inside the marketer's bank (owner 16-12b):
/// the bank's logo and name, the currency, its available balance.
class BalanceCardData {
  const BalanceCardData({required this.bank, required this.bankLabel, required this.currency, required this.currencyName,
      required this.available, this.pending = 0, this.add = false, this.addLabel = ''});
  final String bank, bankLabel, currency, currencyName;
  final double available, pending;
  final bool add; // the last card: «+ إضافة عملة»
  final String addLabel;
}

/// The FYONA home cards (owner's reference): the card in front is bordeaux,
/// the ones waiting at the sides are graphite, tilted and lower; while a
/// card slides its colour blends with the movement.
class BalanceCards extends StatefulWidget {
  const BalanceCards({super.key, required this.cards, this.onAdd, this.pendingLabel = ''});
  final List<BalanceCardData> cards;
  final VoidCallback? onAdd;
  final String pendingLabel;
  @override
  State<BalanceCards> createState() => _BalanceCardsState();
}

class _BalanceCardsState extends State<BalanceCards> {
  late final PageController _c = PageController(viewportFraction: .62)..addListener(_onScroll);
  double _page = 0;
  int _active = 0;

  void _onScroll() {
    if (!_c.hasClients) return;
    setState(() => _page = _c.page ?? 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cards = widget.cards;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        height: 178,
        child: PageView.builder(
          controller: _c,
          clipBehavior: Clip.none,
          itemCount: cards.length,
          onPageChanged: (i) {
            HapticFeedback.lightImpact();
            setState(() => _active = i);
          },
          itemBuilder: (context, i) {
            final rel = i - _page;
            final dist = rel.abs().clamp(0.0, 2.0);
            final t = (dist / 1.5).clamp(0.0, 1.0);
            final side = rel.clamp(-1.0, 1.0);
            final focus = 1.0 - Curves.easeInOut.transform(dist.clamp(0.0, 1.0));
            final scale = 1.0 - t * .2;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Opacity(
                opacity: 1.0 - t * .22,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.001)
                    ..translateByDouble(0, 7 * (1 - focus), 0, 1)
                    ..rotateY(side * -0.12)
                    ..rotateZ(side * 0.03)
                    ..scaleByDouble(scale, scale, 1, 1),
                  child: GestureDetector(
                    onTap: i == _active
                        ? (cards[i].add ? widget.onAdd : null)
                        : () => _c.animateToPage(i, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic),
                    child: cards[i].add ? _AddCard(label: cards[i].addLabel, focus: focus) : _Card(data: cards[i], focus: focus, pendingLabel: widget.pendingLabel),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < cards.length; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOut,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == _active ? 26 : 8,
            height: 8,
            decoration: BoxDecoration(
              color: i == _active ? Fy.primary : context.fy.text3.withValues(alpha: .45),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
      ]),
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.data, required this.focus, required this.pendingLabel});
  final BalanceCardData data;
  final double focus;
  final String pendingLabel;

  Widget _dc(double s, double a) => Container(
        width: s,
        height: s,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withAlpha(a.toInt())),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: const Alignment(-1, -1),
          end: const Alignment(.4, .6),
          colors: [Colors.white.withValues(alpha: .13 * focus), Colors.white.withValues(alpha: 0)],
        ),
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(-1, -1),
          end: const Alignment(1.5, 1.5),
          colors: [for (var c = 0; c < 3; c++) Color.lerp(Fy.graphite[c], Fy.red[c], focus)!],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Color.lerp(Colors.black.withAlpha(46), Fy.primary.withAlpha(96), focus)!,
            blurRadius: 14 + 14 * focus,
            offset: Offset(0, 6 + 6 * focus),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(top: -20, right: -12, child: _dc(60, 12)),
          Positioned(bottom: -20, left: -8, child: _dc(68, 8)),
          Positioned(top: 30, left: -24, child: _dc(48, 6)),
          Positioned.fill(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Image.asset(bankLogo(data.bank), width: 32, height: 32, fit: BoxFit.cover),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(data.bankLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(30),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: Colors.white.withAlpha(50), width: .6),
                ),
                child: Text(curLabel(data.currency), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
            ]),
            const Spacer(),
            Text(data.currencyName, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withAlpha(200), fontSize: 12, fontWeight: FontWeight.w600)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(fmtMoney(data.available, data.currency), maxLines: 1, textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900, height: 1.25)),
            ),
            if (data.pending > 0)
              Row(children: [
                Text('$pendingLabel: ', style: TextStyle(color: Colors.white.withAlpha(190), fontSize: 11, fontWeight: FontWeight.w600)),
                Flexible(
                  child: Text(fmtMoney(data.pending, data.currency), maxLines: 1, overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(color: Colors.white.withAlpha(225), fontSize: 11, fontWeight: FontWeight.w800)),
                ),
              ]),
          ])),
        ]),
      ),
    );
  }
}

/// The last card: add a currency to the bank.
class _AddCard extends StatelessWidget {
  const _AddCard({required this.label, required this.focus});
  final String label;
  final double focus;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Container(
      decoration: BoxDecoration(
        color: Color.lerp(p.surface, Fy.primary.withValues(alpha: .12), focus),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Fy.primary.withValues(alpha: .35 + .4 * focus), width: 1.4),
      ),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 46,
          height: 46,
          decoration: const BoxDecoration(shape: BoxShape.circle, color: Fy.primary),
          child: const Icon(Icons.add, color: Colors.white, size: 28),
        ),
        const SizedBox(height: 10),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w800, color: Fy.primary)),
      ]),
    );
  }
}

/// Home quick action: every one exactly the same size and colour.
class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap});
  final HIcon icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return SizedBox(
      height: 96,
      child: Box(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: Fy.primary.withValues(alpha: p.dark ? .2 : .09), borderRadius: BorderRadius.circular(12)),
            child: Center(child: Ic(icon, size: 22, color: Fy.primary)),
          ),
          const SizedBox(height: 8),
          Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: p.text)),
        ]),
      ),
    );
  }
}

// Keeps HugeIcons import used for callers that pass icons through this file.
const kCardIcons = (
  available: HugeIcons.strokeRoundedWallet02,
  pending: HugeIcons.strokeRoundedHourglass,
  earned: HugeIcons.strokeRoundedChartIncrease,
  paid: HugeIcons.strokeRoundedMoneySend02,
);
