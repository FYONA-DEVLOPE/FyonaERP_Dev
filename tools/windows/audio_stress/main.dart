// Stress of the Windows sound library, built as its own small program:
//   flutter create --platforms windows t; add audioplayers (and the override);
//   copy this file to t/lib/main.dart; build; run under page heap.
// Does on purpose what closed the program on 26-12: one id twice, a player
// disposed while its file is opening, sources that fail. Writes result.txt
// beside the program and then waits for its window to be closed.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';

Uint8List _tone(double seconds) {
  final n = (44100 * seconds).round();
  final b = ByteData(44 + n * 2);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, 44100, Endian.little);
  b.setUint32(28, 88200, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    b.setInt16(44 + i * 2, (sin(i / 16) * 6000).round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final base = File(Platform.resolvedExecutable).parent.path;
  final out = File('$base/result.txt');
  final lines = <String>[];
  Future<void> say(String s) async {
    lines.add(s);
    await out.writeAsString(lines.join('\n'), flush: true);
  }

  final wav = File('$base/tone.wav')..writeAsBytesSync(_tone(.4));
  final good = DeviceFileSource(wav.path);
  final random = Random(7);

  Future<String> quiet(Future<void> f) async {
    try {
      await f.timeout(const Duration(seconds: 4));
      return 'ok';
    } catch (e) {
      return e.runtimeType.toString();
    }
  }

  Future<String> plays(AudioPlayer p) async {
    final done = Completer<void>();
    final sub = p.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    final opened = await quiet(p.setSource(good));
    if (opened != 'ok') return 'open:$opened';
    await quiet(p.seek(Duration.zero));
    await quiet(p.resume());
    final ended = await quiet(done.future);
    await sub.cancel();
    return ended == 'ok' ? 'PLAYED' : 'end:$ended';
  }

  await runZonedGuarded(() async {
    final first = AudioPlayer(playerId: 'first');
    await first.setReleaseMode(ReleaseMode.stop);
    await say('first: ${await plays(first)}');
    await say('again: ${await plays(first)}');

    final kept = <AudioPlayer>[];
    for (var i = 0; i < 40; i++) {
      final a = AudioPlayer(playerId: 'twice');
      unawaited(quiet(a.setSource(good)));
      await Future<void>.delayed(Duration(milliseconds: random.nextInt(25)));
      final b = AudioPlayer(playerId: 'twice');
      unawaited(quiet(b.setSource(good)));
      unawaited(quiet(a.setSource(good)));
      await Future<void>.delayed(Duration(milliseconds: random.nextInt(25)));
      kept.addAll([a, b]);
    }
    await say('one id twice: 40');

    for (var i = 0; i < 80; i++) {
      final p = AudioPlayer(playerId: 'gone_$i');
      await p.setVolume(.5);
      unawaited(quiet(p.setSource(good)));
      await Future<void>.delayed(Duration(milliseconds: random.nextInt(20)));
      if (i.isEven) unawaited(quiet(p.resume()));
      unawaited(quiet(p.dispose()));
    }
    await say('disposed while opening: 80');

    final bad = AudioPlayer(playerId: 'bad');
    final missing = await quiet(bad.setSource(DeviceFileSource('$base/none.wav')));
    await say('missing file: $missing');
    await say('good after missing: ${await plays(bad)}');

    final last = AudioPlayer(playerId: 'last');
    await last.setReleaseMode(ReleaseMode.stop);
    await say('last: ${await plays(last)}');
    await say('DONE');
  }, (e, _) {});
}
