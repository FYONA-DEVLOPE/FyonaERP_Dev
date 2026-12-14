import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/backup/presentation/operation_motion.dart' show playMotionSound;
import '../providers/locale_provider.dart';
import 'globe/earth_globe.dart';

/// Target locale of an in-flight language switch, or null when idle.
final languageTransitionProvider = StateProvider<Locale?>((ref) => null);

/// Request a language change with the globe transition. Falls back to an
/// instant switch if anything fails; duplicate requests are ignored.
Future<void> requestLanguageChange(WidgetRef ref, Locale target) async {
  try {
    if (ref.read(languageTransitionProvider) != null) return;
    final current = ref.read(localeProvider);
    if (current.languageCode == target.languageCode) return;
    ref.read(languageTransitionProvider.notifier).state = target;
  } catch (_) {
    try {
      await ref.read(localeProvider.notifier).setLocale(target);
    } catch (_) {}
  }
}

class LanguageTransitionOverlay extends ConsumerStatefulWidget {
  final Widget child;
  const LanguageTransitionOverlay({super.key, required this.child});

  @override
  ConsumerState<LanguageTransitionOverlay> createState() =>
      _LanguageTransitionOverlayState();
}

class _LanguageTransitionOverlayState
    extends ConsumerState<LanguageTransitionOverlay>
    with SingleTickerProviderStateMixin {
  // Space fades in (10%), the planet rests on the current language, pulls
  // back and turns to the new one (26..80%), the new countries light up, and
  // space fades out (last 12%). The locale is applied mid-turn, while the
  // overlay fully covers the rebuild.
  static const _total = Duration(milliseconds: 2500);
  static const _applyAt = Duration(milliseconds: 1250);

  AnimationController? _controller;
  Timer? _fallback;
  Locale? _running;
  bool _fromAr = true;

  @override
  void dispose() {
    _fallback?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  void _start(Locale target) {
    if (_running == target) return;
    _running = target;
    try {
      _fromAr = ref.read(localeProvider).languageCode != 'en';
    } catch (_) {
      _fromAr = target.languageCode != 'en';
    }
    _fallback?.cancel();
    _controller?.dispose();
    _controller = AnimationController(vsync: this, duration: _total);
    _fallback = Timer(const Duration(milliseconds: 3400), _finish);
    unawaited(playMotionSound('audio/language_switch.wav', volume: .55));
    // Rebuild on the new controller: without it the stage would stay on the
    // stopped animation until something else happened to rebuild the app.
    if (mounted) setState(() {});
    _controller!.forward().whenComplete(_finish);
    Future.delayed(_applyAt, () async {
      if (!mounted || _running != target) return;
      try {
        await ref.read(localeProvider.notifier).setLocale(target);
      } catch (_) {}
    });
  }

  void _finish() {
    if (_running == null) return;
    _running = null;
    _fallback?.cancel();
    try {
      ref.read(languageTransitionProvider.notifier).state = null;
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final target = ref.watch(languageTransitionProvider);
    if (target == null) return widget.child;
    if (_running != target) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(target);
      });
    }
    final controller = _controller;
    final toEnglish = target.languageCode == 'en';
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: AnimatedBuilder(
            animation: controller ?? _kStopped,
            builder: (_, __) {
              final v = controller?.value ?? 0.0;
              final veil = Curves.easeOut.transform((v / 0.10).clamp(0.0, 1.0));
              final unVeil =
                  Curves.easeIn.transform(((1.0 - v) / 0.12).clamp(0.0, 1.0));
              final dim = (v < .5 ? veil : unVeil).clamp(0.0, 1.0);
              final seconds = v * _total.inMilliseconds / 1000;
              return Opacity(
                opacity: dim,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -.1),
                      radius: 1.15,
                      colors: [Color(0xFF0C1230), Color(0xFF05060F)],
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      RepaintBoundary(
                        child: CustomPaint(
                          // Computer: a still sky, painted once.
                          painter: DesktopEdition.enabled
                              ? StarFieldPainter(time: 0, shift: 0, lite: true)
                              : StarFieldPainter(
                                  time: seconds,
                                  shift: _spin(v),
                                ),
                        ),
                      ),
                      _SpaceStage(
                        progress: v,
                        seconds: seconds,
                        fromAr: _fromAr,
                        toEnglish: toEnglish,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

const _kStopped = AlwaysStoppedAnimation<double>(0);

/// The turn of the planet from one language to the other: a short pull back,
/// a fast start, then a long soft landing.
double _spin(double v) =>
    const Interval(0.26, 0.80, curve: Cubic(.55, 0, .08, 1)).transform(v);

/// Where the planet looks while a language is shown: the Arab world, or the
/// North Atlantic between North America and the British Isles.
const _arabLon = 26.0, _arabLat = 21.0;
const _englishLon = -64.0, _englishLat = 43.0;

class _SpaceStage extends StatelessWidget {
  final double progress;
  final double seconds;
  final bool fromAr;
  final bool toEnglish;

  const _SpaceStage({
    required this.progress,
    required this.seconds,
    required this.fromAr,
    required this.toEnglish,
  });

  @override
  Widget build(BuildContext context) {
    final v = progress;
    final enter =
        const Interval(0.0, 0.16, curve: Curves.easeOutCubic).transform(v);
    final pull =
        const Interval(0.16, 0.27, curve: Curves.easeOut).transform(v);
    final spin = _spin(v);
    final spinRaw = ((v - 0.26) / 0.54).clamp(0.0, 1.0);
    final sourceGlow =
        1 - const Interval(0.28, 0.46, curve: Curves.easeIn).transform(v);
    final targetGlow =
        const Interval(0.60, 0.80, curve: Curves.easeOut).transform(v);
    final arrival = ((v - 0.72) / 0.20).clamp(0.0, 1.0);
    final outT =
        const Interval(0.30, 0.44, curve: Curves.easeIn).transform(v);
    final inT =
        const Interval(0.58, 0.78, curve: Curves.easeOutBack).transform(v);

    // The planet always turns eastwards, the long way round: 270° of travel
    // gives the move its sweep whichever language it leaves.
    final fromLon = fromAr ? _arabLon : _englishLon;
    final fromLat = fromAr ? _arabLat : _englishLat;
    final toLat = fromAr ? _englishLat : _arabLat;
    final travel = fromAr ? 270.0 : 90.0 + 360.0;
    final lon = fromLon - 9 * pull * (1 - spin) + travel * spin;
    final lat = fromLat + (toLat - fromLat) * spin;
    final scale =
        (.86 + .14 * enter) * (1 - .09 * math.sin(math.pi * spinRaw));

    final l10n = AppLocalizations.of(context);
    return LayoutBuilder(builder: (context, box) {
      final side = math.min(box.maxWidth, box.maxHeight * .62);
      final globe = side.clamp(180.0, DesktopEdition.enabled ? 300.0 : 400.0);
      return Center(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            key: const ValueKey('lang_transition_card'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Transform.scale(
                scale: scale,
                child: SizedBox(
                  key: const ValueKey('lang_globe'),
                  width: globe,
                  height: globe,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: EarthGlobePainter(
                        lon: lon,
                        lat: lat,
                        arabGlow: fromAr ? sourceGlow : targetGlow,
                        englishGlow: fromAr ? targetGlow : sourceGlow,
                        time: seconds,
                        arrival: arrival,
                        lite: DesktopEdition.enabled,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 52,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    _LangPill(
                      arabic: fromAr,
                      slide: -18 * outT,
                      opacity: (1 - outT) * enter,
                      scale: 1 - .12 * outT,
                    ),
                    _LangPill(
                      arabic: !fromAr,
                      slide: 18 * (1 - inT),
                      opacity: inT,
                      scale: .88 + .12 * inT,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              // Explicit direction + no decoration: the caption must render
              // as plain text on every device, never with system underlines.
              Opacity(
                opacity: enter,
                child: Text(
                  l10n.translate('languageSwitching'),
                  textDirection:
                      toEnglish ? TextDirection.ltr : TextDirection.rtl,
                  textAlign: TextAlign.center,
                  softWrap: true,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                    decoration: TextDecoration.none,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// One language side: mini flag + language name in a glassy pill.
class _LangPill extends StatelessWidget {
  final bool arabic;
  final double slide;
  final double opacity;
  final double scale;

  const _LangPill({
    required this.arabic,
    required this.slide,
    required this.opacity,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, slide),
        child: Transform.scale(
          scale: scale.clamp(0.0, 1.2),
          child: Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(20),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFFD27A).withAlpha(120)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomPaint(
                  painter:
                      arabic ? _SaudiFlagPainter() : _UsaFlagPainter(),
                  size: const Size(34, 24),
                ),
                const SizedBox(width: 7),
                Text(
                  arabic ? 'العربية' : 'English',
                  textDirection: arabic
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    decoration: TextDecoration.none,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SaudiFlagPainter extends CustomPainter {
  /// The Shahada is painted as real text — there is no flag image asset in the
  /// bundle — fitted to ~86% of the flag width on a single line.
  static const String _shahada = 'لا إله إلا الله محمد رسول الله';

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.drawRRect(
        rrect, Paint()..color = const Color(0xFF006C35));
    canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withAlpha(90));

    var fontSize = size.height * 0.30;
    var text = _layout(fontSize, size.width * 0.86);
    while (text.didExceedMaxLines && fontSize > 5) {
      fontSize *= 0.9;
      text = _layout(fontSize, size.width * 0.86);
    }
    text.paint(
      canvas,
      Offset(
        (size.width - text.width) / 2,
        size.height * 0.34 - text.height / 2,
      ),
    );

    // The sword under the script: horizontal blade, tip on the left, hilt on
    // the right, exactly as the real flag draws it.
    final sword = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = Colors.white;
    final y = size.height * 0.70;
    canvas.drawLine(
        Offset(size.width * 0.24, y), Offset(size.width * 0.80, y), sword);
    final tip = Path()
      ..moveTo(size.width * 0.24, y)
      ..quadraticBezierTo(size.width * 0.18, y, size.width * 0.13,
          size.height * 0.61);
    canvas.drawPath(tip, sword);
    canvas.drawLine(
      Offset(size.width * 0.80, size.height * 0.63),
      Offset(size.width * 0.80, size.height * 0.77),
      sword,
    );
  }

  TextPainter _layout(double fontSize, double maxWidth) {
    return TextPainter(
      text: TextSpan(
        text: _shahada,
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: fontSize,
          height: 1.0,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 1,
    )..layout(maxWidth: maxWidth);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _UsaFlagPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const stripes = 13;
    final stripeH = size.height / stripes;
    for (var i = 0; i < stripes; i++) {
      canvas.drawRect(
        Rect.fromLTWH(0, i * stripeH, size.width, stripeH + 0.5),
        Paint()
          ..color = i.isEven
              ? const Color(0xFFB31942)
              : Colors.white,
      );
    }
    final cantonW = size.width * 0.42;
    final cantonH = stripeH * 7;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, cantonW, cantonH),
      Paint()..color = const Color(0xFF0A3161),
    );
    final star = Paint()..color = Colors.white;
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 5; col++) {
        canvas.drawCircle(
          Offset(
            cantonW * (0.12 + 0.19 * col),
            cantonH * (0.14 + 0.24 * row),
          ),
          1.6,
          star,
        );
      }
    }
    final border = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.drawRRect(
        border,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withAlpha(90));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

