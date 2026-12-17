import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/sfx.dart';
import '../core/theme.dart';

/// Opening motion (owner 17-12c: tidier). One calm sequence on a still
/// background, everything on the same centre line: a soft bordeaux light
/// opens, the logo (exactly as supplied, never redrawn) fades in and settles,
/// a single thin ring closes around it once, one light crosses the logo, the
/// name and its line appear underneath, then the app.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, required this.onDone});
  final VoidCallback onDone;
  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));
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
    // Medium: about 44% of the width, never larger than 200.
    final logo = math.min(size.shortestSide * .44, 200.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _c.value > .45 ? _finish() : null,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0708),
        body: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final light = _seg(0, .4);
            final show = _seg(.06, .42);
            final ring = _seg(.14, .6, Curves.easeInOutCubic);
            final ringOut = _seg(.6, .78);
            final sweep = _seg(.46, .7, Curves.easeInOut);
            final name = _seg(.52, .74);
            final sub = _seg(.64, .84);
            final out = _seg(.92, 1, Curves.easeIn);
            // The stack fills the whole screen (it used to shrink to its
            // content and sit in the corner): everything is centred.
            return Opacity(
              opacity: 1 - out,
              child: Stack(fit: StackFit.expand, alignment: Alignment.center, children: [
                // one still, soft light behind everything
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, -.12),
                        radius: .95,
                        colors: [
                          Fy.primary.withValues(alpha: .34 * light),
                          Fy.primaryDark.withValues(alpha: .12 * light),
                          Colors.black.withValues(alpha: 0),
                        ],
                        stops: const [0, .5, 1],
                      ),
                    ),
                  ),
                ),
                Center(child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.center, children: [
                  SizedBox.square(
                    dimension: logo * 1.3,
                    child: Stack(alignment: Alignment.center, children: [
                      Opacity(
                        opacity: (1 - ringOut).clamp(0, 1),
                        child: CustomPaint(size: Size.square(logo * 1.3), painter: _RingPainter(progress: ring)),
                      ),
                      Opacity(
                        opacity: show,
                        child: Transform.scale(
                          scale: .9 + .1 * show,
                          child: ShaderMask(
                            blendMode: BlendMode.srcATop,
                            shaderCallback: (r) => LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              stops: [sweep - .15, sweep, sweep + .15].map((x) => x.clamp(0.0, 1.0)).toList(),
                              colors: [Colors.transparent, Colors.white.withValues(alpha: sweep > 0 && sweep < 1 ? .3 : 0), Colors.transparent],
                            ).createShader(r),
                            child: Image.asset('assets/images/partners_logo.png', width: logo, height: logo, fit: BoxFit.contain, filterQuality: FilterQuality.high),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  Opacity(
                    opacity: name,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - name)),
                      child: const Text('FYONA PARTNERS',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 21, letterSpacing: 4.5)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: 64 * name,
                    height: 2.5,
                    decoration: BoxDecoration(color: Fy.primary, borderRadius: BorderRadius.circular(9)),
                  ),
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: sub,
                    child: const Text('شركاء فيونا',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 14.5)),
                  ),
                ])),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// A single thin ring that closes once around the logo.
class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress});
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final r = Offset.zero & size;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = Fy.primaryLight.withValues(alpha: .75);
    canvas.drawArc(r.deflate(3), -math.pi / 2, math.pi * 2 * progress, false, p);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress;
}
