import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';

/// Sara's pictures of the app itself (owner 25-12b: «لا تخترع أشكال… صورة من
/// التطبيق نفسه لمكان الزر، الجزء المطلوب فقط»). The server names a picture
/// and a button; the picture and the button's place come from here, made by
/// tools/sara_shots/build.py from the real app. Nothing is ever drawn.
class SaraShot {
  const SaraShot({required this.id, required this.title, required this.size, required this.spots});
  final String id, title;
  final Size size;
  final Map<String, Rect> spots;

  /// The button's place; names match without marks, spaces or «ال» quotes.
  Rect? spot(String name) {
    final want = _norm(name);
    if (want.isEmpty) return null;
    for (final e in spots.entries) {
      if (_norm(e.key) == want) return e.value;
    }
    return null;
  }

  bool get wide => size.width > 600;

  static String _norm(String s) => s.replaceAll(RegExp(r'''[«»"'*\s]+'''), '');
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
              spots: {
                for (final e in (m['spots'] as Map<String, dynamic>).entries)
                  e.key: Rect.fromLTWH((e.value[0] as num).toDouble(), (e.value[1] as num).toDouble(),
                      (e.value[2] as num).toDouble(), (e.value[3] as num).toDouble()),
              },
            );
          });
        } catch (_) {
          // No pictures: the words of the step are shown alone.
        }
        return _all = out;
      }();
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
  const SaraShotView({super.key, required this.id, required this.spot, required this.text, required this.style, required this.direction, this.wordless = false});
  final String id, spot, text;

  /// The words are already said beside the picture.
  final bool wordless;
  final TextStyle style;
  final TextDirection direction;

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, SaraShot>>(
        future: SaraShots.load(),
        initialData: SaraShots.ready,
        builder: (context, snap) {
          final shot = snap.data?[id];
          final at = shot?.spot(spot);
          final words = wordless ? '' : (text.isNotEmpty ? text : spot);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (words.isNotEmpty) Text(words, textDirection: direction, style: style),
            if (shot != null && at != null) ...[
              if (words.isNotEmpty) const SizedBox(height: 8),
              _Picture(shot: shot, at: at),
            ],
          ]);
        },
      );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.shot, required this.at});
  final SaraShot shot;
  final Rect at;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final crop = saraShotCrop(shot, at);
    return Semantics(
      image: true,
      label: shot.title,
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
                child: Image.asset('assets/sara_shots/${shot.id}.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium,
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
    canvas.drawRRect(r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = AppColors.primary);
    canvas.drawRRect(
      RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), const Radius.circular(12)),
      Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = (dark ? Colors.white : Colors.black).withAlpha(36),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.ring != ring || old.dark != dark;
}

/// One reply as the messages it is shown in: the words, then every picture
/// with its own short line, one message after the other.
List<String> saraMessageParts(String text) {
  if (!text.contains(':::')) return [text];
  final parts = <String>[];
  final words = <String>[];
  void flush() {
    final t = words.join('\n').trim();
    if (t.isNotEmpty) parts.add(t);
    words.clear();
  }

  var inShots = false;
  for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
    final raw = line.trim();
    final open = RegExp(r'^:{3,}\s*screen\b\s*(.*)$', caseSensitive: false).firstMatch(raw);
    if (open != null) {
      inShots = true;
      final title = open[1]!.replaceAll('**', '').trim();
      if (words.every((w) => w.trim().isEmpty) && parts.isEmpty && title.isNotEmpty) words.add('**$title**');
      flush();
      continue;
    }
    if (inShots) {
      if (raw.isEmpty) continue;
      if (raw.startsWith('|') && raw.endsWith('|') && raw.length > 2) {
        if (!RegExp(r'^[|:\-\s]+$').hasMatch(raw)) parts.add(':::screen\n$raw\n:::');
        continue;
      }
      inShots = false;
      if (RegExp(r'^:{3,}$').hasMatch(raw)) continue;
    }
    words.add(line);
  }
  flush();
  return parts.isEmpty ? [text] : parts;
}
