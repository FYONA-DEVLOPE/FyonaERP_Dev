import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// The app installs its own new version (owner 17-12): the downloaded and
/// checked APK goes to Android's package installer from inside the app —
/// never through the browser. Android asks «Update?» once; after the
/// update the app reopens by itself on the new version.
class ApkInstaller {
  ApkInstaller._();
  static const _ch = MethodChannel('fyona/apk_installer');
  static final _status = StreamController<Map<String, String>>.broadcast();
  static bool _listening = false;

  /// confirm (Android's window is up) · done · cancelled · failed.
  static Stream<Map<String, String>> get status {
    if (!_listening) {
      _listening = true;
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'status' && call.arguments is Map) {
          _status.add({for (final e in (call.arguments as Map).entries) '${e.key}': '${e.value}'});
        }
      });
    }
    return _status.stream;
  }

  /// Android 8+: the owner of the phone allows «install unknown apps» for
  /// this app once.
  static Future<bool> canInstall() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openSettings() async {
    try {
      await _ch.invokeMethod('openSettings');
    } catch (_) {}
  }

  /// Hands the file to the installer. Null when started, else the reason.
  static Future<String?> install(String path) async {
    status; // make sure the answers are heard
    try {
      await _ch.invokeMethod('install', {'path': path});
      return null;
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    } catch (e) {
      return '$e';
    }
  }
}
