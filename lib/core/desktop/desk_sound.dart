import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import 'desktop_edition.dart';

/// Every interface sound of the computer edition (owner 13-12: «the phone's
/// sounds are far too quiet on the computer, they land after the motion, and
/// some never play»).
///
/// The phone plays its cues at 20–35 % through the phone's own low-latency
/// path; the recordings themselves peak far below full scale. On a computer
/// that came out as a whisper, opened from disk at the moment of each play
/// (late), and a cue whose player was still opening was dropped (missing).
///
/// Here each cue is opened ONCE — a copy raised to a clear level, kept ready
/// in its own player — and a play is only «from the start, go»: it lands with
/// the motion. All cues are made ready shortly after the app starts.
abstract final class DeskSound {
  /// Windows / macOS. (The Linux build used for checks has no sound path.)
  static bool get on {
    if (!DesktopEdition.enabled) return false;
    try {
      return !Platform.isLinux;
    } catch (_) {
      return false;
    }
  }

  /// Peak the raised copy is brought to (of full scale).
  static const _peak = .92;

  /// Never raise a near-silent recording into noise.
  static const _maxGain = 14.0;

  static final Map<String, Future<AudioPlayer?>> _players = {};
  static Future<Directory>? _dir;

  /// The everyday cues, made ready by [warmAll]. The cues of a report or
  /// a reconciliation scene are opened by the scene itself as it starts.
  static const cues = <String>[
    'audio/sound_1.wav',
    'audio/invoice_done.wav',
    'audio/money_in.wav',
    'audio/money_out.wav',
    'audio/product_select.wav',
    'audio/product_alert.wav',
    'audio/barcode_capture.wav',
    'audio/motion_section.wav',
    'audio/theme_to_dark.wav',
    'audio/theme_to_light.wav',
    'audio/language_switch.wav',
    'audio/motion_branch.wav',
    'audio/chat_sent.wav',
    'audio/chat_received.wav',
    'audio/sara_sent.wav',
    'audio/sara_reply.wav',
    'audio/sara_tap.wav',
  ];

  /// How loud a cue plays for the level the phone gives it (its 20–35 %
  /// become 60–70 % of an already raised recording; 1 stays 1): clear, with
  /// the cues still balanced against one another.
  static double level(double phone) =>
      (.5 + phone.clamp(0.0, 1.0) * .6).clamp(.5, 1.0).toDouble();

  /// Long background cues of a motion (theme clouds, language planet): they
  /// last a second or more, so at the level of a short click they were loud
  /// and tiring (owner 14-12). They play at a small fixed share of the
  /// computer's own volume, whatever the phone level asks for — quiet even
  /// when the computer is turned up high.
  static const ambient = <String, double>{
    'audio/theme_to_dark.wav': .10,
    'audio/theme_to_light.wav': .10,
    'audio/language_switch.wav': .12,
  };

  /// Plays [asset] (`audio/x.wav`) now, from its start. [phone] is the level
  /// the phone uses for this cue.
  static Future<void> play(String asset, {double phone = 1}) async {
    if (!on) return;
    try {
      final player = await _ready(asset);
      if (player == null) return;
      await player.setVolume(ambient[asset] ?? level(phone));
      await player.seek(Duration.zero);
      await player.resume();
    } catch (_) {
      // A sound must never interrupt the work.
    }
  }

  /// Opens [assets] ahead of the motion that will play them.
  static Future<void> warm(Iterable<String> assets) async {
    if (!on) return;
    for (final asset in assets) {
      await _ready(asset);
    }
  }

  static bool _warmedAll = false;

  /// After the app has started: every cue opened, one after another, so the
  /// first play of any of them is already on time.
  static void warmAll() {
    if (!on || _warmedAll) return;
    _warmedAll = true;
    Timer(const Duration(seconds: 4), () => unawaited(warm(cues)));
  }

  static Future<void> stop(String asset) async {
    final pending = _players[asset];
    if (pending == null) return;
    try {
      await (await pending)?.stop();
    } catch (_) {}
  }

  static Future<AudioPlayer?> _ready(String asset) =>
      _players[asset] ??= _open(asset);

  static Future<AudioPlayer?> _open(String asset) async {
    AudioPlayer? player;
    try {
      final raised = await _raised(asset);
      player = AudioPlayer(
        playerId: 'fyona_desk_${asset.replaceAll(RegExp('[^a-zA-Z0-9]'), '_')}',
      );
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setSource(
        raised != null ? DeviceFileSource(raised.path) : AssetSource(asset),
      );
      return player;
    } catch (_) {
      // Tried again at the next play, by a new player — only after this one
      // is gone: two with one id closed the program (26-12).
      unawaited(Future<void>(() async {
        try {
          await player?.dispose();
        } catch (_) {}
        _players.remove(asset);
      }));
      return null;
    }
  }

  /// The cue brought to a clear level, as a file of this computer (16-bit
  /// PCM recordings; anything else plays as it is).
  static Future<File?> _raised(String asset) async {
    if (!asset.toLowerCase().endsWith('.wav')) return null;
    try {
      final data = await rootBundle.load('assets/$asset');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final out = raise(bytes);
      if (out == null) return null;
      final dir = await (_dir ??= () async {
        final base = await getApplicationSupportDirectory();
        final d = Directory('${base.path}/desk_sound_v2');
        if (!await d.exists()) await d.create(recursive: true);
        return d;
      }());
      final name = asset.split('/').last;
      final file = File('${dir.path}/${bytes.length}_$name');
      if (!await file.exists() || await file.length() != out.length) {
        await file.writeAsBytes(out, flush: true);
      }
      return file;
    } catch (_) {
      return null;
    }
  }

  /// A 16-bit PCM WAV with its samples scaled so the loudest reaches
  /// [_peak]; null when [wav] is not such a file (pure, for tests).
  static Uint8List? raise(Uint8List wav) {
    if (wav.length < 44) return null;
    final view = ByteData.sublistView(wav);
    String tag(int at) => String.fromCharCodes(wav.sublist(at, at + 4));
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') return null;
    int? bits;
    int? format;
    var at = 12;
    while (at + 8 <= wav.length) {
      final id = tag(at);
      final size = view.getUint32(at + 4, Endian.little);
      final body = at + 8;
      if (id == 'fmt ' && body + 16 <= wav.length) {
        format = view.getUint16(body, Endian.little);
        bits = view.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        if (format != 1 || bits != 16) return null;
        final end = (body + size).clamp(body, wav.length);
        var peak = 0;
        for (var i = body; i + 1 < end; i += 2) {
          final v = view.getInt16(i, Endian.little).abs();
          if (v > peak) peak = v;
        }
        if (peak == 0) return null;
        final gain = (_peak * 32767 / peak).clamp(1.0, _maxGain);
        final out = Uint8List.fromList(wav);
        final o = ByteData.sublistView(out);
        for (var i = body; i + 1 < end; i += 2) {
          final v = (view.getInt16(i, Endian.little) * gain).round();
          o.setInt16(i, v.clamp(-32768, 32767), Endian.little);
        }
        return out;
      }
      at = body + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }
}
