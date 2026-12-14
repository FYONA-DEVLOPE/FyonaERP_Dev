import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Theme change as a bank of clouds: [shot] is the screen in the OLD theme,
/// lying over the app that already wears the new one. Billowing clouds rise
/// from the bottom, and wherever a cloud has grown the old picture is gone —
/// the old colour is drawn away into the new one instead of being swapped.
class ThemeCloudOverlay extends StatelessWidget {
  final ui.Image shot;
  final Animation<double> progress;

  /// True when the new theme is the light one.
  final bool toLight;

  /// The computer's version (owner 14-12: the full bank of clouds froze the
  /// screen there). One rolling cloud front instead of a sky of puffs: the
  /// old picture is simply cut off along the front — no off-screen layer, no
  /// blending — and only the narrow front itself is painted as cloud. The
  /// work per frame is one picture and a dozen small puffs, whatever the
  /// size of the window or the strength of the machine.
  final bool light;

  const ThemeCloudOverlay({
    super.key,
    required this.shot,
    required this.progress,
    required this.toLight,
    this.light = false,
  });

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: light
                ? _CloudFrontPainter(shot, progress, toLight)
                : _CloudRevealPainter(shot, progress, toLight),
          ),
        ),
      );
}

class _CloudRevealPainter extends CustomPainter {
  final ui.Image shot;
  final Animation<double> progress;
  final bool toLight;

  _CloudRevealPainter(this.shot, this.progress, this.toLight)
      : super(repaint: progress);

  static double _hash(int index, int salt) {
    var h = (index * 2654435761 + salt * 40503) & 0x7fffffff;
    h ^= h >> 13;
    h = (h * 1274126177) & 0x7fffffff;
    return (h % 10000) / 10000.0;
  }

  static final _unit = Rect.fromCircle(center: Offset.zero, radius: 1);

