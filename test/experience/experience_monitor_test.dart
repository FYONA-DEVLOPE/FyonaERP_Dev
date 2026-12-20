import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/experience/experience_monitor.dart';

const _cfg = {'url': 'https://control.example/ingest/v1/client', 'key': 'app-id-1', 'window_s': 900};

void main() {
  frameRules();
  late DateTime now;
  late List<Map<String, dynamic>> sent;
  late bool online;
  late ExperienceMonitor m;

  setUp(() {
    now = DateTime(2026, 12, 16, 10);
    sent = [];
    online = true;
    m = ExperienceMonitor(
      clock: () => now,
      send: (url, key, body) async {
        expect(url, _cfg['url']);
        expect(key, 'app-id-1');
        if (!online) return false;
        sent.add(jsonDecode(jsonEncode(body)) as Map<String, dynamic>);
        return true;
      },
    )..identify(version: '1.4.141', installId: 'a1b2c3d4e5f60718');
  });

  test('one summary per window: screens opened and what went wrong, as counters', () async {
    m.configure(_cfg);
    m.screen('/business/invoices');
    m.screen('/business/invoices/:id');
    m.screen('/business/invoices');
    m.frame(40); // a normal frame: nothing
    m.frame(180);
    m.frame(260);
    m.frame(4300);
    await m.flush();
    final s = sent.single;
    expect(s['v'], 2);
    expect(s['app_version'], '1.4.141');
    expect(s['user'], 'a1b2c3d4e5f60718');
    expect(s['screens'], {'/business/invoices': 2, '/business/invoices/:id': 1});
    final byKind = {for (final p in s['problems'] as List) p['kind']: p};
    expect(byKind['jank']['count'], 2);
    expect(byKind['jank']['worst_ms'], 260);
    expect(byKind['freeze']['screen'], '/business/invoices');
    expect(byKind['freeze']['worst_ms'], 4300);
    // sent once: nothing left to send again
    await m.flush();
    expect(sent.length, 1);
  });

  test('angry taps on one spot are one problem; calm taps elsewhere are not', () {
    m.configure(_cfg);
    m.screen('/home');
    for (var i = 0; i < 4; i++) {
      m.tap(Offset(100.0 + i, 300));
      now = now.add(const Duration(milliseconds: 200));
    }
    m.tap(const Offset(300, 600)); // somewhere else: the streak is over
    expect((m.summary()!['problems'] as List), isEmpty);
    for (var i = 0; i < 5; i++) {
      m.tap(const Offset(120, 320));
      now = now.add(const Duration(milliseconds: 150));
    }
    final p = (m.summary()!['problems'] as List).single;
    expect(p['kind'], 'rage_tap');
    expect(p['screen'], '/home');
    // slow, deliberate taps (a quantity button): never
    for (var i = 0; i < 8; i++) {
      m.tap(const Offset(50, 50));
      now = now.add(const Duration(milliseconds: 700));
    }
    expect((m.summary()!['problems'] as List).length, 1);
  });

  test('an error leaves as its type and place in the code — never its text', () {
    m.configure(_cfg);
    m.screen('/business/customers/:id');
    final st = StackTrace.fromString('#0      _CustomerPageState._save (package:fyona_flutter/features/customers/customer_page.dart:88:13)\n'
        '#1      _InkResponseState.handleTap (package:flutter/src/material/ink_well.dart:1203:21)');
    m.error(const FormatException('رصيد العميل أحمد 1500 غير صالح'), st);
    final p = (m.summary()!['problems'] as List).single as Map;
    expect(p['kind'], 'exception');
    expect(p['message'], 'FormatException');
    expect(p['file'], 'lib/features/customers/customer_page.dart');
    expect(p['line'], 88);
    expect(p['func'], '_CustomerPageState._save');
    expect(jsonEncode(m.summary()).contains('أحمد'), isFalse);
    expect(jsonEncode(m.summary()).contains('1500'), isFalse);
  });

  test('a failed load keeps the shape of the address, not the ids in it', () {
    expect(ExperienceMonitor.shapeOf('/api/v1/customers/8841/invoices?from=2026-01-01'), '/api/v1/customers/:id/invoices');
    expect(ExperienceMonitor.shapeOf('https://api.example.com/api/v1/branches/3f2a9c1e-77aa-4c1b-9a0e-1f2b3c4d5e6f'), '/api/v1/branches/:id');
    m.configure(_cfg);
    m.loadFailed('GET', '/api/v1/customers/8841/invoices?from=2026-01-01');
    m.loadFailed('GET', '/api/v1/customers/17/invoices');
    final p = (m.summary()!['problems'] as List).single as Map;
    expect(p['action'], 'GET /api/v1/customers/:id/invoices');
    expect(p['count'], 2);
  });

  test('not delivered: kept and added to the next window, within the caps', () async {
    m.configure(_cfg);
    m.screen('/home');
    m.problem('sync_fail', screen: '*');
    online = false;
    await m.flush();
    expect(sent, isEmpty);
    m.screen('/reports');
    m.screen('/home');
    m.problem('sync_fail', screen: '*');
    online = true;
    await m.flush();
    expect(sent.single['screens'], {'/home': 2, '/reports': 1});
    expect((sent.single['problems'] as List).single['count'], 2);
    for (var i = 0; i < 200; i++) {
      m.screen('/s$i');
      m.problem('load_fail', action: 'GET /x$i');
    }
    expect((m.summary()!['screens'] as Map).length, ExperienceMonitor.maxScreens);
    expect((m.summary()!['problems'] as List).length, ExperienceMonitor.maxProblems);
  });

  test('switched off from the admin app: nothing is counted, nothing is sent', () async {
    m.configure(_cfg);
    m.screen('/home');
    m.configure(null); // the next update check carries no address
    expect(m.summary(), isNull);
    m.screen('/reports');
    m.frame(5000);
    m.error(StateError('x'), StackTrace.current);
    await m.flush();
    expect(m.summary(), isNull);
    expect(sent, isEmpty);
    // an address that is not https is refused the same way
    m.configure({'url': 'http://plain.example', 'key': 'k'});
    expect(m.configured, isFalse);
    // switched on again: counting resumes
    m.configure(_cfg);
    m.screen('/home');
    await m.flush();
    expect(sent.single['screens'], {'/home': 1});
  });

  test('before the server answers nothing is sent, and what was counted waits', () async {
    m.screen('/splash');
    await m.flush();
    expect(sent, isEmpty);
    m.configure(_cfg);
    await m.flush();
    expect(sent.single['screens'], {'/splash': 1});
  });
}

