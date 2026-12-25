import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// What Sara draws inside a reply (owner 24-12-2026: «ترسم الأشياء التي تحتاج
/// رسم بحيث توضح الفكرة… النصوص تتأقلم على المربعات بلا اقتصاص»).
///
/// The server sends a drawing as a small block; its rows are ordinary table
/// rows, so an app that cannot draw still shows them as a table:
///
///     :::donut توزيع المبلغ
///     | الإيجار | 300 ريال سعودي |
///     :::
///
/// Every text here wraps and its box grows with it: nothing is cut, nothing
/// has a fixed height.
/// `screen` is not drawn: it is a real picture of the app (sara_shots.dart).
const saraDrawingKinds = {'bars', 'donut', 'line', 'steps', 'cards', 'progress', 'screen'};

const _eastern = '٠١٢٣٤٥٦٧٨٩';
final _number = RegExp(r'-?\d[\d,٬]*(?:[.٫]\d+)?');

/// The first figure in a cell («1,200 ريال» → 1200), or null.
double? saraFigure(String cell) {
  var s = cell.replaceAll('**', '');
  for (var i = 0; i < _eastern.length; i++) {
    s = s.replaceAll(_eastern[i], '$i');
  }
  final m = _number.firstMatch(s);
  if (m == null) return null;
  return double.tryParse(m[0]!.replaceAll(',', '').replaceAll('٬', '').replaceAll('٫', '.'));
}

/// What follows the figure in a cell: its unit («ريال سعودي»).
String _unit(String cell) {
  final s = cell.replaceAll('**', '');
  final m = RegExp(r'[\d٠-٩][\d٠-٩,٬.٫]*').firstMatch(s);
  if (m == null) return '';
  return s.substring(m.end).replaceAll(RegExp(r'^[\s%٪]+'), '').trim();
}

String _money(double v) {
  final whole = v == v.roundToDouble();
  final s = whole ? v.round().abs().toString() : v.abs().toStringAsFixed(2);
  final parts = s.split('.');
  final grouped = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${v < 0 ? '-' : ''}$grouped${parts.length > 1 ? '.${parts[1]}' : ''}';
}

String _clean(String s) => s.replaceAll('**', '').trim();

/// Six colours that stay apart from each other on both themes.
List<Color> saraPalette(bool dark) => dark
    ? const [Color(0xFFF08CA0), Color(0xFF4FC7C0), Color(0xFFF2B95C), Color(0xFF8FA6F5), Color(0xFF7FD08A), Color(0xFFC79BE8)]
    : const [AppColors.primary, Color(0xFF0E8F8A), Color(0xFFD98A12), Color(0xFF4660C9), Color(0xFF2E8B45), Color(0xFF8A4FB8)];

class SaraDrawing extends StatelessWidget {
  const SaraDrawing({super.key, required this.kind, required this.title, required this.rows,
    required this.style, required this.direction});
  final String kind;
  final String title;
  final List<List<String>> rows;
  final TextStyle style;
  final TextDirection direction;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = style.color ?? Theme.of(context).colorScheme.onSurface;
    final colors = saraPalette(dark);
    final soft = ink.withAlpha(dark ? 150 : 140);
    final line = ink.withAlpha(dark ? 38 : 24);
    final p = _Paint(style: style, ink: ink, soft: soft, line: line, colors: colors, dark: dark, direction: direction);
    final numeric = rows.where((r) => r.length > 1 && saraFigure(r[1]) != null).toList();
    Widget body;
    switch (kind) {
      case 'donut' when numeric.length >= 2 && numeric.every((r) => saraFigure(r[1])! >= 0):
        body = _Donut(rows: numeric, p: p);
      case 'line' when numeric.length >= 2 && numeric.length <= 8:
        body = _Line(rows: numeric, p: p);
      case 'steps':
        body = _Steps(rows: rows, p: p);
      case 'cards':
        body = _Cards(rows: rows, p: p);
      case 'progress' when rows.any((r) => r.length > 2 && saraFigure(r[1]) != null && saraFigure(r[2]) != null):
        body = _Progress(rows: rows.where((r) => r.length > 2 && saraFigure(r[1]) != null && saraFigure(r[2]) != null).toList(), p: p);
      default:
        body = numeric.isEmpty ? _Steps(rows: rows, p: p) : _Bars(rows: numeric, p: p);
    }
    return Directionality(
      textDirection: direction,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
        decoration: BoxDecoration(
          color: ink.withAlpha(dark ? 14 : 8),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: line, width: .8),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (title.isNotEmpty) ...[
            Text(title, textDirection: direction,
                style: style.copyWith(fontWeight: FontWeight.w800, fontSize: (style.fontSize ?? 14.5) - .5, height: 1.45)),
            const SizedBox(height: 10),
          ],
          body,
        ]),
      ),
    );
  }
}