  /// Eats the old picture: solid in the heart, feathered at the edge.
  static final _hole = const RadialGradient(
    colors: [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
    stops: [0, .42, 1],
  ).createShader(_unit);

  static final _soft = const RadialGradient(
    colors: [Color(0xFFFFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
    stops: [0, .5, 1],
  ).createShader(_unit);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final t = progress.value.clamp(0.0, 1.0);
    if (t >= 1) return;
    final rect = Offset.zero & size;

    // Cloud puffs on a loose grid; the bank rises from the bottom, its
    // middle leading, so the front is a rolling arc and never a straight line.
    final cols = (w / 150).ceil().clamp(4, 12);
    final cell = w / cols;
    final rows = (h / cell).ceil() + 1;
    final reach = math.sqrt(w * w / 4 + h * h);

    // The last of the old picture thins out with the clouds.
    final tail = 1 - Curves.easeIn.transform(((t - .82) / .18).clamp(0.0, 1.0));

    final body = toLight ? const Color(0xFFFFFFFF) : const Color(0xFF14151B);
    final sheen = toLight ? const Color(0xFFFFE9D2) : const Color(0xFF4A3A4C);

    canvas.saveLayer(rect, Paint()..color = Color.fromRGBO(0, 0, 0, tail));
    canvas.drawImageRect(
      shot,
      Rect.fromLTWH(0, 0, shot.width.toDouble(), shot.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.low,
    );
    final hole = Paint()
      ..shader = _hole
      ..blendMode = BlendMode.dstOut;
    final count = cols * rows;
    final cx = Float32List(count), cy = Float32List(count);
    final rad = Float32List(count), life = Float32List(count);
    for (var i = 0; i < count; i++) {
      final col = i % cols, row = i ~/ cols;
      final x = (col + .5 + (_hash(i, 1) - .5) * .9) * cell;
      final y = h - (row + .2 + (_hash(i, 2) - .5) * .9) * cell;
      final dx = x - w / 2, dy = h - y;
      final dist = math.sqrt(dx * dx * .35 + dy * dy) / reach;
      final start = dist * .56 + _hash(i, 3) * .07;
      final local = ((t - start) / .40).clamp(0.0, 1.0);
      life[i] = local;
      if (local <= 0) continue;
      final grow = Curves.easeOutCubic.transform(local);
      // Clouds lift and sway a little as they swell.
      cx[i] = x + math.sin(local * 3.1 + _hash(i, 4) * 6.28) * cell * .16;
      cy[i] = y - grow * cell * .55;
      rad[i] = cell * (.35 + 1.75 * grow) * (.85 + .4 * _hash(i, 5));
      hole.color = Color.fromRGBO(0, 0, 0, math.min(1, local * 2.4));
      canvas.save();
      canvas.translate(cx[i], cy[i]);
      canvas.scale(rad[i]);
      canvas.drawCircle(Offset.zero, 1, hole);
      canvas.restore();
    }
    canvas.restore();

    // The clouds themselves, in the colour that is arriving: thick while a
    // puff is young, thinning to nothing as it opens onto the new theme.
    final puff = Paint()..shader = _soft;
    final bodyTint = ColorFilter.mode(body, BlendMode.srcIn);
    final sheenTint = ColorFilter.mode(sheen, BlendMode.srcIn);
    for (var i = 0; i < count; i++) {
      final local = life[i];
      if (local <= 0 || local >= 1) continue;
      final env = math.sin(math.pi * math.pow(local, .62)) * tail;
      canvas.save();
      canvas.translate(cx[i], cy[i]);
      canvas.scale(rad[i] * 1.12);
      // The shader gives the soft shape; the filter gives it the colour.
      puff
        ..colorFilter = bodyTint
        ..color = Color.fromRGBO(0, 0, 0, .66 * env);
      canvas.drawCircle(Offset.zero, 1, puff);
      // A lit shoulder gives each puff volume.
      canvas.translate(-.28, -.30);
      canvas.scale(.55);
      puff
        ..colorFilter = sheenTint
        ..color = Color.fromRGBO(0, 0, 0, .30 * env);
      canvas.drawCircle(Offset.zero, 1, puff);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CloudRevealPainter old) =>
      old.shot != shot || old.toLight != toLight;
}

/// See [ThemeCloudOverlay.light].
class _CloudFrontPainter extends CustomPainter {
  final ui.Image shot;
  final Animation<double> progress;
  final bool toLight;

  _CloudFrontPainter(this.shot, this.progress, this.toLight)
      : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final t = progress.value.clamp(0.0, 1.0);
    if (t >= 1) return;
    final e = Curves.easeInOutCubic.transform(t);

    // The front: a line of round cloud heads rising from below the window to
    // above it, the middle ahead of the sides.
    final n = (w / 170).ceil().clamp(5, 11);
    final seg = w / n;
    final r = seg * .62;
    final arc = h * .16;
    final base = (h + r + arc) - e * (h + 2 * r + 2 * arc);
    final xs = Float32List(n + 1), ys = Float32List(n + 1);
    for (var i = 0; i <= n; i++) {
      final x = i * seg;
      xs[i] = x;
      ys[i] = base -
          arc * math.cos(math.pi * (x / w - .5)) +
          math.sin(t * 5.2 + i * 1.9) * seg * .10;
    }

    // What is left of the old picture: everything above the front.
    final rest = Path()
      ..moveTo(0, -1)
      ..lineTo(w, -1)
      ..lineTo(w, ys[n]);
    for (var i = n - 1; i >= 0; i--) {
      rest.arcToPoint(
        Offset(xs[i], ys[i]),
        radius: Radius.circular(r),
        clockwise: false,
      );
    }
    rest.close();
    canvas.save();
    canvas.clipPath(rest);
    canvas.drawImageRect(
      shot,
      Rect.fromLTWH(0, 0, shot.width.toDouble(), shot.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();

    // The cloud itself, only along the front, in the colour that arrives.
    final env = math.pow(math.sin(math.pi * t), .55).toDouble();
    final body = toLight ? const Color(0xFFFFFFFF) : const Color(0xFF14151B);
    final sheen = toLight ? const Color(0xFFFFE9D2) : const Color(0xFF4A3A4C);
    final puff = Paint()..shader = _CloudRevealPainter._soft;
    final bodyTint = ColorFilter.mode(body, BlendMode.srcIn);
    final sheenTint = ColorFilter.mode(sheen, BlendMode.srcIn);
    for (var i = 0; i < n; i++) {
      final cx = (xs[i] + xs[i + 1]) / 2;
      final cy = (ys[i] + ys[i + 1]) / 2 - r * .35;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(seg * (1.05 + .12 * math.sin(i * 2.3)));
      puff
        ..colorFilter = bodyTint
        ..color = Color.fromRGBO(0, 0, 0, .78 * env);
      canvas.drawCircle(Offset.zero, 1, puff);
      canvas.translate(-.26, -.30);
      canvas.scale(.5);
      puff
        ..colorFilter = sheenTint
        ..color = Color.fromRGBO(0, 0, 0, .30 * env);
      canvas.drawCircle(Offset.zero, 1, puff);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CloudFrontPainter old) =>
      old.shot != shot || old.toLight != toLight;
}
