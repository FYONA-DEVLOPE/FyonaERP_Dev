import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../localization/app_localizations.dart';
import 'desktop_edition.dart';

/// Notifications while the app is «closed» on the computer (owner 11-12).
///
/// Windows has no push service for the app, so FYONA stays alive in the
/// system tray: closing the window hides it (the tray icon brings it back,
/// «خروج» quits for real), it starts with Windows hidden (`--background`),
/// and the notification poll keeps running every few seconds — the toasts
/// appear immediately, like the phone's pushes.
abstract final class DeskBackground {
  static bool _ready = false;

  /// Sign-in screens on show (owner 13-12): nobody is signed in there, so no
  /// notification is waited for, and ✕ closes FYONA for real — opened again
  /// it starts from a clean sign-in screen instead of the one left behind
  /// with the password still typed.
  static int signInScreens = 0;
  static bool get closesForReal => signInScreens > 0;

  /// How often the computer asks the server for new notifications.
  static const pollInterval = Duration(seconds: 5);

  static Future<void> init() async {
    if (_ready || !DesktopEdition.enabled) return;
    _ready = true;
    try {
      await windowManager.ensureInitialized();
      await windowManager.setTitle('FYONA');
      await windowManager.setPreventClose(true);
      // Below this even the scaled-down layout stops being readable.
      await windowManager.setMinimumSize(const Size(560, 340));
      windowManager.addListener(_WindowEvents());
    } catch (e) {
      debugPrint('desk window: $e');
    }
    try {
      await trayManager.setIcon(
        Platform.isWindows
            ? 'assets/images/tray_icon.ico'
            : 'assets/images/tray_icon.png',
      );
      await trayManager.setToolTip('FYONA');
      await _menu();
      trayManager.addListener(_TrayEvents());
    } catch (e) {
      debugPrint('desk tray: $e');
    }
    if (Platform.isWindows) {
      try {
        launchAtStartup.setup(
          appName: 'FYONA',
          appPath: Platform.resolvedExecutable,
          args: const ['--background'],
        );
        await launchAtStartup.enable();
      } catch (e) {
        debugPrint('desk startup: $e');
      }
    }
  }

  static Future<void> _menu() => trayManager.setContextMenu(
    Menu(
      items: [
        MenuItem(key: 'open', label: AppLocalizations.t('deskTrayOpen')),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: AppLocalizations.t('deskTrayQuit')),
      ],
    ),
  );

  /// Brings the window back (tray click, a tapped notification).
  static Future<void> show() async {
    if (!DesktopEdition.enabled || !_ready) return;
    try {
      await windowManager.show();
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.focus();
    } catch (_) {}
  }

  static Future<void> quit() async {
    try {
      await trayManager.destroy();
    } catch (_) {}
    try {
      await windowManager.setPreventClose(false);
      await windowManager.destroy();
    } catch (_) {
      exit(0);
    }
  }
}

class _WindowEvents with WindowListener {
  @override
  void onWindowClose() {
    if (DeskBackground.closesForReal) {
      unawaited(DeskBackground.quit());
      return;
    }
    // Closing keeps FYONA in the tray so notifications still arrive.
    unawaited(windowManager.hide());
  }
}

class _TrayEvents with TrayListener {
  @override
  void onTrayIconMouseDown() => unawaited(DeskBackground.show());

  @override
  void onTrayIconRightMouseDown() => unawaited(trayManager.popUpContextMenu());

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'open':
        unawaited(DeskBackground.show());
      case 'quit':
        unawaited(DeskBackground.quit());
    }
  }
}
