import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hugeicons/hugeicons.dart';

import '../core/currencies.dart';
import '../core/format.dart';
import '../core/theme.dart';
import 'ui.dart';

/// Owner 16-12b: under the bank cards — net profit, paid out and pending,
/// drawn and written clearly, all in ONE currency the marketer chooses.
/// Owner 17-12: the choice opens from an arrow (flags + names) and lists
/// only the currencies of his own bank; a second tap closes it.
class EarningsPanel extends StatefulWidget {
  const EarningsPanel({
    super.key,
    required this.display,
    required this.currencies,
    required this.ar,
    required this.labels,
    required this.onCurrency,
    this.busy = false,
  });

  /// balances.display: {earned, paid, pending, available, currency}
  final Map<String, dynamic> display;
  final List<String> currencies;
  final bool ar;
  final ({String title, String net, String paid, String pending, String available}) labels;
  final ValueChanged<String> onCurrency;
  final bool busy;

  @override
  State<EarningsPanel> createState() => _EarningsPanelState();
}

class _EarningsPanelState extends State<EarningsPanel> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final display = widget.display;
    final labels = widget.labels;
    final cur = str(display['currency'], 'USD');
    final net = num0(display['earned']);
    final paid = num0(display['paid']);
    final pending = num0(display['pending']);
    // held (asked for, not yet transferred) still belongs to him
    final available = num0(display['available']) + num0(display['held']);
    final whole = paid + available + pending;
    final choices = {'USD', ...widget.currencies}.toList();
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
          if (widget.busy) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Fy.primary)),
          const SizedBox(width: 8),
          // the ONE currency of the totals: flag + name + arrow
          GestureDetector(
            key: const ValueKey('display-toggle'),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _open = !_open);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
              decoration: BoxDecoration(
                color: _open ? Fy.primary : p.surface2,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: _open ? Fy.primary : p.border),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(flagOf(cur), style: const TextStyle(fontSize: 16, height: 1.15)),
                const SizedBox(width: 6),
                Text(currencyName(cur, widget.ar),
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _open ? Colors.white : p.text)),
                AnimatedRotation(
                  turns: _open ? .5 : 0,
                  duration: const Duration(milliseconds: 260),
                  child: Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: _open ? Colors.white : p.text2),
                ),
              ]),
            ),
          ),
        ]),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: AlignmentDirectional.topEnd,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Container(
                    key: const ValueKey('display-list'),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: p.surface2,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(children: [
                      for (var i = 0; i < choices.length; i++)
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: 1),
                          duration: Duration(milliseconds: 200 + 60 * i),
                          curve: Curves.easeOutCubic,
                          builder: (_, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, -8 * (1 - t)), child: child)),
                          child: _CurrencyChoice(
                            key: ValueKey('display-${choices[i]}'),
                            code: choices[i],
                            name: currencyName(choices[i], widget.ar),
                            on: choices[i] == cur,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _open = false);
                              if (choices[i] != cur) widget.onCurrency(choices[i]);
                            },
                          ),
                        ),
                    ]),
                  ),
                ),
        ),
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
                      Text(flagOf(cur), style: const TextStyle(fontSize: 14)),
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
      ]),
    );
  }
}

class _CurrencyChoice extends StatelessWidget {
  const _CurrencyChoice({super.key, required this.code, required this.name, required this.on, required this.onTap});
  final String code, name;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Material(
      color: on ? Fy.primary.withValues(alpha: p.dark ? .25 : .1) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(children: [
            Text(flagOf(code), style: const TextStyle(fontSize: 22, height: 1.15)),
            const SizedBox(width: 10),
            Expanded(child: Text(name, style: TextStyle(fontWeight: on ? FontWeight.w900 : FontWeight.w700, color: on ? Fy.primary : p.text))),
            if (on) const Icon(Icons.check_circle_rounded, color: Fy.primary, size: 19),
          ]),
        ),
      ),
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
