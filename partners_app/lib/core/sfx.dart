import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';

/// In-app sounds. Notification kinds map to the marketers' own sounds
/// (money stays the admin's money sound); theme / lang are the switches.
class Sfx {
  Sfx._();
  static final _p = AudioPlayer();
  static final _ui = AudioPlayer();
  static final _silent = Platform.environment.containsKey('FLUTTER_TEST');

  static const _byKind = {'reject': 'p_reject', 'review': 'p_review', 'general': 'p_notify',
    'broadcast': 'p_broadcast', 'contract': 'p_contract', 'payout': 'p_payout', 'welcome': 'p_welcome', 'lead': 'p_lead'};

  static Future<void> play(String name) async {
    final file = _byKind[name] ?? name;
    const known = {'money', 'p_reject', 'p_review', 'p_notify', 'p_broadcast', 'p_contract', 'p_payout', 'p_welcome', 'p_lead', 'c_plan', 'c_promo', 'c_event', 'c_news', 'c_reply', 'intro', 'tap', 'pop', 'theme', 'lang'};
    if (!known.contains(file) || _silent) return;
    // The two switches use their own player: they never cut a notification.
    final player = file == 'theme' || file == 'lang' ? _ui : _p;
    try {
      await player.stop();
      await player.play(AssetSource('sounds/$file.wav'), volume: switch (file) {
        'tap' => .35,
        'theme' || 'lang' => .55,
        _ => 1,
      });
    } catch (_) {}
  }
}