// 20-12: a computer left open in the background reported hundreds of
// «stutters» an hour on a screen nobody was looking at.
void frameRules() {
  FrameTiming timing({required int buildMs, required int rasterMs, int waitMs = 0}) {
    const v = 1000000;
    final bs = v + waitMs * 1000, bf = bs + buildMs * 1000, rf = bf + rasterMs * 1000;
    return FrameTiming(vsyncStart: v, buildStart: bs, buildFinish: bf, rasterStart: bf, rasterFinish: rf, rasterFinishWallTime: rf);
  }

  List<dynamic> problems(ExperienceMonitor m) => (m.summary()?['problems'] as List?) ?? const [];

  test('a frame is judged by the app\'s own work, not by its wait for the screen', () {
    final m = ExperienceMonitor(send: (_, _, _) async => true, inFront: () => true)..configure(_cfg);
    m.frames([timing(buildMs: 6, rasterMs: 5, waitMs: 900)]); // waited, did little
    expect(problems(m), isEmpty);
    m.frames([timing(buildMs: 90, rasterMs: 80)]);
    expect(problems(m).single['kind'], 'jank');
    m.frames([timing(buildMs: 1400, rasterMs: 10)]);
    expect(problems(m).map((p) => p['kind']), containsAll(['jank', 'freeze']));
  });

  test('frames of a window that is not in front are not counted', () {
    var front = false;
    final m = ExperienceMonitor(send: (_, _, _) async => true, inFront: () => front)..configure(_cfg);
    m.frames([timing(buildMs: 300, rasterMs: 300), timing(buildMs: 2000, rasterMs: 0)]);
    expect(problems(m), isEmpty);
    front = true;
    m.frames([timing(buildMs: 300, rasterMs: 300)]);
    expect(problems(m), hasLength(1));
  });

  test('the version carries the delivery mark', () {
    expect(ExperienceMonitor.stamped('1.4.133'), '1.4.133 (${ExperienceMonitor.buildMark})');
    expect(ExperienceMonitor.stamped('1.4.133').length, lessThanOrEqualTo(40));
  });
}
