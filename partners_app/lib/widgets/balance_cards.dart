import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/format.dart';
import '../core/theme.dart';
import 'ui.dart';

/// One balance card: a USD total and its currencies.
class BalanceCardData {
  const BalanceCardData({required this.title, required this.usd, required this.lines, required this.icon, this.note});
  final String title;
  final double usd;
  final List<(String, double)> lines; // currency, amount
  final HIcon icon;
  final String? note;
}

/// The FYONA home cards (owner's reference): the card in front is bordeaux,
/// the ones waiting at the sides are graphite, tilted and lower; while a
/// card slides its colour blends with the movement.
class BalanceCards extends StatefulWidget {
  const BalanceCards({super.key, required this.cards});
  final List<BalanceCardData> cards;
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
                        ? null
                        : () => _c.animateToPage(i, duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic),
                    child: _Card(data: cards[i], focus: focus),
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
  const _Card({required this.data, required this.focus});
  final BalanceCardData data;
  final double focus;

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
          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: Colors.white.withAlpha(26), borderRadius: BorderRadius.circular(9), border: Border.all(color: Colors.white.withAlpha(40))),
                child: Center(child: Ic(data.icon, size: 16, color: Colors.white)),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(data.title, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5)),
              ),
            ]),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(fmtUsd(data.usd), maxLines: 1,
                  style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, height: 1)),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(25),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white.withAlpha(40), width: .5),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  data.lines.isEmpty ? (data.note ?? 'USD') : data.lines.map((l) => fmtMoney(l.$2, l.$1)).join('  ·  '),
                  maxLines: 1,
                  style: TextStyle(color: Colors.white.withAlpha(225), fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Small icon for the home quick actions (same as FYONA's).
class QuickAction extends StatelessWidget {
  const QuickAction({super.key, required this.icon, required this.label, required this.onTap, this.highlight = false});
  final HIcon icon;
  final String label;
  final VoidCallback onTap;
  final bool highlight;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Box(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      color: highlight ? Fy.primary.withValues(alpha: p.dark ? .22 : .1) : null,
      child: Column(children: [
        Ic(icon, size: 30, color: highlight ? Fy.primary : p.text),
        const SizedBox(height: 8),
        Text(label, textAlign: TextAlign.center, maxLines: 2,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: highlight ? Fy.primary : p.text, height: 1.3)),
      ]),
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
