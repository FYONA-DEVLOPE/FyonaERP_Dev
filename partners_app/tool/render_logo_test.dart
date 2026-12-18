// Renders the drawn mark into the files that cannot draw it themselves: the
// Android launcher icons and the picture used by the PDF report.
//   LOGO_OUT=<dir> flutter test tool/render_logo_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_partners/widgets/logo.dart';

Future<void> _png(String path, int px, {required Color main, Color? bg, double inset = 0}) async {
  final r = ui.PictureRecorder();
  final c = Canvas(r);
  if (bg != null) c.drawRect(Rect.fromLTWH(0, 0, px.toDouble(), px.toDouble()), Paint()..color = bg);
  c.translate(px * inset, px * inset);
  paintPartnersLogo(c, Size.square(px * (1 - 2 * inset)), main: main);
  final img = await r.endRecording().toImage(px, px);
  File(path).writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
}

void main() {
  testWidgets('render', (t) async {
    final out = Platform.environment['LOGO_OUT'];
    if (out == null) return;
    await t.runAsync(() async {
      await _png('$out/dark.png', 512, main: Colors.white, bg: const Color(0xFF0B0B0D), inset: .14);
      await _png('$out/light.png', 512, main: logoInk, bg: const Color(0xFFE8EBEF), inset: .14);
      if (Platform.environment['LOGO_WRITE'] == '1') {
        const sizes = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
        for (final e in sizes.entries) {
          await _png('android/app/src/main/res/mipmap-${e.key}/ic_launcher.png', e.value, main: Colors.white, bg: const Color(0xFF0B0B0D), inset: .15);
        }
        // on paper (the PDF report): the dark-ink mark, no background
        await _png('assets/images/partners_logo.png', 720, main: logoInk);
      }
    });
  });
}
