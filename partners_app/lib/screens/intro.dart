import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/sfx.dart';
import '../core/theme.dart';

/// Motion intro: the partners logo exactly as supplied (never redrawn), on
/// black like its own background. A bordeaux light opens, the logo rises out
/// of the blur, a sweep crosses it, the name writes itself, then the app.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));
  bool _done = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 120), () => Sfx.play('intro'));
    _c.forward().whenComplete(_finish);
  }

  void _finish() {
    if (_done) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _seg(double a, double b, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((_c.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final logo = math.min(size.width * .62, 300.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _c.value > .45 ? _finish() : null,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final glow = _seg(0, .35);
            final rise = _seg(.08, .5, Curves.easeOutBack);
            final sharp = _seg(.08, .45);
            final sweep = _seg(.45, .72, Curves.easeInOut);
            final name = _seg(.6, .85);
            final out = _seg(.9, 1, Curves.easeIn);
            return Opacity(
              opacity: 1 - out,
              child: Stack(alignment: Alignment.center, children: [
                // bordeaux light opening behind the logo
                Container(
                  width: size.width * (0.4 + glow * 1.2),
                  height: size.width * (0.4 + glow * 1.2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [
                      Fy.primary.withValues(alpha: .55 * glow * (1 - name * .4)),
                      Fy.primaryDark.withValues(alpha: .18 * glow),
                      Colors.black.withValues(alpha: 0),
                    ], stops: const [0, .45, 1]),
                  ),
                ),
                // rotating ring
                Transform.rotate(
                  angle: _c.value * math.pi * 1.2,
                  child: Opacity(
                    opacity: (glow * (1 - name)).clamp(0, 1),
                    child: CustomPaint(size: Size.square(logo * 1.18), painter: _RingPainter(progress: _seg(0, .55))),
                  ),
                ),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Transform.scale(
                    scale: .72 + .28 * rise,
                    child: Opacity(
                      opacity: sharp,
                      child: ImageFiltered(
                        // rises out of the blur
                        imageFilter: ui.ImageFilter.blur(sigmaX: 10 * (1 - sharp) + .001, sigmaY: 10 * (1 - sharp) + .001),
                        child: ShaderMask(
                          blendMode: BlendMode.srcATop,
                          shaderCallback: (r) => LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            stops: [sweep - .15, sweep, sweep + .15].map((x) => x.clamp(0.0, 1.0)).toList(),
                            colors: [Colors.transparent, Colors.white.withValues(alpha: sweep > 0 && sweep < 1 ? .35 : 0), Colors.transparent],
                          ).createShader(r),
                          child: Image.asset('assets/images/partners_logo.jpg', width: logo, height: logo, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Opacity(
                    opacity: name,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - name)),
                      child: Column(children: [
                        Text('FYONA PARTNERS',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              fontSize: 22,
                              letterSpacing: 2 + 6 * name,
                            )),
                        const SizedBox(height: 4),
                        Container(width: 90 * name, height: 3, decoration: BoxDecoration(color: Fy.primary, borderRadius: BorderRadius.circular(9))),
                        const SizedBox(height: 8),
                        const Text('شركاء فيونا', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 15)),
                      ]),
                    ),
                  ),
                ]),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress});
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(colors: [Fy.primary.withValues(alpha: 0), Fy.primaryLight, Colors.white.withValues(alpha: .8)]).createShader(r);
    canvas.drawArc(r.deflate(4), -math.pi / 2, math.pi * 2 * progress, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
