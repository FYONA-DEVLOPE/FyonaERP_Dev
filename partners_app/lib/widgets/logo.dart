import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The FYONA Partners mark (owner 18-12c: redrawn clean, nothing extra):
/// the two-tone F and a megaphone. It is drawn, not a picture, so the F
/// takes the colour that reads on the page — white on dark, near-black on
/// light — and stays sharp at every size, from the app icon to the intro.
class PartnersLogo extends StatelessWidget {
  const PartnersLogo({super.key, required this.size, required this.dark});
  final double size;

  /// The page behind the mark is dark.
  final bool dark;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: PartnersLogoPainter(dark ? Colors.white : logoInk));
}

const logoInk = Color(0xFF16181D);
const logoRed = Fy.primary;

class PartnersLogoPainter extends CustomPainter {
  const PartnersLogoPainter(this.main, {this.red = logoRed});
  final Color main, red;
  @override
  void paint(Canvas canvas, Size size) => paintPartnersLogo(canvas, size, main: main, red: red);
  @override
  bool shouldRepaint(PartnersLogoPainter old) => old.main != main || old.red != red;
}

/// Draws the mark inside [size] (a square), on a 512 grid.
void paintPartnersLogo(Canvas c, Size size, {required Color main, Color red = logoRed}) {
  final s = math.min(size.width, size.height) / 512;
  c.save();
  c.translate((size.width - 512 * s) / 2, (size.height - 512 * s) / 2);
  c.scale(s);

  Paint stroke(Color col, double w) => Paint()
    ..color = col
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.butt
    ..isAntiAlias = true;
  final fill = Paint()
    ..color = red
    ..isAntiAlias = true;

  // The F, leaning forward: an outer stroke in the page's ink and an inner
  // one in the brand red — the FYONA letter.
  c.save();
  c.translate(256, 256);
  c.transform(Matrix4.skewX(-.24).storage);
  c.translate(-256, -256);
  c.drawPath(
      Path()
        ..moveTo(128, 410)
        ..lineTo(128, 196)
        ..quadraticBezierTo(128, 118, 206, 118)
        ..lineTo(352, 118),
      stroke(main, 68));
  c.drawPath(
      Path()
        ..moveTo(222, 410)
        ..lineTo(222, 292)
        ..quadraticBezierTo(222, 232, 282, 232)
        ..lineTo(322, 232),
      stroke(red, 62));
  c.restore();

  // The megaphone, calling out to the right.
  c.save();
  c.translate(378, 316);
  c.rotate(-.30);
  c.scale(1.14);
  c.drawPath(
      Path()
        ..moveTo(-34, -22)
        ..lineTo(44, -66)
        ..quadraticBezierTo(62, 0, 44, 66)
        ..lineTo(-34, 22)
        ..close(),
      fill);
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-62, -24, 30, 48), const Radius.circular(8)), Paint()..color = main);
  c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-30, 14, 24, 52), const Radius.circular(9)), fill);
  final ray = Paint()
    ..color = red
    ..strokeWidth = 14
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;
  c.drawLine(const Offset(74, -48), const Offset(104, -68), ray);
  c.drawLine(const Offset(82, 0), const Offset(118, 0), ray);
  c.drawLine(const Offset(74, 48), const Offset(104, 68), ray);
  c.restore();
  c.restore();
}
