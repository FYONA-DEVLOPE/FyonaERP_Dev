import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/currencies.dart';
import '../core/format.dart';
import '../core/l10n.dart';
import '../core/theme.dart';

/// Owner 17-12: a reward from the administration opens as a gift — the box
/// lid lifts, light and confetti spread, the amount (flag + currency) and the
/// thanks message appear.
Future<void> showGift(BuildContext context, {required double amount, required String currency, String message = ''}) {
  HapticFeedback.heavyImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'gift',
    barrierColor: Colors.black.withValues(alpha: .72),
    transitionDuration: const Duration(milliseconds: 380),
    transitionBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: c)),
    pageBuilder: (_, _, _) => _GiftView(amount: amount, currency: currency, message: message),
  );
}

class _GiftView extends ConsumerStatefulWidget {
  const _GiftView({required this.amount, required this.currency, required this.message});
  final double amount;
  final String currency, message;
  @override
  ConsumerState<_GiftView> createState() => _GiftViewState();
}

class _GiftViewState extends ConsumerState<_GiftView> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700))..forward();
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();
  final _bits = List.generate(46, (i) {
    final r = math.Random(i * 7919);
    return (r.nextDouble() * 2 * math.pi, .5 + r.nextDouble() * .5, r.nextInt(5), r.nextDouble());
  });

  @override
  void dispose() {
    _open.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ar = ref.watch(localeProvider) != 'en';
    return Material(
      type: MaterialType.transparency,
      child: Center(
        child: SizedBox(
          width: 330,
          child: AnimatedBuilder(
            animation: Listenable.merge([_open, _loop]),
            builder: (context, _) {
              final t = _open.value;
              final lid = Curves.easeOutBack.transform(((t - .1) / .35).clamp(0.0, 1.0));
              final burst = Curves.easeOutCubic.transform(((t - .3) / .7).clamp(0.0, 1.0));
              final show = Curves.easeOut.transform(((t - .45) / .45).clamp(0.0, 1.0));
              return Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                  height: 230,
                  width: 330,
                  child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
                    // rays turning behind
                    Transform.rotate(
                      angle: _loop.value * 2 * math.pi,
                      child: Opacity(
                        opacity: burst * .9,
                        child: CustomPaint(size: const Size.square(300), painter: _Rays()),
                      ),
                    ),
                    // confetti
                    for (final (a, sp, c, d) in _bits)
                      Transform.translate(
                        offset: Offset(math.cos(a), math.sin(a)) * (150 * sp * burst) + Offset(0, 60 * burst * burst * d),
                        child: Opacity(
                          opacity: (1 - burst * .6).clamp(0.0, 1.0) * (burst > 0 ? 1 : 0),
                          child: Transform.rotate(
                            angle: a + burst * 6,
                            child: Container(width: 7, height: 12, decoration: BoxDecoration(color: _colors[c], borderRadius: BorderRadius.circular(2))),
                          ),
                        ),
                      ),
                    // box
                    Positioned(
                      bottom: 18,
                      child: Container(
                        width: 120,
                        height: 92,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Fy.primaryLight, Fy.primaryDark]),
                          boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .5), blurRadius: 24, offset: const Offset(0, 10))],
                        ),
                        child: Center(child: Container(width: 22, color: const Color(0xFFF6D27A))),
                      ),
                    ),
                    // lid, lifting and tilting
                    Positioned(
                      bottom: 104 + 70 * lid,
                      child: Transform.rotate(
                        angle: -.45 * lid,
                        child: Opacity(
                          opacity: (1 - (lid - .6).clamp(0.0, 1.0) * 2.5).clamp(0.0, 1.0),
                          child: Container(
                            width: 136,
                            height: 26,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              gradient: const LinearGradient(colors: [Color(0xFFD0254A), Fy.primary]),
                            ),
                            child: Center(child: Container(width: 22, color: const Color(0xFFF6D27A))),
                          ),
                        ),
                      ),
                    ),
                    // the amount rising out of the box
                    Positioned(
                      bottom: 60 + 110 * show,
                      child: Opacity(
                        opacity: show,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: [BoxShadow(color: const Color(0xFFF6D27A).withValues(alpha: .7), blurRadius: 30)],
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(flagOf(widget.currency), style: const TextStyle(fontSize: 24)),
                            const SizedBox(width: 8),
                            Text(fmtMoney(widget.amount * show, widget.currency), textDirection: TextDirection.ltr,
                                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Fy.primary)),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),
                Opacity(
                  opacity: show,
                  child: Transform.translate(
                    offset: Offset(0, 20 * (1 - show)),
                    child: Container(
                      width: 330,
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                      decoration: BoxDecoration(color: context.fy.surface, borderRadius: BorderRadius.circular(24)),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(ref.tr('giftTitle'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text(currencyName(widget.currency, ar), style: TextStyle(color: context.fy.text2, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 12),
                        Text(widget.message.isEmpty ? ref.tr('giftThanks') : '«${widget.message}»',
                            textAlign: TextAlign.center, style: const TextStyle(fontSize: 15.5, height: 1.6, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            style: FilledButton.styleFrom(backgroundColor: Fy.primary, padding: const EdgeInsets.symmetric(vertical: 13),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(ref.tr('giftClose'), style: const TextStyle(fontWeight: FontWeight.w900)),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

const _colors = [Color(0xFFF6D27A), Fy.primaryLight, Colors.white, Color(0xFF34D399), Color(0xFF60A5FA)];

class _Rays extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final p = Paint()..color = const Color(0xFFF6D27A).withValues(alpha: .16);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + math.cos(a - .1) * size.width / 2, c.dy + math.sin(a - .1) * size.width / 2)
        ..lineTo(c.dx + math.cos(a + .1) * size.width / 2, c.dy + math.sin(a + .1) * size.width / 2)
        ..close();
      canvas.drawPath(path, p);
    }
    canvas.drawCircle(c, 70, Paint()..shader = RadialGradient(colors: [const Color(0xFFF6D27A).withValues(alpha: .45), Colors.transparent]).createShader(Rect.fromCircle(center: c, radius: 70)));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
