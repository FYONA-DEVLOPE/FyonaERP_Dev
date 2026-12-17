import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/prefs.dart';
import '../core/session.dart';
import '../core/settings_state.dart';
import '../core/sfx.dart';
import '../core/theme.dart';

/// Owner 17-12: the theme changes with a motion — the new colour spreads from
/// the finger in a circle (black flowing into white, white into black) with
/// a soft sound; the language changes with a turning globe whose flag swaps
/// (Saudi ↔ American) and its own soft sound.
///
/// Sits above every page (MaterialApp.builder): it photographs the old look,
/// switches, and uncovers the new one.
class SwitchFxHost extends ConsumerStatefulWidget {
  const SwitchFxHost({super.key, required this.child});
  final Widget child;

  static SwitchFxHostState? of(BuildContext context) => context.findAncestorStateOfType<SwitchFxHostState>();

  @override
  ConsumerState<SwitchFxHost> createState() => SwitchFxHostState();
}

class SwitchFxHostState extends ConsumerState<SwitchFxHost> with TickerProviderStateMixin {
  final _shot = GlobalKey();
  late final AnimationController _theme = AnimationController(vsync: this, duration: const Duration(milliseconds: 950));
  late final AnimationController _lang = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  ui.Image? _old;
  Offset _origin = Offset.zero;
  bool _toDark = true;
  String? _from, _to;
  bool _busy = false;

  @override
  void dispose() {
    _theme.dispose();
    _lang.dispose();
    _old?.dispose();
    super.dispose();
  }

  /// Light ↔ dark, opening from [origin] (global position of the tap).
  Future<void> toggleTheme([Offset? origin]) async {
    if (_busy) return;
    final dark = ref.read(darkProvider);
    final size = MediaQuery.sizeOf(context);
    _origin = origin ?? Offset(size.width - 40, 60);
    _toDark = !dark;
    HapticFeedback.mediumImpact();
    Sfx.play('theme');
    ui.Image? img;
    try {
      final b = _shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b != null && !b.debugNeedsPaint) {
        img = await b.toImage(pixelRatio: math.min(2.0, MediaQuery.devicePixelRatioOf(context)));
      }
    } catch (_) {}
    _busy = true;
    setState(() {
      _old?.dispose();
      _old = img;
    });
    Prefs.dark = !dark;
    ref.read(darkProvider.notifier).state = !dark;
    if (img != null) {
      await _theme.forward(from: 0);
    }
    if (!mounted) return;
    setState(() {
      _old?.dispose();
      _old = null;
    });
    _busy = false;
  }

  /// Arabic ↔ English: the globe turns, the flag changes, the app follows.
  Future<void> switchLanguage(String to) async {
    final from = ref.read(localeProvider);
    if (from == to || _busy) return;
    _busy = true;
    HapticFeedback.selectionClick();
    Sfx.play('lang');
    setState(() {
      _from = from;
      _to = to;
    });
    _lang.forward(from: 0);
    await Future<void>.delayed(const Duration(milliseconds: 620));
    Prefs.language = to;
    ref.read(localeProvider.notifier).state = to;
    if (ref.read(sessionProvider).stage != Stage.signedOut) {
      ref.read(apiProvider).put('/partners/me/locale', {'locale': to}).catchError((_) => null); // notifications in this language
    }
    await _lang.forward();
    if (!mounted) return;
    setState(() {
      _from = null;
      _to = null;
    });
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      RepaintBoundary(key: _shot, child: widget.child),
      if (_old != null)
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _theme,
              builder: (context, _) => CustomPaint(
                painter: _RevealPainter(image: _old!, origin: _origin, t: Curves.easeInOutCubic.transform(_theme.value), toDark: _toDark),
              ),
            ),
          ),
        ),
      if (_from != null && _to != null)
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _lang,
            builder: (context, _) => _GlobeOverlay(t: _lang.value, from: _from!, to: _to!),
          ),
        ),
    ]);
  }
}

/// The old look, with a growing hole where the new one shows; the hole's
/// edge is a soft band mixing both colours.
class _RevealPainter extends CustomPainter {
  _RevealPainter({required this.image, required this.origin, required this.t, required this.toDark});
  final ui.Image image;
  final Offset origin;
  final double t;
  final bool toDark;

