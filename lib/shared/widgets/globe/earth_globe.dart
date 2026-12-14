import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'world_outline.dart';

/// One coastline ring on the unit sphere (x right, y up, z towards the
/// viewer when the globe is centred on longitude 0).
class _Ring {
  final int group; // 0 land, 1 Arabic-speaking, 2 English-speaking
  final int tone; // 0 green, 1 arid, 2 tundra, 3 ice
  final Float32List xyz;
  const _Ring(this.group, this.tone, this.xyz);
}

class _Cloud {
  final double x, y, z, size, alpha;
  const _Cloud(this.x, this.y, this.z, this.size, this.alpha);
}

double _hash(int index, int salt) {
  var h = (index * 2654435761 + salt * 40503) & 0x7fffffff;
  h ^= h >> 13;
  h = (h * 1274126177) & 0x7fffffff;
  return (h % 10000) / 10000.0;
}

const _rad = math.pi / 180;

List<_Ring>? _ringsCache;
List<_Ring> get _rings => _ringsCache ??= _decodeRings();

List<_Ring> _decodeRings() {
  final out = <_Ring>[];
  const d = kWorldOutline;
  var i = 0;
  while (i + 3 <= d.length) {
    final group = d[i], tone = d[i + 1], n = d[i + 2];
    i += 3;
    final xyz = Float32List(n * 3);
    for (var p = 0; p < n; p++) {
      final lon = d[i + p * 2] / 100 * _rad;
      final lat = d[i + p * 2 + 1] / 100 * _rad;
      final c = math.cos(lat);
      xyz[p * 3] = c * math.sin(lon);
      xyz[p * 3 + 1] = math.sin(lat);
      xyz[p * 3 + 2] = c * math.cos(lon);
    }
    i += n * 2;
    out.add(_Ring(group, tone, xyz));
  }
  return out;
}

List<_Cloud>? _cloudCache;
List<_Cloud> get _clouds => _cloudCache ??= _makeClouds();

/// Weather systems: clusters of soft puffs, denser around the equator belt
/// and the two mid-latitude storm tracks, as on the real planet.
List<_Cloud> _makeClouds() {
  final out = <_Cloud>[];
  const systems = 54;
  for (var s = 0; s < systems; s++) {
    final lon = _hash(s, 11) * 360 - 180;
    final band = s % 3;
    final lat = band == 0
        ? (_hash(s, 12) - .5) * 24
        : (band == 1 ? 44 : -46) + (_hash(s, 13) - .5) * 26;
    final puffs = 4 + (_hash(s, 14) * 5).floor();
    final stretch = 6 + _hash(s, 15) * 16;
    final slope = (_hash(s, 16) - .5) * .9;
    for (var p = 0; p < puffs; p++) {
      final along = (p / (puffs - 1) - .5) * stretch;
      final pl = (lon + along + (_hash(s * 31 + p, 17) - .5) * 3) * _rad;
      final pa =
          (lat + along * slope + (_hash(s * 31 + p, 18) - .5) * 4) * _rad;
      final c = math.cos(pa);
      out.add(_Cloud(
        c * math.sin(pl),
        math.sin(pa),
        c * math.cos(pl),
        .055 + _hash(s * 31 + p, 19) * .075,
        .30 + _hash(s * 31 + p, 20) * .40,
      ));
    }
  }
  return out;
}

/// The planet seen from space, centred on ([lon], [lat]) in degrees, with the
/// Arabic-speaking and English-speaking countries lit by [arabGlow] /
/// [englishGlow] (0..1). [time] (seconds) drives the cloud drift and the
/// pulse of the lit countries.
class EarthGlobePainter extends CustomPainter {
  final double lon;
  final double lat;
  final double arabGlow;
  final double englishGlow;
  final double time;

  /// 0..1 — a gold ring leaving the planet when the new language lands.
  final double arrival;

  EarthGlobePainter({
    required this.lon,
    required this.lat,
    required this.arabGlow,
    required this.englishGlow,
    required this.time,
    this.arrival = 0,
    this.lite = false,
  });

  /// The computer's version (owner 14-12: the planet stuttered there): no
  /// blurred glows and half the cloud puffs — the costly parts on a weak
  /// graphics chip — the planet, its countries and its turn are the same.
  final bool lite;

