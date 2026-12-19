import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/database/repositories/settings_repository.dart';
import '../../../../core/network/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/offline/offline_guard.dart';
import '../../../../core/services/interfaces/all_services.dart';
import '../../data/models/notification_models.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';

class NotificationServiceImpl implements NotificationService {
  final ApiClient? apiClient;
  final SettingsRepository? localRepo;
  int? userId;

  NotificationServiceImpl({this.apiClient, this.localRepo, this.userId});

  /// Account whose server list the device mirror belongs to (the signed-in
  /// user's id). Without it nothing is mirrored or read: one account's
  /// notifications never appear in another account on the same device.
  String? accountKey;

  static const _legacyPurgedKey = 'notif_mirror_legacy_purged_v1';
  static String mirrorKey(String account) => 'notif_mirror_v2_$account';

  /// Offline mirror = an exact COPY of the server's last answer for this
  /// account (same ids, same fields), replaced on every answer. It used to
  /// INSERT every fetched row again on each refresh (no server id, no
  /// account), so one welcome became 43 identical rows (owner 05-12).
  Future<void> _cacheLocally(List<Map<String, dynamic>> raw) async {
    final account = accountKey;
    if (account == null || account.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(mirrorKey(account), jsonEncode(raw.take(100).toList()));
      await _purgeLegacyMirror(prefs);
    } catch (e) {
      debugPrint('[NOTIF_CACHE] mirror write failed: ${e.toString()}');
    }
  }

  /// Once per device: drop the old SQLite mirror rows (they carried no
  /// account and duplicated on every refresh).
  Future<void> _purgeLegacyMirror(SharedPreferences prefs) async {
    if (prefs.getBool(_legacyPurgedKey) == true) return;
    try {
      await DatabaseHelper.rawDelete(
        'DELETE FROM notifications WHERE organization_id IS NULL AND user_id IS NULL',
      );
    } catch (_) {}
    await prefs.setBool(_legacyPurgedKey, true);
  }