  @override
  void paint(Canvas canvas, Size size) {
    final far = [Offset.zero, Offset(size.width, 0), Offset(0, size.height), Offset(size.width, size.height)]
        .map((c) => (c - origin).distance)
        .reduce(math.max);
    final r = far * t * 1.08;
    final dst = Offset.zero & size;
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.saveLayer(dst, Paint());
    canvas.drawImageRect(image, src, dst, Paint()..filterQuality = FilterQuality.medium);
    // hole: fully clear inside, feathered at the edge
    final feather = 46.0;
    canvas.drawCircle(
      origin,
      r + feather,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..shader = ui.Gradient.radial(origin, r + feather, [Colors.black, Colors.black, Colors.transparent],
            [0, (r / (r + feather)).clamp(0.0, 1.0), 1]),
    );
    canvas.restore();
    // a thin glowing ring at the front of the wave
    if (t > 0 && t < 1) {
      canvas.drawCircle(
        origin,
        r + feather * .4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = (toDark ? Fy.primaryLight : Colors.white).withValues(alpha: .55 * (1 - t)),
      );
    }
  }

  @override
  bool shouldRepaint(_RevealPainter o) => o.t != t || o.image != image;
}

/// Blurred veil, a turning globe and the flag that changes.
class _GlobeOverlay extends StatelessWidget {
  const _GlobeOverlay({required this.t, required this.from, required this.to});
  final double t;
  final String from, to;

  static String flag(String lang) => lang == 'en' ? '🇺🇸' : '🇸🇦';

  @override
  Widget build(BuildContext context) {
    final inOut = t < .2 ? t / .2 : (t > .82 ? (1 - t) / .18 : 1.0);
    final swap = ((t - .35) / .3).clamp(0.0, 1.0);
    final spin = Curves.easeInOutCubic.transform(t) * math.pi * 2.4;
    return IgnorePointer(
      child: Opacity(
        opacity: inOut.clamp(0.0, 1.0),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 9 * inOut, sigmaY: 9 * inOut),
          child: Container(
            color: Colors.black.withValues(alpha: .38 * inOut),
            alignment: Alignment.center,
            child: Transform.scale(
              scale: .85 + .15 * Curves.easeOutBack.transform(inOut.clamp(0.0, 1.0)),
              child: SizedBox(
                width: 190,
                height: 190,
                child: Stack(alignment: Alignment.center, children: [
                  CustomPaint(size: const Size.square(190), painter: _GlobePainter(spin)),
                  // old flag turns away, new flag turns in
                  Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, .002)
                      ..rotateY(swap < .5 ? swap * math.pi : (swap - 1) * math.pi),
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 18)],
                      ),
                      alignment: Alignment.center,
                      child: Text(swap < .5 ? flag(from) : flag(to), style: const TextStyle(fontSize: 44, height: 1.1)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlobePainter extends CustomPainter {
  _GlobePainter(this.spin);
  final double spin;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 4;
    final sphere = Paint()
      ..shader = ui.Gradient.radial(c + Offset(-r * .35, -r * .4), r * 1.4,
          [const Color(0xFF3B82F6), const Color(0xFF1E3A8A), const Color(0xFF0B1437)], [0, .6, 1]);
    canvas.drawCircle(c, r, sphere);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = Colors.white.withValues(alpha: .35);
    // latitudes
    for (var i = -2; i <= 2; i++) {
      final y = c.dy + r * i / 3;
      final w = math.sqrt(math.max(0, r * r - (y - c.dy) * (y - c.dy)));
      canvas.drawOval(Rect.fromCenter(center: Offset(c.dx, y), width: w * 2, height: w * .28), line);
    }
    // meridians, turning
    for (var k = 0; k < 6; k++) {
      final a = spin + k * math.pi / 6;
      final w = (r * math.cos(a)).abs() * 2;
      canvas.drawOval(Rect.fromCenter(center: c, width: w, height: r * 2), line);
    }
    // a soft light
    canvas.drawCircle(c + Offset(-r * .4, -r * .45), r * .5,
        Paint()..shader = ui.Gradient.radial(c + Offset(-r * .4, -r * .45), r * .5, [Colors.white.withValues(alpha: .28), Colors.transparent]));
    canvas.restore();
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.white.withValues(alpha: .5));
  }

  @override
  bool shouldRepaint(_GlobePainter o) => o.spin != spin;
}

/// The two switches together: language (flag + name) and light/dark.
class LanguageThemeRow extends ConsumerWidget {
  const LanguageThemeRow({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final dark = ref.watch(darkProvider);
    if (compact) {
      // Owner 17-12c (sign-in screen): two small icons in the corner, not a
      // wide bar across the top.
      final p = context.fy;
      final other = lang == 'en' ? 'ar' : 'en';
      Widget chip({required Key key, required Widget child, void Function(TapUpDetails)? onTapUp, required String tip}) => Tooltip(
            message: tip,
            child: GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              onTapUp: onTapUp,
              child: Container(
                height: 34,
                constraints: const BoxConstraints(minWidth: 34),
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(99), border: Border.all(color: p.border)),
                child: child,
              ),
            ),
          );
      return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        chip(
          key: ValueKey('lang-$other'),
          tip: other == 'en' ? 'English' : 'العربية',
          onTapUp: (_) => SwitchFxHost.of(context)?.switchLanguage(other),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.language_rounded, size: 16, color: p.text2),
            const SizedBox(width: 5),
            Text(other == 'en' ? 'EN' : 'ع',
                style: TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w800, fontSize: 12.5, height: 1.2, color: p.text)),
          ]),
        ),
        const SizedBox(width: 8),
        chip(
          key: const ValueKey('theme-switch'),
          tip: dark ? 'Light' : 'Dark',
          onTapUp: (d) => SwitchFxHost.of(context)?.toggleTheme(d.globalPosition),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: .6, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
            child: Icon(dark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                key: ValueKey(dark), size: 17, color: dark ? const Color(0xFFCBD5E1) : const Color(0xFFD97706)),
          ),
        ),
      ]);
    }
    return Row(children: [
      Expanded(child: LanguageSwitch(lang: lang)),
      const SizedBox(width: 10),
      ThemeSwitch(dark: dark),
    ]);
  }
}

