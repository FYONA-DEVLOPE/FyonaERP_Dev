import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/desktop/desk_popups.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import 'fyona_text_field.dart';

/// Any colour (owner 21-12: «not a few fixed colours»): a wheel to drag
/// over, a brightness bar, and the colour's code to type or paste. Returns
/// the chosen colour, or null when cancelled.
Future<Color?> showColorWheel(BuildContext context, {required Color initial, required String label}) =>
    showFyDialog<Color>(context: context, builder: (_) => ColorWheelDialog(initial: initial, label: label));

/// `#RRGGBB` of [c].
String colorCode(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// The colour a typed code means: `#RRGGBB`, `RRGGBB` or the short `RGB`.
Color? colorFromCode(String text) {
  var t = text.trim().replaceAll('#', '');
  if (t.length == 3) t = t.split('').map((c) => '$c$c').join();
  if (t.length == 8) t = t.substring(2);
  if (t.length != 6) return null;
  final v = int.tryParse(t, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

class ColorWheelDialog extends StatefulWidget {
  const ColorWheelDialog({super.key, required this.initial, required this.label});
  final Color initial;
  final String label;

  @override
  State<ColorWheelDialog> createState() => _ColorWheelDialogState();
}

class _ColorWheelDialogState extends State<ColorWheelDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial.withAlpha(255));
  late final _code = TextEditingController(text: colorCode(widget.initial));
  bool _badCode = false;

  static const _quick = [
    Color(0xFF8E102F), Color(0xFFC62828), Color(0xFFE65100), Color(0xFFF9A825),
    Color(0xFF2E7D32), Color(0xFF00796B), Color(0xFF1565C0), Color(0xFF283593),
    Color(0xFF6A1B9A), Color(0xFF1A1A1A), Color(0xFF6B6B6B), Color(0xFFFFFFFF),
  ];

  Color get _color => _hsv.toColor();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _set(HSVColor c, {bool fromCode = false}) {
    setState(() {
      _hsv = c;
      _badCode = false;
      if (!fromCode) _code.text = colorCode(c.toColor());
    });
  }

  void _wheel(Offset p, double size) {
    final r = size / 2;
    final d = p - Offset(r, r);
    final hue = (math.atan2(d.dy, d.dx) * 180 / math.pi + 360) % 360;
    final sat = (d.distance / r).clamp(0.0, 1.0);
    // Dragging on the wheel from black would show nothing: give it light.
    _set(HSVColor.fromAHSV(1, hue, sat, _hsv.value < 0.08 ? 1 : _hsv.value));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const size = 210.0;
    final angle = _hsv.hue * math.pi / 180;
    final knob = Offset(size / 2 + math.cos(angle) * _hsv.saturation * size / 2,
        size / 2 + math.sin(angle) * _hsv.saturation * size / 2);
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(widget.label, style: TextStyle(fontFamily: 'Cairo', color: AppColors.textPrimary)),
      content: SizedBox(
        width: 280,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Directionality(
              textDirection: TextDirection.ltr,
              child: GestureDetector(
                key: const Key('color-wheel'),
                onPanDown: (d) => _wheel(d.localPosition, size),
                onPanUpdate: (d) => _wheel(d.localPosition, size),
                child: SizedBox(
                  width: size,
                  height: size,
                  child: CustomPaint(
                    painter: _WheelPainter(_hsv.value),
                    child: Stack(clipBehavior: Clip.none, children: [
                      Positioned(
                        left: knob.dx - 11,
                        top: knob.dy - 11,
                        child: IgnorePointer(
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: _color,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Brightness: from black to the colour of the wheel.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(children: [
                Icon(Icons.brightness_low_rounded, size: 18, color: AppColors.textSecondary),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 10,
                      activeTrackColor: _hsv.withValue(1).toColor(),
                      inactiveTrackColor: AppColors.border,
                      thumbColor: _color,
                    ),
                    child: Slider(
                      key: const Key('color-brightness'),
                      value: _hsv.value,
                      onChanged: (v) => _set(_hsv.withValue(v)),
                    ),
                  ),
                ),
                Icon(Icons.brightness_high_rounded, size: 20, color: AppColors.textSecondary),
              ]),
            ),
            const SizedBox(height: 6),
            Row(children: [
              Container(
                key: const Key('color-now'),
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                    color: _color,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: FyonaTextField(
                    key: const Key('color-code'),
                    controller: _code,
                    textAlign: TextAlign.center,
                    maxLength: 7,
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]'))],
                    style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: AppColors.textPrimary),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      hintText: '#8E102F',
                      labelText: l10n.translate('colorCode'),
                      labelStyle: const TextStyle(fontFamily: 'Cairo'),
                      errorText: _badCode ? l10n.translate('colorCodeBad') : null,
                      errorStyle: const TextStyle(fontFamily: 'Cairo', fontSize: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onChanged: (t) {
                      final c = colorFromCode(t);
                      if (c == null) {
                        setState(() => _badCode = t.replaceAll('#', '').length >= 6);
                      } else {
                        _set(HSVColor.fromColor(c), fromCode: true);
                      }
                    },
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 7, runSpacing: 7, children: [
              for (final c in _quick)
                GestureDetector(
                  onTap: () => _set(HSVColor.fromColor(c)),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                        color: c, shape: BoxShape.circle, border: Border.all(color: AppColors.border)),
                  ),
                ),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.translate('cancel'),
              style: TextStyle(fontFamily: 'Cairo', color: AppColors.textSecondary)),
        ),
        FilledButton(
          key: const Key('color-done'),
          onPressed: () => Navigator.of(context).pop(_color),
          child: Text(l10n.translate('colorUse'), style: const TextStyle(fontFamily: 'Cairo')),
        ),
      ],
    );
  }
}

/// Hue around, white in the middle; darkened by the brightness chosen.
class _WheelPainter extends CustomPainter {
  _WheelPainter(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2;
    final c = Offset(r, r);
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = SweepGradient(colors: [
            for (var h = 0; h <= 360; h += 30) HSVColor.fromAHSV(1, h % 360.0, 1, 1).toColor(),
          ]).createShader(rect));
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = const RadialGradient(colors: [Colors.white, Color(0x00FFFFFF)]).createShader(rect));
    if (value < 1) {
      canvas.drawCircle(c, r, Paint()..color = Colors.black.withValues(alpha: 1 - value));
    }
    canvas.drawCircle(
        c,
        r - .5,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x33000000));
  }

  @override
  bool shouldRepaint(covariant _WheelPainter old) => old.value != value;
}
