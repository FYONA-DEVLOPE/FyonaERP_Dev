import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'sfx.dart';
import 'theme.dart';

/// Public Firebase identifiers of the FYONA project (no secret: sending
/// needs the server's key). Owner 17-12: com.fyona.partners is registered in
/// Firebase, so the app has its own identity (it borrowed the admin app's
/// until 1.0.4).
const _fbAndroid = FirebaseOptions(
  apiKey: 'AIzaSyDhNHwaUCXdc-hKVmlQdVEzqrSYn21nbfM',
  appId: String.fromEnvironment('PARTNERS_FIREBASE_APP_ID', defaultValue: '1:1008683392214:android:7ea1211bd37f76722afd77'),
  messagingSenderId: '1008683392214',
  projectId: 'fyonaerp',
);

/// What this device is called when its token is given to the server.
/// «android2» = an Android token made under the app's own Firebase identity:
/// the server then drops the same marketer's tokens made under the borrowed
/// one («android»), which would otherwise ring a second time.
String get _platformName => Platform.isAndroid ? 'android2' : Platform.operatingSystem;

/// Channel per sound (the server picks it per notification kind). Owner
/// 17-12: the marketers have their own sounds (money stays the admin's);
/// Android never changes a channel's sound, so the new ones are «_v2».
const kChannels = {
  'money': ('partners_money', 'العمولات والتحويلات', Importance.max, 'money'),
  'reject': ('partners_reject_v2', 'الرفض', Importance.high, 'p_reject'),
  'review': ('partners_review_v2', 'قيد المراجعة', Importance.high, 'p_review'),
  'general': ('partners_general_v2', 'إشعارات FYONA Partners', Importance.high, 'p_notify'),
  // Owner 17-12c: one calm sound of its own per kind of notice.
  'broadcast': ('partners_broadcast', 'رسائل الإدارة', Importance.high, 'p_broadcast'),
  'contract': ('partners_contract', 'تجديد الاتفاقية', Importance.high, 'p_contract'),
  'payout': ('partners_payout', 'طلبات الصرف', Importance.high, 'p_payout'),
  'welcome': ('partners_welcome', 'اعتماد الحساب', Importance.high, 'p_welcome'),
  // Owner 21-12b: merchants sent by the administration — a soft sound of their own.
  'lead': ('partners_lead', 'طلبات التفعيل', Importance.max, 'p_lead'),
  // Owner 24-12c: «مركز الإدارة والمراقبة» — calm sounds of its own.
  'c_plan': ('partners_centre_plan', 'مركز الإدارة: الخطط التسويقية', Importance.high, 'c_plan'),
  'c_promo': ('partners_centre_promo', 'مركز الإدارة: العروض الترويجية', Importance.high, 'c_promo'),
  'c_event': ('partners_centre_event', 'مركز الإدارة: الفعاليات والورش', Importance.high, 'c_event'),
  'c_news': ('partners_centre_news', 'مركز الإدارة: الأخبار والإعلانات', Importance.high, 'c_news'),
  'c_reply': ('partners_centre_reply', 'مركز الإدارة: ردود الإدارة', Importance.defaultImportance, 'c_reply'),
};
const _oldChannels = ['partners_reject', 'partners_review', 'partners_general'];

@pragma('vm:entry-point')
Future<void> _background(RemoteMessage m) async {
  // The system shows notification messages itself (with the channel's sound).
}

/// A tapped local notification's payload: the push data as JSON (older
/// builds sent only the kind).
Map<String, dynamic> _payload(String? raw) {
  if (raw == null || raw.isEmpty) return const {};
  try {
    final d = jsonDecode(raw);
    if (d is Map) return {for (final e in d.entries) '${e.key}': e.value};
  } catch (_) {}
  return {'payload': raw};
}

class Push {
  Push._();
  static final instance = Push._();

  final _local = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  bool get ready => _ready;

  /// When the last push reached the open app (the shell's own look-up stays
  /// quiet right after one, so nothing rings twice).
  DateTime? lastArrival;
  String? _token;

  /// The app listens to this: a tapped or arriving notification.
  final events = StreamController<Map<String, dynamic>>.broadcast();

  bool get _supported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void>? _initing;

  /// One setup only: every caller waits for the same one (the app start and
  /// a sign-in used to race, and the loser silently skipped registering).
  Future<void> init() {
    if (!_supported || _ready) return Future.value();
    return _initing ??= _init().whenComplete(() {
      if (!_ready) _initing = null; // failed: the next call tries again
    });
  }