  Future<List<Map<String, dynamic>>> _readCached() async {
    final account = accountKey;
    if (account == null || account.isEmpty) return [];
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(mirrorKey(account));
      if (text == null || text.isEmpty) return [];
      final decoded = jsonDecode(text);
      if (decoded is! List) return [];
      final seen = <String>{};
      return [
        for (final r in decoded)
          if (r is Map && seen.add('${r['id']}')) Map<String, dynamic>.from(r),
      ];
    } catch (e) {
      debugPrint('[NOTIF_CACHE] mirror read failed: ${e.toString()}');
      return [];
    }
  }

  @override
  Future<List> getAll({int limit = 50, bool? unreadOnly}) async {
    if (apiClient != null) {
      try {
        final params = <String, dynamic>{'per_page': limit, 'page': 1};
        if (unreadOnly == true) params['unread_only'] = true;
        final response = await apiClient!.get(ApiEndpoints.notifications, queryParameters: params);
        final data = response.data;
        final list = data is List ? data : (data is Map ? data['data'] : []);
        final rawList = (list is Map ? (list['items'] ?? const []) : list) as List;
        final raw = [for (final j in rawList) Map<String, dynamic>.from(j as Map)];
        final items = raw.map(NotificationItem.fromJson).toList();
        // Only the full first page is the account's list (an unread-only
        // answer is a subset and must not replace the mirror).
        if (unreadOnly != true) await _cacheLocally(raw);
        return items;
      } catch (e) {
        // Offline-first: on connectivity problems return the local mirror
        // (possibly empty) instead of throwing, so the notifications page
        // shows the last received items — or a friendly offline empty state
        // — rather than a full-screen error.
        debugPrint('[NOTIF] getAll exception: ${e.toString()} '
            'connectivity=${isConnectivityError(e)}');
        if (isConnectivityError(e)) {
          final cached = await _readCached();
          return cached.map(NotificationItem.fromJson).toList();
        }
        throw Exception(AppLocalizations.t('notificationsFailedToLoadNotifications', {'e': e.toString()}));
      }
    }
    return [];
  }

  /// Offline mirror reader: returns ONLY what is stored locally — never
  /// touches the network. Used by the provider fallback so the notifications
  /// screen always renders (empty state when nothing was ever received).
  @override
  Future<List> getCached({int limit = 50}) async {
    try {
      final cached = await _readCached();
      return cached.take(limit).map(NotificationItem.fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<int> getUnreadCount() async {
    if (apiClient != null) {
      await _replayReadAll();
      try {
        final response = await apiClient!.get(ApiEndpoints.notificationsUnreadCount);
        final data = response.data;
        if (data is int) return data;
        if (data is Map) {
          if (data['count'] != null) return data['count'] as int;
          final inner = data['data'];
          if (inner is Map && inner['count'] != null) return inner['count'] as int;
        }
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToLoadUnread', {'e': e.toString()}));
      }
    }
    return 0;
  }

  @override
  Future<void> markRead(String id) async {
    if (apiClient != null) {
      try {
        await apiClient!.post(ApiEndpoints.notificationRead(id.toString()));
        return;
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToSetNotification', {'e': e.toString()}));
      }
    }
  }

  @override
  Future<void> markAllRead() async {
    // Owner 19-12 (computer): a notification already seen came back as
    // unread. What the user saw is read on this device at once — the saved
    // list too — and the server is told now, or as soon as it answers.
    await _markMirrorRead();
    if (apiClient != null) {
      await _setReadAllPending(true);
      try {
        await apiClient!.post(ApiEndpoints.notificationsReadAll);
        await _setReadAllPending(false);
        return;
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToSetAll', {'e': e.toString()}));
      }
    }
  }

  String? get _readAllKey {
    final account = accountKey;
    return account == null || account.isEmpty ? null : 'notif_read_all_pending_$account';
  }

  Future<void> _setReadAllPending(bool pending) async {
    final key = _readAllKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      pending ? await prefs.setBool(key, true) : await prefs.remove(key);
    } catch (_) {}
  }

  /// A «read all» the server has not heard yet (no internet when the user
  /// opened the notifications) is sent before the unread count is asked.
  Future<void> _replayReadAll() async {
    final key = _readAllKey;
    if (key == null || apiClient == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) != true) return;
      await apiClient!.post(ApiEndpoints.notificationsReadAll);
      await prefs.remove(key);
    } catch (_) {}
  }

  Future<void> _markMirrorRead() async {
    try {
      final cached = await _readCached();
      if (cached.every((r) => r['is_read'] == true)) return;
      await _cacheLocally([for (final r in cached) {...r, 'is_read': true}]);
    } catch (_) {}
  }

  Future<NotificationPreferences> getPreferences() async {
    if (apiClient != null) {
      try {
        final response = await apiClient!.get(ApiEndpoints.notificationPreferences);
        final data = response.data;
        final prefs = data is Map ? (data['data'] ?? data) : {};
        return NotificationPreferences.fromJson(prefs as Map<String, dynamic>);
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToLoadNotification', {'e': e.toString()}));
      }
    }
    return const NotificationPreferences();
  }

  Future<void> updatePreferences(NotificationPreferences prefs) async {
    if (apiClient != null) {
      try {
        await apiClient!.put(ApiEndpoints.notificationPreferences, data: prefs.toJson());
        return;
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToSaveNotification', {'e': e.toString()}));
      }
    }
  }

  Future<List<Reminder>> getReminders() async {
    if (apiClient != null) {
      try {
        final response = await apiClient!.get(ApiEndpoints.reminders);
        final data = response.data;
        final list = data is List ? data : (data is Map ? data['data'] : []);
        return (list as List).map((j) => Reminder.fromJson(j as Map<String, dynamic>)).toList();
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToLoadReminders', {'e': e.toString()}));
      }
    }
    return [];
  }

  Future<Reminder> createReminder({
    required String title,
    String? message,
    required DateTime remindAt,
    String repeat = 'none',
  }) async {
    if (apiClient != null) {
      try {
        final response = await apiClient!.post(
          ApiEndpoints.reminders,
          data: {
            'title': title,
            if (message != null) 'message': message,
            'remind_at': remindAt.toUtc().toIso8601String(),
            'repeat': repeat,
          },
        );
        final data = response.data;
        final item = data is Map ? (data['data'] ?? data) : {};
        return Reminder.fromJson(item as Map<String, dynamic>);
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToCreateReminder', {'e': e.toString()}));
      }
    }
    throw Exception(AppLocalizations.t('notificationsNoConnectionToServer'));
  }

  Future<void> updateReminder(Reminder reminder) async {
    if (apiClient != null) {
      try {
        await apiClient!.patch(
          ApiEndpoints.reminder(reminder.id),
          data: {
            'title': reminder.title,
            if (reminder.message != null) 'message': reminder.message,
            'remind_at': reminder.remindAt.toUtc().toIso8601String(),
            'repeat': reminder.repeat,
            'is_active': reminder.isActive,
          },
        );
        return;
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsReminderUpdateFailed', {'e': e.toString()}));
      }
    }
  }

  Future<void> deleteReminder(String id) async {
    if (apiClient != null) {
      try {
        await apiClient!.delete(ApiEndpoints.reminder(id));
        return;
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToDeleteReminder', {'e': e.toString()}));
      }
    }
  }

  Future<void> generateTestNotification() async {
    if (apiClient != null) {
      try {
        await apiClient!.post(ApiEndpoints.notificationsTest);
        return;
      } catch (e) {
        throw Exception(AppLocalizations.t('notificationsFailedToCreateTest', {'e': e.toString()}));
      }
    }
  }
}