class _Paint {
  const _Paint({required this.style, required this.ink, required this.soft, required this.line,
    required this.colors, required this.dark, required this.direction});
  final TextStyle style;
  final Color ink, soft, line;
  final List<Color> colors;
  final bool dark;
  final TextDirection direction;
  double get size => style.fontSize ?? 14.5;
  TextStyle get label => style.copyWith(fontSize: size - 1.5, height: 1.4, fontWeight: FontWeight.w600);
  TextStyle get value => style.copyWith(fontSize: size - 1.5, height: 1.4, fontWeight: FontWeight.w800);
  TextStyle get note => style.copyWith(fontSize: size - 2.5, height: 1.4, color: soft, fontWeight: FontWeight.w500);
  Color color(int i) => colors[i % colors.length];
}

class _Track extends StatelessWidget {
  const _Track({required this.fraction, required this.color, required this.back});
  final double fraction;
  final Color color, back;
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(5),
        child: Stack(children: [
          Container(height: 8, color: back),
          FractionallySizedBox(
            widthFactor: fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0,
            child: Container(height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(5))),
          ),
        ]),
      );
}

/// A label and its value side by side; both wrap inside their share.
Widget _labelRow(_Paint p, String label, String value, {Color? dot, String? share}) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dot != null && share == null || dot != null && value.isNotEmpty)
          Padding(
            padding: EdgeInsetsDirectional.only(top: p.size * .42, end: 7),
            child: Container(width: 9, height: 9, decoration: BoxDecoration(color: dot, borderRadius: BorderRadius.circular(3))),
          ),
        Expanded(flex: 5, child: Text(_clean(label), textDirection: p.direction, style: p.label)),
        const SizedBox(width: 10),
        Flexible(flex: 4, child: Text(_clean(value), textDirection: p.direction, textAlign: TextAlign.end, style: p.value)),
        if (share != null)
          Container(
            width: 42, margin: const EdgeInsetsDirectional.only(start: 8), padding: const EdgeInsets.symmetric(vertical: 1),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: (dot ?? p.ink).withAlpha(p.dark ? 46 : 28), borderRadius: BorderRadius.circular(7)),
            child: FittedBox(fit: BoxFit.scaleDown,
                child: Text(share, textDirection: TextDirection.ltr, style: p.value.copyWith(color: dot))),
          ),
      ],
    );

class _Bars extends StatelessWidget {
  const _Bars({required this.rows, required this.p});
  final List<List<String>> rows;
  final _Paint p;
  @override
  Widget build(BuildContext context) {
    final top = rows.map((r) => saraFigure(r[1])!.abs()).fold<double>(0, math.max);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < rows.length; i++)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            _labelRow(p, rows[i][0], rows[i][1]),
            const SizedBox(height: 4),
            _Track(fraction: top == 0 ? 0 : saraFigure(rows[i][1])!.abs() / top, color: p.color(i), back: p.line),
          ]),
        ),
    ]);
  }
}

class _Donut extends StatelessWidget {
  const _Donut({required this.rows, required this.p});
  final List<List<String>> rows;
  final _Paint p;
  @override
  Widget build(BuildContext context) {
    final values = [for (final r in rows) saraFigure(r[1])!];
    final total = values.fold<double>(0, (a, b) => a + b);
    final unit = _unit(rows.first[1]);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 138, height: 138,
        child: CustomPaint(
          painter: _DonutPainter(values, [for (var i = 0; i < values.length; i++) p.color(i)], p.line),
          child: Center(
            child: SizedBox(
              width: 80,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(fit: BoxFit.scaleDown,
                    child: Text(_money(total), style: p.style.copyWith(fontWeight: FontWeight.w900, fontSize: p.size + 3, height: 1.2))),
                if (unit.isNotEmpty)
                  FittedBox(fit: BoxFit.scaleDown, child: Text(unit, style: p.note)),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < rows.length; i++)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: _labelRow(p, rows[i][0], rows[i][1], dot: p.color(i),
              share: total > 0 ? '${(values[i] * 100 / total).round()}%' : null),
        ),
    ]);
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.values, this.colors, this.back);
  final List<double> values;
  final List<Color> colors;
  final Color back;
  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 20.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final total = values.fold<double>(0, (a, b) => a + b);
    final paint = Paint()..style = PaintingStyle.stroke..strokeWidth = stroke..strokeCap = StrokeCap.butt;
    if (total <= 0) {
      canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = back);
      return;
    }
    final gap = values.where((v) => v > 0).length > 1 ? .035 : 0.0;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      if (sweep > gap) canvas.drawArc(rect, start + gap / 2, sweep - gap, false, paint..color = colors[i]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.values != values || old.colors != colors;
}

