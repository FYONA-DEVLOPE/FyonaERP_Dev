import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A country flag given as its emoji.
///
/// Syria's flag is DRAWN (owner 21-12b): the flag pictures inside phones'
/// emoji fonts still carry the former flag (red, white, black, two green
/// stars) on many iPhone and Android versions. The Syrian flag is green,
/// white and black with three red stars — drawn here so it is the same on
/// every device, whatever its system shows. Every other flag is the emoji
/// exactly as before.
class FlagText extends StatelessWidget {
  const FlagText(this.emoji, {super.key, this.style});
  final String emoji;
  final TextStyle? style;

  static const syria = '🇸🇾';

  @override
  Widget build(BuildContext context) {
    if (emoji != syria) return Text(emoji, style: style);
    final size = style?.fontSize ?? DefaultTextStyle.of(context).style.fontSize ?? 16;
    return SyriaFlag(height: size * .82);
  }
}

class SyriaFlag extends StatelessWidget {
  const SyriaFlag({super.key, this.height = 16});
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Syria',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(height * .14),
          child: CustomPaint(size: Size(height * 1.5, height), painter: const SyriaFlagPainter()),
        ),
      );
}

class SyriaFlagPainter extends CustomPainter {
  const SyriaFlagPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [Color(0xFF007A3D), Colors.white, Colors.black];
    final h = size.height / 3;
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(Rect.fromLTWH(0, h * i, size.width, h + .5), Paint()..color = colors[i]);
    }
    final star = Paint()..color = const Color(0xFFCE1126);
    for (final x in const [.25, .5, .75]) {
      final c = Offset(size.width * x, size.height / 2);
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final r = i.isEven ? h * .42 : h * .42 * .4;
        final a = -math.pi / 2 + i * math.pi / 5;
        final p = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path..close(), star);
    }
    // A hairline so the white band shows on a white card.
    canvas.drawRect(Offset.zero & size, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6
      ..color = const Color(0x33000000));
  }

  @override
  bool shouldRepaint(SyriaFlagPainter old) => false;
}