class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key, required this.lang});
  final String lang;

  @override
  Widget build(BuildContext context) {
    final p = context.fy;
    final en = lang == 'en';
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.border)),
      child: LayoutBuilder(builder: (_, box) {
        final half = box.maxWidth / 2;
        return Stack(children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            left: (en ? 1 : 0) * half,
            top: 0,
            bottom: 0,
            width: half,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: const LinearGradient(colors: [Fy.primaryLight, Fy.primaryDark]),
                boxShadow: [BoxShadow(color: Fy.primary.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 3))],
              ),
            ),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              for (final (code, flag, name) in const [('ar', '🇸🇦', 'العربية'), ('en', '🇺🇸', 'English')])
                Expanded(
                  child: GestureDetector(
                    key: ValueKey('lang-$code'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => SwitchFxHost.of(context)?.switchLanguage(code),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(flag, style: const TextStyle(fontSize: 19, height: 1.15)),
                      const SizedBox(width: 7),
                      AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 250),
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: lang == code ? Colors.white : p.text2,
                        ),
                        child: Text(name),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        ]);
      }),
    );
  }
}

/// Day / night switch: a sun that becomes a moon, a sky that darkens.
class ThemeSwitch extends StatelessWidget {
  const ThemeSwitch({super.key, required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const ValueKey('theme-switch'),
      onTapUp: (d) => SwitchFxHost.of(context)?.toggleTheme(d.globalPosition),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
        width: 86,
        height: 48,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark ? const [Color(0xFF1E1B3A), Color(0xFF0B0A1A)] : const [Color(0xFF7DD3FC), Color(0xFF38BDF8)],
          ),
          border: Border.all(color: dark ? const Color(0xFF3B3566) : const Color(0xFFBAE6FD)),
        ),
        child: Stack(children: [
          // stars at night
          AnimatedOpacity(
            duration: const Duration(milliseconds: 400),
            opacity: dark ? 1 : 0,
            child: const Padding(
              padding: EdgeInsets.only(left: 10, top: 6),
              child: Text('✦  ·\n ·  ✦', style: TextStyle(color: Colors.white70, fontSize: 8, height: 1.3)),
            ),
          ),
          AnimatedAlign(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutBack,
            alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 450),
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark ? const Color(0xFFE5E7EB) : const Color(0xFFFCD34D),
                boxShadow: [BoxShadow(color: (dark ? Colors.white : const Color(0xFFF59E0B)).withValues(alpha: .5), blurRadius: 12)],
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 380),
                transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: .5, end: 1.0).animate(a), child: ScaleTransition(scale: a, child: c)),
                child: Icon(dark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
                    key: ValueKey(dark), size: 22, color: dark ? const Color(0xFF4B5563) : const Color(0xFFB45309)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
