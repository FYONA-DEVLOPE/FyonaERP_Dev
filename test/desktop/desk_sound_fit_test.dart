// Computer (owner 13-12): clear sounds, and a window of any size keeps every
// button on screen.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_keys.dart';
import 'package:fyona_flutter/core/desktop/desk_sound.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';

Uint8List _wav(List<int> samples, {int bits = 16}) {
  final data = ByteData(44 + samples.length * 2);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, 22050, Endian.little);
  data.setUint32(28, 44100, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, bits, Endian.little);
  tag(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

List<int> _samples(Uint8List wav) {
  final view = ByteData.sublistView(wav);
  return [for (var i = 44; i + 1 < wav.length; i += 2) view.getInt16(i, Endian.little)];
}

void main() {
  test('a quiet recording is raised to a clear level, its shape kept', () {
    // «sara_tap» peaks at 3 % of full scale on the phone.
    final out = DeskSound.raise(_wav([0, 1000, -2000, 500]))!;
    final s = _samples(out);
    expect(s[2], lessThan(-27000), reason: 'the loudest sample is near full scale');
    expect(s[2], greaterThanOrEqualTo(-32768));
    expect(s[0], 0);
    expect(s[1] / s[2], closeTo(-.5, .01));
    expect(s[3] / s[2], closeTo(-.25, .01));
  });

  test('an already loud recording is never clipped or lowered', () {
    final out = DeskSound.raise(_wav([32767, -32768, 100]))!;
    expect(_samples(out), [32767, -32768, 100]);
  });

  test('silence and other formats are left alone', () {
    expect(DeskSound.raise(_wav([0, 0, 0])), isNull);
    expect(DeskSound.raise(_wav([1, 2], bits: 8)), isNull);
    expect(DeskSound.raise(Uint8List.fromList(List.filled(60, 7))), isNull);
  });

  test('the phone\'s quiet levels become clear ones, still in order', () {
    expect(DeskSound.level(.2), closeTo(.62, .001));
    expect(DeskSound.level(.32), greaterThan(DeskSound.level(.2)));
    expect(DeskSound.level(1), 1);
    expect(DeskSound.on, isFalse, reason: 'phones and tests keep their own players');
  });

  test('a window at or above the smallest layout is drawn as laid out', () {
    expect(DeskFit.scaleFor(const Size(1366, 768)), 1);
    expect(DeskFit.scaleFor(const Size(1000, 600)), 1);
    expect(DeskFit.scaleFor(const Size(500, 600)), .5);
    expect(DeskFit.scaleFor(const Size(1000, 300)), .5);
  });

  testWidgets('a small window lays the app out whole and draws it smaller', (tester) async {
    DesktopEdition.debugOverride = true;
    addTearDown(() => DesktopEdition.debugOverride = null);
    tester.view.physicalSize = const Size(600, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Size? laidOut;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DeskFit(child: child!),
      home: Builder(builder: (context) {
        laidOut = MediaQuery.sizeOf(context);
        // A button in the far corner of the layout: off a 600×400 window
        // unless the layout is drawn to fit it.
        return Align(
          alignment: Alignment.bottomRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: const SizedBox(key: Key('corner'), width: 80, height: 40),
          ),
        );
      }),
    ));
    expect(laidOut!.width, closeTo(1000, .5));
    expect(laidOut!.height, closeTo(666.7, .5));
    final corner = tester.getRect(find.byKey(const Key('corner')));
    expect(corner.right, lessThanOrEqualTo(600.01));
    expect(corner.bottom, lessThanOrEqualTo(400.01));
    await tester.tap(find.byKey(const Key('corner')));
    expect(taps, 1, reason: 'the button is still reachable by the mouse');

    tester.view.physicalSize = const Size(1400, 800);
    await tester.pump();
    expect(laidOut, const Size(1400, 800));
  });
}
