import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The change of theme (owner 16-12: «اجعله افضل من الحالي وسريع … على
/// الكمبيوتر ثقيل جدا»). The new theme opens as a circle growing from where
/// the button was pressed, over the still picture of the old one.
///
/// Per frame: one picture drawn through one clip and one thin ring — no
/// off-screen layer, no blending, nothing that grows with the window.
class ThemeRevealOverlay extends StatelessWidget {
  final ui.Image shot;
  final Animation<double> progress;

  /// Where the circle starts, in this widget's own coordinates.
  final Offset? origin;
  final bool toLight;

  const ThemeRevealOverlay({
    super.key,
    required this.shot,
    required this.progress,
    required this.toLight,
    this.origin,
  });

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _RevealPainter(shot, progress, origin, toLight),
          ),
        ),
      );
}

class _RevealPainter extends CustomPainter {
  final ui.Image shot;
  final Animation<double> progress;
  final Offset? origin;
  final bool toLight;

  _RevealPainter(this.shot, this.progress, this.origin, this.toLight) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubic.transform(progress.value.clamp(0.0, 1.0));
    final rect = Offset.zero & size;
    final from = origin ?? Offset(size.width / 2, size.height * .12);
    final c = Offset(from.dx.clamp(0.0, size.width), from.dy.clamp(0.0, size.height));
    // Far enough to pass the farthest corner.
    final far = [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight]
        .map((p) => (p - c).distance)
        .reduce(math.max);
    final radius = far * t;
    final hole = Rect.fromCircle(center: c, radius: radius);
    canvas.save();
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect)
      ..addOval(hole));
    canvas.drawImageRect(
      shot,
      Rect.fromLTWH(0, 0, shot.width.toDouble(), shot.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
    if (t > 0 && t < 1) {
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = (toLight ? Colors.white : Colors.black).withAlpha((90 * (1 - t)).round()),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RevealPainter old) =>
      old.shot != shot || old.origin != origin || old.toLight != toLight;
}
