import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// Sara's pictures of the app itself (owner 25-12b: «لا تخترع أشكال… صورة من
/// التطبيق نفسه لمكان الزر، الجزء المطلوب فقط»). The server names a picture
/// and a button; the picture and the button's place come from here, made by
/// tools/sara_shots/build.py from the real app. Nothing is ever drawn.
/// The same file as the users' app (lib/features/ai/…/sara_shots.dart).
class SaraShot {
  const SaraShot({required this.id, required this.title, required this.size, required this.spots,
      this.titleEn = '', this.names = const {}, this.spotsEn = const {}, this.url});
  final String id, title, titleEn;
  final Size size;
  final Map<String, Rect> spots;

  /// The same page in English: its own picture, every button's English name
  /// and place (owner 25-12c). Empty where the page has no English picture.
  final Map<String, String> names;
  final Map<String, Rect> spotsEn;

  /// A picture that comes from the server and not from the app.
  final String? url;

  /// The button's name as this shot lists it, from either language.
  String? named(String name) {
    final want = _norm(name);
    if (want.isEmpty) return null;
    for (final n in spots.keys) {
      if (_norm(n) == want || _norm(names[n] ?? '') == want) return n;
    }
    return null;
  }

  String file({bool english = false}) => 'assets/sara_shots/$id${english ? '_en' : ''}.webp';

  /// The button's place; names match without marks, spaces or «ال» quotes.
  Rect? spot(String name, {bool english = false}) => (english ? spotsEn : spots)[named(name)];

  bool get wide => size.width > 600;

  static String _norm(String s) => s.replaceAll(RegExp(r'''[«»"'*\s]+'''), '').toLowerCase();
}

class SaraShots {
  static Map<String, SaraShot>? _all;
  static Future<Map<String, SaraShot>>? _loading;
  static Map<String, SaraShot>? get ready => _all;

  static Future<Map<String, SaraShot>> load() => _loading ??= () async {
        final out = <String, SaraShot>{};
        try {
          final raw = jsonDecode(await rootBundle.loadString('assets/sara_shots/shots.json')) as Map<String, dynamic>;
          raw.forEach((id, v) {
            final m = v as Map<String, dynamic>;
            out[id] = SaraShot(
              id: id,
              title: '${m['ar']}',
              size: Size((m['w'] as num).toDouble(), (m['h'] as num).toDouble()),
              titleEn: '${m['en'] ?? ''}',
              spots: _rects(m['spots']),
              names: {for (final e in ((m['names'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
              spotsEn: _rects(m['spots_en']),
            );
          });
        } catch (_) {
          // No pictures: the words of the step are shown alone.
        }
        return _all = out;
      }();

  static Map<String, Rect> _rects(dynamic v) => {
        for (final e in ((v as Map?) ?? const {}).entries)
          '${e.key}': Rect.fromLTWH((e.value[0] as num).toDouble(), (e.value[1] as num).toDouble(),
              (e.value[2] as num).toDouble(), (e.value[3] as num).toDouble()),
      };
}

/// The part of the picture worth showing: around the button, never the
/// whole page.
Rect saraShotCrop(SaraShot shot, Rect spot) {
  final page = Offset.zero & shot.size;
  final w = shot.wide ? math.min(shot.size.width, math.max(spot.width + 200, 560.0)) : shot.size.width;
  final h = math.min(shot.size.height, math.max(spot.height + (shot.wide ? 170 : 130), shot.wide ? 320.0 : 210.0));
  final left = (spot.center.dx - w / 2).clamp(0.0, page.width - w);
  final top = (spot.center.dy - h / 2).clamp(0.0, page.height - h);
  return Rect.fromLTWH(left, top, w, h);
}

class SaraShotView extends StatelessWidget {
  const SaraShotView({super.key, required this.id, required this.spot, required this.text, required this.style, required this.direction, this.wordless = false, this.served});
  final String id, spot, text;

  /// The words are already said beside the picture.
  final bool wordless;

  /// The picture the server sent with its place (another app's page).
  final SaraShot? served;
  final TextStyle style;
  final TextDirection direction;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, SaraShot>>(
        future: SaraShots.load(),
        initialData: SaraShots.ready,
        builder: (context, snap) {
          final shot = served ?? snap.data?[id];
          // The picture is in the app's language; a page without an English
          // copy keeps its Arabic one.
          final button = shot?.named(spot);
          final english = Localizations.maybeLocaleOf(context)?.languageCode == 'en' && (shot?.spotsEn.containsKey(button) ?? false);
          final at = shot?.spot(spot, english: english);
          final words = wordless ? '' : (text.isNotEmpty ? text : (english ? shot?.names[button] : null) ?? spot);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (words.isNotEmpty) Text(words, textDirection: direction, style: style),
            if (shot != null && at != null) ...[
              if (words.isNotEmpty) const SizedBox(height: 8),
              _Picture(shot: shot, at: at, english: english),
            ],
          ]);
        },
      );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.shot, required this.at, required this.english});
  final SaraShot shot;
  final bool english;
  final Rect at;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final crop = saraShotCrop(shot, at);
    return Semantics(
      image: true,
      label: english ? shot.titleEn : shot.title,
      child: LayoutBuilder(builder: (context, box) {
        final width = math.min(box.maxWidth, shot.wide ? 560.0 : 340.0);
        final k = width / crop.width;
        final ring = Rect.fromLTWH((at.left - crop.left) * k, (at.top - crop.top) * k, at.width * k, at.height * k)
            .inflate(3)
            .intersect(Rect.fromLTWH(1.5, 1.5, width - 3, crop.height * k - 3));
        return ClipRRect(
          key: ValueKey('sara-shot-${shot.id}'),
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: width,
            height: crop.height * k,
            child: Stack(children: [
              Positioned(
                left: -crop.left * k,
                top: -crop.top * k,
                width: shot.size.width * k,
                height: shot.size.height * k,
                child: shot.url != null
                    ? Image.network(shot.url!, fit: BoxFit.fill, filterQuality: FilterQuality.medium, gaplessPlayback: true,
                        loadingBuilder: (_, child, got) => got == null ? child : ColoredBox(color: dark ? const Color(0xFF23262D) : const Color(0xFFE9ECEF)),
                        errorBuilder: (_, _, _) => ColoredBox(color: dark ? const Color(0xFF23262D) : const Color(0xFFE9ECEF)))
                    : Image.asset(shot.file(english: english), fit: BoxFit.fill, filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
              Positioned.fill(child: CustomPaint(painter: _RingPainter(ring, dark))),
            ]),
          ),
        );
      }),
    );
  }
}

/// The rest of the picture steps back a little and the button stays bright
/// inside a clear ring.
class _RingPainter extends CustomPainter {
  const _RingPainter(this.ring, this.dark);
  final Rect ring;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(ring, const Radius.circular(10));
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(Offset.zero & size)
        ..addRRect(r),
      Paint()..color = Colors.black.withAlpha(82),
    );
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 4.5..color = Colors.white);
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = Fy.primaryLight);
    canvas.drawRRect(
      RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), const Radius.circular(12)),
      Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = (dark ? Colors.white : Colors.black).withAlpha(36),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.ring != ring || old.dark != dark;
}
