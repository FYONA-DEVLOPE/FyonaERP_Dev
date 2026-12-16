import 'package:audioplayers/audioplayers.dart';

/// In-app sounds: the same files as the notification channels.
class Sfx {
  Sfx._();
  static final _p = AudioPlayer();

  static Future<void> play(String name) async {
    const known = {'money', 'reject', 'review', 'intro', 'tap', 'pop'};
    if (!known.contains(name)) return;
    try {
      await _p.stop();
      await _p.play(AssetSource('sounds/$name.wav'), volume: name == 'tap' ? .35 : 1);
    } catch (_) {}
  }
}
