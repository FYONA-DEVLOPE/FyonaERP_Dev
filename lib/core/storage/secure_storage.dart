import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

final secureStorageProvider = Provider<SecureStorageService>((ref) {
  return SecureStorageService();
});

class SecureStorageService {
  final FlutterSecureStorage _storage;

  SecureStorageService({FlutterSecureStorage? storage, bool? apple})
      : _storage = storage ?? const FlutterSecureStorage(),
        _appleOverride = apple;

  /// Tests only: behave as on iPhone.
  final bool? _appleOverride;

  static const _tokenKey = 'auth_token';
  static const _refreshTokenKey = 'refresh_token';
  static const _userKey = 'user_data';
  static const _themeKey = 'theme_mode';
  static const _localeKey = 'locale';

  // The saved sign-in on iPhone (owner 21-12b: "the session is lost when I
  // leave the app and come back"). The keychain's default protection lets an
  // item be read only while the phone is UNLOCKED. The app is also started
  // by the system in the background (a sync wake-up, a notification) while
  // the phone is locked: the sign-in could not be read there, the app
  // decided nobody was signed in, and the user met the login screen when he
  // opened it. The sign-in is now kept readable after the first unlock
  // since the phone started — still encrypted, still on this device only.
  static const _apple = IOSOptions(accessibility: KeychainAccessibility.first_unlock);
  static const _mac = MacOsOptions(accessibility: KeychainAccessibility.first_unlock);
  bool get _isApple => _appleOverride ?? (!kIsWeb && (Platform.isIOS || Platform.isMacOS));
  final _moved = <String>{};

  /// Reads a sign-in value. A value saved by an older version (readable only
  /// while unlocked) is moved to the new protection the first time it is
  /// read. A keychain that cannot be read right now THROWS: the caller must
  /// not take that for "signed out".
  Future<String?> _readAuth(String key) async {
    if (!_isApple) return _storage.read(key: key);
    final v = await _storage.read(key: key, iOptions: _apple, mOptions: _mac);
    if (v != null) {
      _moved.add(key);
      return v;
    }
    final old = await _storage.read(key: key);
    if (old == null) return null;
    try {
      await _storage.delete(key: key);
      await _storage.write(key: key, value: old, iOptions: _apple, mOptions: _mac);
      _moved.add(key);
    } catch (_) {
      // Could not move it now: put it back as it was and try next time.
      try {
        await _storage.write(key: key, value: old);
      } catch (_) {}
    }
    return old;
  }

  Future<void> _writeAuth(String key, String value) async {
    if (!_isApple) return _storage.write(key: key, value: value);
    if (!_moved.contains(key)) {
      // An older copy with the old protection would refuse the new one.
      try {
        await _storage.delete(key: key);
      } catch (_) {}
    }
    try {
      await _storage.write(key: key, value: value, iOptions: _apple, mOptions: _mac);
    } catch (_) {
      await _storage.delete(key: key, iOptions: _apple, mOptions: _mac);
      await _storage.write(key: key, value: value, iOptions: _apple, mOptions: _mac);
    }
    _moved.add(key);
  }

  Future<void> _deleteAuth(String key) async {
    if (_isApple) {
      try {
        await _storage.delete(key: key, iOptions: _apple, mOptions: _mac);
      } catch (_) {}
    }
    await _storage.delete(key: key);
  }

  // ── Token ──
  Future<void> saveToken(String token) => _writeAuth(_tokenKey, token);

  Future<String?> getToken() => _readAuth(_tokenKey);

  Future<void> deleteToken() => _deleteAuth(_tokenKey);

  // ── Refresh Token ──
  Future<void> saveRefreshToken(String token) => _writeAuth(_refreshTokenKey, token);

  Future<String?> getRefreshToken() => _readAuth(_refreshTokenKey);

  Future<void> deleteRefreshToken() => _deleteAuth(_refreshTokenKey);

  // ── User Data ──
  Future<void> saveUserData(String userData) => _writeAuth(_userKey, userData);

  Future<String?> getUserData() => _readAuth(_userKey);

  Future<void> deleteUserData() => _deleteAuth(_userKey);

  // ── Theme Mode ──
  Future<void> saveThemeMode(String mode) async {
    await _storage.write(key: _themeKey, value: mode);
  }

  Future<String?> getThemeMode() async {
    return await _storage.read(key: _themeKey);
  }

  // ── Locale ──
  Future<void> saveLocale(String locale) async {
    await _storage.write(key: _localeKey, value: locale);
  }

  Future<String?> getLocale() async {
    return await _storage.read(key: _localeKey);
  }

  // ── Clear Auth Only (keeps biometric and other settings) ──
  Future<void> clearAll() async {
    await _deleteAuth(_tokenKey);
    await _deleteAuth(_refreshTokenKey);
    await _deleteAuth(_userKey);
    await _storage.delete(key: _themeKey);
    await _storage.delete(key: _localeKey);
  }
}