  static const _gold = Color(0xFFFFE08A);
  static const _goldDeep = Color(0xFFFFB627);
  static const _tones = [
    Color(0xFF3E7C48),
    Color(0xFF8F8A5C),
    Color(0xFF8AA088),
    Color(0xFFEFF4F8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2 * .80;
    if (r <= 4) return;
    final disc = Rect.fromCircle(center: center, radius: r);

    // Atmosphere: a soft blue halo breathing just outside the limb.
    final halo = Rect.fromCircle(center: center, radius: r * 1.24);
    canvas.drawCircle(
      center,
      r * 1.24,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0x004FA8FF),
            Color(0x004FA8FF),
            Color(0x8C58B4FF),
            Color(0x333C8CFF),
            Color(0x00204CFF),
          ],
          stops: [0, .76, .812, .90, 1],
        ).createShader(halo),
    );

    final cl = math.cos(lon * _rad), sl = math.sin(lon * _rad);
    final cp = math.cos(lat * _rad), sp = math.sin(lat * _rad);

    canvas.save();
    canvas.clipPath(Path()..addOval(disc));

    // Ocean, lit from the upper left.
    canvas.drawRect(
      disc,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.42, -.48),
          radius: 1.15,
          colors: [
            Color(0xFF4EA3E6),
            Color(0xFF1F6DBE),
            Color(0xFF0E3F86),
            Color(0xFF061F52),
          ],
          stops: [0, .35, .7, 1],
        ).createShader(disc),
    );

    // Land.
    final land = List<Path>.generate(4, (_) => Path());
    final arab = Path();
    final english = Path();
    for (final ring in _rings) {
      final path = ring.group == 1
          ? arab
          : ring.group == 2
              ? english
              : null;
      _project(ring.xyz, center, r, cl, sl, cp, sp, land[ring.tone], path);
    }
    for (var t = 0; t < 4; t++) {
      canvas.drawPath(land[t], Paint()..color = _tones[t]);
    }
    final coast = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.5, r * .004)
      ..color = const Color(0x40FFFFFF);
    for (var t = 0; t < 3; t++) {
      canvas.drawPath(land[t], coast);
    }

    // Clouds drift a little faster than the ground turns.
    _paintClouds(canvas, center, r, cp, sp);

    // Day / night: the far side falls into shadow, the limb darkens.
    canvas.drawRect(
      disc,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.50, -.55),
          radius: 1.32,
          colors: [
            Color(0x00000008),
            Color(0x00000008),
            Color(0x9900030F),
            Color(0xE600020A),
          ],
          stops: [0, .46, .82, 1],
        ).createShader(disc),
    );
    // Sun glint on the water.
    canvas.drawRect(
      disc,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.44, -.50),
          radius: .42,
          colors: [Color(0x47FFFFFF), Color(0x00FFFFFF)],
        ).createShader(disc),
    );

    // The countries of the language, lit in gold above the shadow.
    final pulse = .86 + .14 * math.sin(time * 5.2);
    _paintLit(canvas, arab, arabGlow, pulse, r);
    _paintLit(canvas, english, englishGlow, pulse, r);

    // Air seen edge-on: a thin bright rim inside the limb.
    canvas.drawRect(
      disc,
      Paint()
        ..shader = const RadialGradient(
          colors: [
            Color(0x0062B8FF),
            Color(0x0062B8FF),
            Color(0x5962B8FF),
            Color(0xB3A9DCFF),
          ],
          stops: [0, .80, .955, 1],
        ).createShader(disc),
    );
    canvas.restore();

    if (arrival > 0 && arrival < 1) {
      final e = Curves.easeOutCubic.transform(arrival);
      canvas.drawCircle(
        center,
        r * (1.0 + .34 * e),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .022 * (1 - e) + .6
          ..color = _gold.withValues(alpha: .75 * (1 - e))
          ..maskFilter = lite ? null : MaskFilter.blur(BlurStyle.normal, 1 + 5 * e),
      );
    }
  }

  void _paintLit(Canvas canvas, Path path, double glow, double pulse, double r) {
    if (glow <= .01) return;
    final a = glow.clamp(0.0, 1.0);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = r * (lite ? .028 : .07)
        ..color = _goldDeep.withValues(alpha: .85 * a * pulse)
        ..maskFilter = lite ? null : MaskFilter.blur(BlurStyle.normal, r * .06),
    );
    canvas.drawPath(
      path,
      Paint()..color = Color.lerp(_goldDeep, _gold, pulse)!.withValues(alpha: .96 * a),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = math.max(.8, r * .008)
        ..color = const Color(0xFFFFF4D6).withValues(alpha: .95 * a),
    );
  }

  static final _puff = const RadialGradient(
    colors: [Color(0xFFFFFFFF), Color(0xB3FFFFFF), Color(0x00FFFFFF)],
    stops: [0, .45, 1],
  ).createShader(Rect.fromCircle(center: Offset.zero, radius: 1));

  void _paintClouds(Canvas canvas, Offset c, double r, double cp, double sp) {
    final drift = (lon + time * 4.0) * _rad;
    final cl = math.cos(drift), sl = math.sin(drift);
    final paint = Paint()..shader = _puff;
    var index = 0;
    for (final k in _clouds) {
      if (lite && (index++).isOdd) continue;
      final x = k.x * cl - k.z * sl;
      final z1 = k.x * sl + k.z * cl;
      final y = k.y * cp - z1 * sp;
      final z = k.y * sp + z1 * cp;
      if (z <= .06) continue;
      final fade = ((z - .06) / .35).clamp(0.0, 1.0);
      paint.color = Colors.white.withValues(alpha: k.alpha * fade);
      final rad = k.size * r;
      canvas.save();
      canvas.translate(c.dx + x * r, c.dy - y * r);
      // Foreshortened towards the limb, like anything lying on a sphere.
      final dist = math.sqrt(x * x + y * y);
      if (dist > .001) canvas.rotate(math.atan2(-y, x));
      canvas.scale(rad * (.35 + .65 * z), rad);
      canvas.drawCircle(Offset.zero, 1, paint);
      canvas.restore();
    }
  }

  /// Adds one ring to [into] (and to [also], the language path, when given).
  /// Points on the far side are pushed onto the limb so a country crossing
  /// the horizon is cut cleanly by the disc.
  static void _project(Float32List xyz, Offset c, double r, double cl,
      double sl, double cp, double sp, Path into, Path? also) {
    final n = xyz.length ~/ 3;
    final px = Float32List(n), py = Float32List(n);
    var visible = false;
    for (var i = 0; i < n; i++) {
      final bx = xyz[i * 3], by = xyz[i * 3 + 1], bz = xyz[i * 3 + 2];
      var x = bx * cl - bz * sl;
      final z1 = bx * sl + bz * cl;
      var y = by * cp - z1 * sp;
      final z = by * sp + z1 * cp;
      if (z >= 0) {
        visible = true;
      } else {
        final len = math.sqrt(x * x + y * y);
        if (len > 1e-6) {
          x /= len;
          y /= len;
        }
      }
      px[i] = c.dx + x * r;
      py[i] = c.dy - y * r;
    }
    if (!visible) return;
    void add(Path p) {
      p.moveTo(px[0], py[0]);
      for (var i = 1; i < n; i++) {
        p.lineTo(px[i], py[i]);
      }
      p.close();
    }

    add(into);
    if (also != null) add(also);
  }

  @override
  bool shouldRepaint(covariant EarthGlobePainter old) =>
      old.lon != lon ||
      old.lat != lat ||
      old.arabGlow != arabGlow ||
      old.englishGlow != englishGlow ||
      old.time != time ||
      old.arrival != arrival;
}

