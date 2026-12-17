import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/sfx.dart';
import '../core/theme.dart';

/// Motion intro: the partners logo exactly as supplied (never redrawn), cut
/// out of its black square (clean edges, no frame). A bordeaux light opens,
/// the logo turns in from depth out of the blur and settles, a light sweep
/// crosses the logo only, the name writes itself, then the app.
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
        backgroundColor: const Color(0xFF0B0708),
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
                // the partners' network: points of light that drift and link up
                Positioned.fill(child: CustomPaint(painter: _NetworkPainter(t: _c.value, show: glow * (1 - out)))),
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
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                  // rotating ring around the logo only
                  Transform.rotate(
                    angle: _c.value * math.pi * 1.2,
                    child: Opacity(
                      opacity: (glow * (1 - name)).clamp(0, 1),
                      child: CustomPaint(size: Size.square(logo * 1.12), painter: _RingPainter(progress: _seg(0, .55))),
                    ),
                  ),
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0012)
                      ..rotateY((1 - rise) * -0.9)
                      ..rotateX((1 - rise) * 0.25)
                      ..scaleByDouble(.7 + .3 * rise, .7 + .3 * rise, 1, 1),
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
                          child: Image.asset('assets/images/partners_logo.png', width: logo, height: logo, fit: BoxFit.contain, filterQuality: FilterQuality.high),
                        ),
                      ),
                    ),
                  ),
                  ]),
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

/// Owner 17-12: a quiet network of marketers behind the logo — points drift
/// outward and join with thin lines as they meet.
class _NetworkPainter extends CustomPainter {
  _NetworkPainter({required this.t, required this.show});
  final double t, show;
  static final _nodes = List.generate(26, (i) {
    final r = math.Random(i * 1543 + 7);
    return (r.nextDouble(), r.nextDouble(), r.nextDouble() * 2 * math.pi, .4 + r.nextDouble() * .6);
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (show <= 0) return;
    final pts = <Offset>[];
    for (final (x, y, a, s) in _nodes) {
      final drift = Offset(math.cos(a), math.sin(a)) * 40 * s * t;
      pts.add(Offset(x * size.width, y * size.height) + drift);
    }
    final line = Paint()..strokeWidth = .8;
    final max = size.shortestSide * .28;
    for (var i = 0; i < pts.length; i++) {
      for (var j = i + 1; j < pts.length; j++) {
        final d = (pts[i] - pts[j]).distance;
        if (d < max) {
          line.color = Fy.primaryLight.withValues(alpha: .28 * (1 - d / max) * show);
          canvas.drawLine(pts[i], pts[j], line);
        }
      }
    }
    for (var i = 0; i < pts.length; i++) {
      final tw = .5 + .5 * math.sin(t * 9 + i);
      canvas.drawCircle(pts[i], 5, Paint()..color = Fy.primary.withValues(alpha: .18 * show * tw));
      canvas.drawCircle(pts[i], 1.8, Paint()..color = Colors.white.withValues(alpha: .7 * show * tw));
    }
  }

  @override
  bool shouldRepaint(_NetworkPainter o) => o.t != t || o.show != show;
}