class _Line extends StatelessWidget {
  const _Line({required this.rows, required this.p});
  final List<List<String>> rows;
  final _Paint p;
  @override
  Widget build(BuildContext context) {
    final values = [for (final r in rows) saraFigure(r[1])!];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(height: 120, width: double.infinity,
          child: CustomPaint(painter: _LinePainter(values, p.color(0), p.line, p.direction == TextDirection.rtl))),
      const SizedBox(height: 6),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < rows.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text(_money(values[i]), style: p.value)),
                Text(_clean(rows[i][0]), textAlign: TextAlign.center, textDirection: p.direction, style: p.note),
              ]),
            ),
          ),
      ]),
    ]);
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values, this.color, this.grid, this.rtl);
  final List<double> values;
  final Color color, grid;
  final bool rtl;
  @override
  void paint(Canvas canvas, Size size) {
    // The floor sits a little under the lowest point, so a change is seen
    // (never under zero when every figure is positive).
    final least = values.reduce(math.min);
    final hi = values.reduce(math.max);
    final room = (hi - least) * .35;
    final lo = least < 0 ? least : math.max(0.0, least - (room == 0 ? hi * .5 : room));
    final span = hi - lo == 0 ? 1.0 : hi - lo;
    const pad = 8.0;
    final h = size.height - pad * 2;
    final g = Paint()..color = grid..strokeWidth = .8;
    for (var i = 0; i <= 3; i++) {
      final y = pad + h * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
    }
    // Each point sits above the middle of its own label column.
    final step = size.width / values.length;
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(rtl ? size.width - step * (i + .5) : step * (i + .5), pad + h * (1 - (values[i] - lo) / span)),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final pt in points.skip(1)) {
      path.lineTo(pt.dx, pt.dy);
    }
    final fill = Path.from(path)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
        colors: [color.withAlpha(70), color.withAlpha(0)]).createShader(Offset.zero & size));
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2.6
      ..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);
    for (final pt in points) {
      canvas.drawCircle(pt, 4.2, Paint()..color = color);
      canvas.drawCircle(pt, 2, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.values != values || old.color != color;
}

class _Steps extends StatelessWidget {
  const _Steps({required this.rows, required this.p});
  final List<List<String>> rows;
  final _Paint p;
  @override
  Widget build(BuildContext context) {
    final steps = rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < steps.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 26,
              child: Column(children: [
                Container(
                  width: 24, height: 24, alignment: Alignment.center,
                  decoration: BoxDecoration(color: p.color(i), shape: BoxShape.circle),
                  child: Text('${i + 1}', style: p.style.copyWith(color: p.dark ? const Color(0xFF16171B) : Colors.white,
                      fontWeight: FontWeight.w900, fontSize: 12, height: 1)),
                ),
                if (i < steps.length - 1)
                  Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: p.line)),
              ]),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Container(
                margin: EdgeInsets.only(bottom: i < steps.length - 1 ? 8 : 0),
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: p.color(i).withAlpha(p.dark ? 34 : 20),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: p.color(i).withAlpha(p.dark ? 90 : 70), width: .8),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(_clean(steps[i][0]), textDirection: p.direction, style: p.value),
                  for (final more in steps[i].skip(1).map(_clean).where((c) => c.isNotEmpty))
                    Padding(padding: const EdgeInsets.only(top: 2),
                        child: Text(more, textDirection: p.direction, style: p.note.copyWith(color: p.ink.withAlpha(215)))),
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

class _Cards extends StatelessWidget {
  const _Cards({required this.rows, required this.p});
  final List<List<String>> rows;
  final _Paint p;

  Widget _tile(int i) {
    final r = rows[i];
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
      decoration: BoxDecoration(
        color: p.color(i).withAlpha(p.dark ? 34 : 20),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.color(i).withAlpha(p.dark ? 90 : 70), width: .8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(_clean(r[0]), textDirection: p.direction, style: p.note.copyWith(color: p.ink.withAlpha(200), fontWeight: FontWeight.w700)),
        if (r.length > 1 && r[1].trim().isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(_clean(r[1]), textDirection: p.direction,
              style: p.style.copyWith(fontWeight: FontWeight.w900, fontSize: p.size + 1.5, height: 1.3, color: p.color(i))),
        ],
        for (final more in r.skip(2).map(_clean).where((c) => c.isNotEmpty))
          Padding(padding: const EdgeInsets.only(top: 2), child: Text(more, textDirection: p.direction, style: p.note)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final two = box.maxWidth >= 250 && rows.length > 1;
        if (!two) {
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < rows.length; i++) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: _tile(i)),
          ]);
        }
        return Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < rows.length; i += 2)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: _tile(i)),
                  const SizedBox(width: 8),
                  Expanded(child: i + 1 < rows.length ? _tile(i + 1) : const SizedBox()),
                ]),
              ),
            ),
        ]);
      });
}

class _Progress extends StatelessWidget {
  const _Progress({required this.rows, required this.p});
  final List<List<String>> rows;
  final _Paint p;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < rows.length; i++)
          Builder(builder: (_) {
            final now = saraFigure(rows[i][1])!, goal = saraFigure(rows[i][2])!;
            final share = goal == 0 ? 0.0 : now / goal;
            final over = share > 1.0;
            final color = over ? (p.dark ? const Color(0xFFFF8A80) : AppColors.danger) : p.color(i);
            return Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                _labelRow(p, rows[i][0], '', share: '${(share * 100).round()}%', dot: color),
                const SizedBox(height: 4),
                _Track(fraction: share, color: color, back: p.line),
                const SizedBox(height: 3),
                Text('${_clean(rows[i][1])}  /  ${_clean(rows[i][2])}', textDirection: p.direction, style: p.note),
              ]),
            );
          }),
      ]);
}