  Future<void> _init() async {
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestSoundPermission: false, requestBadgePermission: false),
        ),
        onDidReceiveNotificationResponse: (r) => events.add({'tap': true, ..._payload(r.payload)}),
      );
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      for (final id in _oldChannels) {
        try {
          await android?.deleteNotificationChannel(channelId: id);
        } catch (_) {}
      }
      for (final e in kChannels.entries) {
        await android?.createNotificationChannel(AndroidNotificationChannel(
          e.value.$1,
          e.value.$2,
          importance: e.value.$3,
          sound: RawResourceAndroidNotificationSound(e.value.$4),
          playSound: true,
          ledColor: Fy.primary,
          enableLights: true,
        ));
      }
      if (Platform.isAndroid) {
        await Firebase.initializeApp(options: _fbAndroid);
      } else {
        await Firebase.initializeApp(); // iOS: GoogleService-Info.plist of the app
      }
      FirebaseMessaging.onBackgroundMessage(_background);
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: true, sound: true, badge: true);
      FirebaseMessaging.onMessage.listen(_foreground);
      FirebaseMessaging.onMessageOpenedApp.listen((m) => events.add({'tap': true, ...m.data}));
      final first = await FirebaseMessaging.instance.getInitialMessage();
      if (first != null) Future.delayed(const Duration(milliseconds: 900), () => events.add({'tap': true, ...first.data}));
      _ready = true;
    } catch (e) {
      debugPrint('push init: $e');
    }
  }

  /// While the app is open Android shows nothing by itself: show it with the
  /// same channel (its sound), and refresh the screens.
  void _foreground(RemoteMessage m) {
    final sound = m.data['sound']?.toString() ?? 'general';
    lastArrival = DateTime.now();
    events.add({'arrived': true, ...m.data});
    if (Platform.isAndroid) {
      final ch = kChannels[sound] ?? kChannels['general']!;
      _local.show(
        id: m.hashCode & 0x7fffffff,
        title: m.notification?.title ?? m.data['title']?.toString(),
        body: m.notification?.body ?? m.data['body']?.toString(),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(ch.$1, ch.$2,
              importance: ch.$3, priority: Priority.high, color: Fy.primary,
              styleInformation: BigTextStyleInformation(m.notification?.body ?? '')),
        ),
        // The whole data (a gift's amount, currency, number…) so a tap can
        // open the right page.
        payload: jsonEncode(m.data),
      );
    } else {
      Sfx.play(sound); // iOS shows the banner itself; the sound plays here too
    }
  }

  Future<String?> token() async {
    if (!_ready) return null;
    try {
      return _token ??= await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  /// Ask permission once signed in, then give the device token to the server.
  bool _listening = false;

  Future<void> register(Ref ref) async {
    // A few tries: a phone that just woke up may have no network yet.
    for (final wait in const [0, 4, 20, 60]) {
      if (wait > 0) await Future<void>.delayed(Duration(seconds: wait));
      if (await _registerOnce(ref)) return;
    }
  }

  Future<bool> _registerOnce(Ref ref) async {
    await init();
    if (!_ready) return false;
    try {
      await FirebaseMessaging.instance.requestPermission(alert: true, sound: true, badge: true);
      if (Platform.isAndroid) {
        await _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      }
      _token = null; // always ask Firebase (a cached token may be stale)
      final t = await token();
      if (t == null) return false;
      await ref.read(apiProvider).post('/partners/devices', {'token': t, 'platform': _platformName});
      if (!_listening) {
        _listening = true;
        FirebaseMessaging.instance.onTokenRefresh.listen((t) {
          _token = t;
          ref.read(apiProvider).post('/partners/devices', {'token': t, 'platform': _platformName}).catchError((_) => null);
        });
      }
      return true;
    } catch (e) {
      debugPrint('push register: $e');
      return false;
    }
  }
}

/// Bumps whenever a notification arrives: screens watching it reload.
final pushTickProvider = StreamProvider<Map<String, dynamic>>((ref) => Push.instance.events.stream);

Color soundColor(String s) => switch (s) {
      'money' => Fy.success,
      'gift' => Fy.success,
      'reject' => Fy.danger,
      'review' => Fy.warning,
      'contract' => Fy.warning,
      'welcome' => Fy.success,
      'broadcast' => Fy.primary,
      'lead' => Fy.primary,
      _ => Fy.info,
    };
