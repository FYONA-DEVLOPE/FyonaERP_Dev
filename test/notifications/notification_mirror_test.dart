// Owner 05-12: one server welcome showed as 43 identical rows. Every refresh
// used to INSERT the fetched list again into an account-less local table.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/features/notifications/domain/services/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Server extends Interceptor {
  List<Map<String, dynamic>> rows = [];
  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    h.resolve(Response(requestOptions: o, statusCode: 200, data: {
      'data': {'items': rows, 'total': rows.length}
    }));
  }
}

Map<String, dynamic> row(String id, {bool read = false}) => {
      'id': id,
      'type': 'success',
      'title': 'شركة فيونا',
      'message': 'يا مراحب',
      'is_read': read,
      'created_at': '2026-12-05T09:12:51',
      'is_system': true,
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('repeated refreshes keep ONE copy per server row', () async {
    final server = _Server()..rows = [row('a1')];
    final dio = Dio(BaseOptions(baseUrl: 'https://x.test'))..interceptors.add(server);
    final s = NotificationServiceImpl(apiClient: ApiClient(dio: dio))..accountKey = 'user-1';
    for (var i = 0; i < 43; i++) {
      await s.getAll();
    }
    final cached = await s.getCached();
    expect(cached, hasLength(1));
    expect(cached.single.id, 'a1');
    // The server says read → the copy says read (replaced, not appended).
    server.rows = [row('a1', read: true), row('b2')];
    await s.getAll();
    final again = await s.getCached();
    expect(again.map((n) => n.id), ['a1', 'b2']);
    expect(again.first.isRead, isTrue);
  });

  test('another account on the same device sees nothing of the first', () async {
    final server = _Server()..rows = [row('a1')];
    final dio = Dio(BaseOptions(baseUrl: 'https://x.test'))..interceptors.add(server);
    await (NotificationServiceImpl(apiClient: ApiClient(dio: dio))..accountKey = 'user-1').getAll();
    final other = NotificationServiceImpl(apiClient: ApiClient(dio: dio))..accountKey = 'user-2';
    expect(await other.getCached(), isEmpty);
    expect(await NotificationServiceImpl(apiClient: ApiClient(dio: dio)).getCached(), isEmpty);
  });

  // Owner 19-12 (computer): a notification already seen in the list came
  // back as unread.
  test('seen = read on this device at once, and the server is told even after an outage', () async {
    final server = _Flaky()..rows = [row('a1'), row('b2')];
    final dio = Dio(BaseOptions(baseUrl: 'https://x.test'))..interceptors.add(server);
    final s = NotificationServiceImpl(apiClient: ApiClient(dio: dio))..accountKey = 'user-1';
    await s.getAll();
    expect((await s.getCached()).where((n) => !n.isRead), hasLength(2));

    // The user opens the notifications with no internet.
    server.down = true;
    await expectLater(s.markAllRead(), throwsException);
    expect((await s.getCached()).every((n) => n.isRead), isTrue,
        reason: 'what was seen is read on the device, with or without internet');
    expect(server.readAll, 0);

    // The internet is back: the bell asks for the count — the server hears
    // «read all» first, so the count does not come back.
    server.down = false;
    expect(await s.getUnreadCount(), 0);
    expect(server.readAll, 1);
    await s.getUnreadCount();
    expect(server.readAll, 1, reason: 'told once');
  });
}

class _Flaky extends Interceptor {
  List<Map<String, dynamic>> rows = [];
  var down = false;
  var readAll = 0;
  @override
  void onRequest(RequestOptions o, RequestInterceptorHandler h) {
    if (down) {
      h.reject(DioException(requestOptions: o, type: DioExceptionType.connectionError));
      return;
    }
    if (o.path.endsWith('/read-all')) {
      readAll++;
      rows = [for (final r in rows) {...r, 'is_read': true}];
      h.resolve(Response(requestOptions: o, statusCode: 200, data: {'success': true}));
      return;
    }
    if (o.path.endsWith('/unread-count')) {
      h.resolve(Response(requestOptions: o, statusCode: 200, data: {
        'data': {'count': rows.where((r) => r['is_read'] != true).length}
      }));
      return;
    }
    h.resolve(Response(requestOptions: o, statusCode: 200, data: {
      'data': {'items': rows, 'total': rows.length}
    }));
  }
}
