import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small persisted settings (language, theme, last data) and the tokens
/// (secure storage only).
class Prefs {
  Prefs._();
  static late SharedPreferences _p;
  static const _secure = FlutterSecureStorage();

  static Future<void> init() async => _p = await SharedPreferences.getInstance();

  static String get language => _p.getString('lang') ?? 'ar';
  static set language(String v) => _p.setString('lang', v);

  /// Gifts already shown full-screen (owner 17-12).
  static Set<String> get seenGifts => (_p.getStringList('gifts_seen') ?? const []).toSet();
  static void seeGift(String id) => _p.setStringList('gifts_seen', [...seenGifts.take(50), id]);

  static bool get dark => _p.getBool('dark') ?? true;
  static set dark(bool v) => _p.setBool('dark', v);

  /// Last screen data, so an offline start still shows the balances.
  static Map<String, dynamic>? cached(String key) {
    final s = _p.getString('cache:$key');
    if (s == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(s) as Map);
    } catch (_) {
      return null;
    }
  }

  static void cache(String key, Map<String, dynamic> v) => _p.setString('cache:$key', jsonEncode(v));

  static Future<void> clearCache() async {
    for (final k in _p.getKeys().where((k) => k.startsWith('cache:')).toList()) {
      await _p.remove(k);
    }
  }

  static Future<String?> read(String k) => _secure.read(key: k);
  static Future<void> write(String k, String? v) => v == null ? _secure.delete(key: k) : _secure.write(key: k, value: v);
}
