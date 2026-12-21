import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import 'ui.dart';

/// A lightly frosted surface (owner 21-12b: «زجاجية بنسبة بسيطة»): the page
/// behind shows through softly, a thin bright edge on top, nothing loud.
/// Same look in the light and the dark theme.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.radius = 20, this.onTap, this.tint, this.selected = false});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? tint;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final r = BorderRadius.circular(radius);
    final base = tint ?? (p.dark ? Colors.white : Colors.white);
    final fill = selected
        ? Fy.primary.withValues(alpha: p.dark ? .22 : .1)
        : base.withValues(alpha: tint != null ? (p.dark ? .16 : .12) : (p.dark ? .055 : .55));
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: r,
            border: Border.all(color: selected ? Fy.primary.withValues(alpha: .75) : (p.dark ? Colors.white.withValues(alpha: .1) : Colors.white.withValues(alpha: .9)), width: selected ? 1.4 : 1),
            gradient: selected
                ? null
                : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
                    base.withValues(alpha: p.dark ? .09 : .72),
                    base.withValues(alpha: p.dark ? .03 : .42),
                  ]),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onTap!();
                    },
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small frosted square holding an icon.
class GlassIcon extends StatelessWidget {
  const GlassIcon(this.icon, {super.key, this.size = 44, this.color = Fy.primary});
  final HIcon icon;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * .32),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [
          color.withValues(alpha: p.dark ? .3 : .16),
          color.withValues(alpha: p.dark ? .12 : .06),
        ]),
        border: Border.all(color: color.withValues(alpha: p.dark ? .35 : .22)),
      ),
      child: Center(child: Ic(icon, size: size * .5, color: color)),
    );
  }
}

/// The page behind glass surfaces: two very soft colour glows, so the frost
/// has something to catch. Quiet in both themes.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    return Stack(children: [
      Positioned.fill(child: ColoredBox(color: p.bg)),
      Positioned(top: -90, right: -70, child: _Glow(Fy.primary.withValues(alpha: p.dark ? .3 : .16), 280)),
      Positioned(bottom: 40, left: -110, child: _Glow((p.dark ? const Color(0xFF3B5BDB) : const Color(0xFF8FA8FF)).withValues(alpha: p.dark ? .16 : .16), 320)),
      Positioned.fill(child: child),
    ]);
  }
}

class _Glow extends StatelessWidget {
  const _Glow(this.color, this.size);
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)])),
        ),
      );
}

/// A country's flag from its two-letter code. Phones draw it from their own
/// emoji font — except Syria: old phones still carry the former flag, so the
/// Syrian flag (green, white, black, three red stars) is drawn here (owner
/// 21-12b).
class FlagBox extends StatelessWidget {
  const FlagBox(this.code, {super.key, this.size = 26});
  final String code;
  final double size;

  static String emoji(String code) {
    final c = code.toUpperCase();
    if (c.length != 2) return '';
    return String.fromCharCodes([for (final u in c.codeUnits) 0x1F1E6 + (u - 65)]);
  }

  @override
  Widget build(BuildContext context) {
    if (code.toUpperCase() == 'SY') {
      return SizedBox(
        width: size * 1.36,
        height: size,
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * .12),
            child: CustomPaint(size: Size(size * 1.3, size * .87), painter: const SyriaFlagPainter()),
          ),
        ),
      );
    }
    return SizedBox(
      width: size * 1.36,
      height: size,
      // Windows has no flag pictures in its emoji font: a flags-only font draws them.
      child: FittedBox(child: Text(emoji(code), style: TextStyle(fontSize: 24, height: 1.1, fontFamily: Platform.isWindows ? 'FyonaFlags' : null))),
    );
  }
}

class SyriaFlagPainter extends CustomPainter {
  const SyriaFlagPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final h = s.height / 3;
    canvas.drawRect(Rect.fromLTWH(0, 0, s.width, h), Paint()..color = const Color(0xFF007A3D));
    canvas.drawRect(Rect.fromLTWH(0, h, s.width, h), Paint()..color = Colors.white);
    canvas.drawRect(Rect.fromLTWH(0, 2 * h, s.width, h + .5), Paint()..color = Colors.black);
    final red = Paint()..color = const Color(0xFFCE1126);
    final r = h * .36;
    for (final fx in const [.25, .5, .75]) {
      final c = Offset(s.width * fx, s.height / 2);
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final rr = i.isEven ? r : r * .4;
        final a = -math.pi / 2 + i * math.pi / 5;
        final pt = c + Offset(math.cos(a), math.sin(a)) * rr;
        i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path..close(), red);
    }
    canvas.drawRect(Offset.zero & s, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = const Color(0x22000000));
  }

  @override
  bool shouldRepaint(SyriaFlagPainter old) => false;
}
