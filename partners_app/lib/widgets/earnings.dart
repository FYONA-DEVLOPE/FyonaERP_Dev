import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/currencies.dart';
import '../core/format.dart';
import '../core/theme.dart';
import 'ui.dart';

/// Owner 16-12b: under the bank cards — net profit, paid out and pending,
/// drawn and written clearly, all in ONE currency the marketer chooses
/// (every currency converted by the administration's exchange rates).
class EarningsPanel extends StatelessWidget {
  const EarningsPanel({
    super.key,
    required this.display,
    required this.ar,
    required this.labels,
    required this.onCurrency,
    this.busy = false,
  });

  /// balances.display: {earned, paid, pending, available, currency}
  final Map<String, dynamic> display;
  final bool ar;
  final ({String title, String net, String paid, String pending, String available}) labels;
  final ValueChanged<String> onCurrency;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final cur = str(display['currency'], 'USD');
    final net = num0(display['earned']);
    final paid = num0(display['paid']);
    final pending = num0(display['pending']);
    // held (asked for, not yet transferred) still belongs to him
    final available = num0(display['available']) + num0(display['held']);
    final whole = paid + available + pending;
    final rows = [
      (labels.paid, paid, Fy.success, HugeIcons.strokeRoundedMoneySend02),
      (labels.available, available, Fy.info, HugeIcons.strokeRoundedWallet02),
      (labels.pending, pending, Fy.warning, HugeIcons.strokeRoundedHourglass),
    ];
    return Box(
      key: const ValueKey('earnings-panel'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(labels.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900))),
          if (busy) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Fy.primary)),
          const SizedBox(width: 6),
          // the ONE currency of the totals
          for (final c in kDisplayCurrencies)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 4),
              child: GestureDetector(
                key: ValueKey('display-$c'),
                onTap: c == cur
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        onCurrency(c);
                      },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: c == cur ? Fy.primary : p.surface2,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(curLabel(c),
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: c == cur ? Colors.white : p.text2)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          // ring: how the net profit splits (paid / available / pending)
          SizedBox(
            width: 128,
            height: 128,
            child: TweenAnimationBuilder<double>(
              key: ValueKey('$cur$net$paid$pending'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (c, t, _) => CustomPaint(
                painter: _Ring(values: [paid, available, pending], colors: [Fy.success, Fy.info, Fy.warning], t: t, track: p.surface2),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(labels.net, textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: p.text2, fontWeight: FontWeight.w700)),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_amount(net * t, cur), textDirection: TextDirection.ltr,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Fy.primary)),
                      ),
                      Text(curLabel(cur), style: TextStyle(fontSize: 10, color: p.text3, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(children: [
              for (final r in rows) ...[
                _Line(label: r.$1, value: _amount(r.$2, cur), cur: curLabel(cur), color: r.$3, icon: r.$4, share: whole > 0 ? (r.$2 / whole).clamp(0.0, 1.0) : 0),
                if (r != rows.last) const SizedBox(height: 10),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        Text(ar ? 'صافي الربح بعملة ${currencyName(cur, true)} — تُحوَّل كل العملات بأسعار الصرف المعتمدة.'
                : 'Net profit in ${currencyName(cur, false)} — every currency converted at the approved exchange rates.',
            style: TextStyle(fontSize: 10.5, color: p.text3)),
      ]),
    );
  }
}

String _amount(double v, String cur) => fmtMoney(v, cur).replaceAll(' ${curLabel(cur)}', '');

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value, required this.cur, required this.color, required this.icon, required this.share});
  final String label, value, cur;
  final Color color;
  final HIcon icon;
  final double share;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Ic(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: p.text2, fontWeight: FontWeight.w700))),
        Text(value, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 5),
      ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: share),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutCubic,
          builder: (c, v, _) => LinearProgressIndicator(value: v, minHeight: 6, color: color, backgroundColor: p.surface2),
        ),
      ),
    ]);
  }
}

class _Ring extends CustomPainter {
  _Ring({required this.values, required this.colors, required this.t, required this.track});
  final List<double> values;
  final List<Color> colors;
  final double t;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 13.0;
    final r = (Offset.zero & size).deflate(stroke / 2 + 1);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track);
    final total = values.fold<double>(0, (a, b) => a + math.max(0, b));
    if (total <= 0) return;
    var start = -math.pi / 2;
    const gap = .06;
    final n = values.where((v) => v > 0).length;
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = (math.pi * 2 * values[i] / total) * t;
      final draw = n > 1 ? math.max(0.0, sweep - gap) : sweep;
      canvas.drawArc(r, start, draw, false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = n > 1 ? StrokeCap.round : StrokeCap.butt
        ..color = colors[i]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_Ring o) => o.t != t || o.values.toString() != values.toString() || o.track != track;
}