/// Deep space behind the planet: a faint galactic haze and stars that
/// twinkle and slide a little as the planet turns ([shift] 0..1).
class StarFieldPainter extends CustomPainter {
  final double time;
  final double shift;

  StarFieldPainter({required this.time, required this.shift, this.lite = false});

  /// Computer: fewer stars and no blurred halos; given a fixed [time] and
  /// [shift] the sky is painted once and kept.
  final bool lite;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.75, -.6),
          radius: 1.0,
          colors: [Color(0x38305CC8), Color(0x00305CC8)],
        ).createShader(rect),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(.8, .7),
          radius: .95,
          colors: [Color(0x2E9A2046), Color(0x009A2046)],
        ).createShader(rect),
    );

    final count = lite ? 110 : (w * h / 5200).clamp(90, 320).toInt();
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final depth = .25 + .75 * _hash(i, 3);
      final x = ((_hash(i, 1) + shift * .09 * depth) % 1.0) * w;
      final y = _hash(i, 2) * h;
      final twinkle =
          .55 + .45 * math.sin(time * (1.6 + 3.2 * _hash(i, 4)) + _hash(i, 5) * 6.28);
      final big = _hash(i, 6) > .93;
      final radius = big ? 1.5 + _hash(i, 7) * .9 : .45 + depth * .75;
      final tint = _hash(i, 8);
      final color = tint > .8
          ? const Color(0xFFFFE2B8)
          : tint < .25
              ? const Color(0xFFBFD8FF)
              : Colors.white;
      final a = (.35 + .65 * depth) * twinkle;
      if (big) {
        paint
          ..maskFilter = lite ? null : const MaskFilter.blur(BlurStyle.normal, 3)
          ..color = color.withValues(alpha: .45 * a);
        canvas.drawCircle(Offset(x, y), radius * 2.6, paint);
        paint
          ..maskFilter = null
          ..strokeWidth = .7
          ..color = color.withValues(alpha: .55 * a);
        final arm = radius * 3.4 * twinkle;
        canvas.drawLine(Offset(x - arm, y), Offset(x + arm, y), paint);
        canvas.drawLine(Offset(x, y - arm), Offset(x, y + arm), paint);
      }
      paint
        ..maskFilter = null
        ..color = color.withValues(alpha: a);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant StarFieldPainter old) =>
      old.time != time || old.shift != shift;
}
