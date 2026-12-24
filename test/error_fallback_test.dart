import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/diagnostics/error_fallback.dart';
import 'package:fyona_flutter/core/diagnostics/exit_report.dart';
import 'package:fyona_flutter/core/experience/experience_monitor.dart';

void main() {
  // Owner's phone 24-12-2026: «FYONA ERP isn't responding». A part of a
  // scrolling list failed to build; the note that replaces it is a box, the
  // list wanted a sliver, and the note kept replacing itself for ever.
  testWidgets('a failed part of a scrolling list ends in a note, not in an endless loop', (tester) async {
    final old = ErrorWidget.builder;
    var calls = 0;
    ErrorWidget.builder = (d) {
      calls++;
      return fyErrorFallback(d);
    };
    addTearDown(() => ErrorWidget.builder = old);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: CustomScrollView(slivers: [Builder(builder: (_) => throw StateError('x'))])),
    ));
    ErrorWidget.builder = old;
    while (tester.takeException() != null) {}
    expect(calls, lessThan(40));
    expect(find.textContaining('تعذّر عرض هذه الشاشة'), findsOneWidget);
  });

  testWidgets('a failed ordinary widget shows the note in its place', (tester) async {
    final old = ErrorWidget.builder;
    ErrorWidget.builder = fyErrorFallback;
    addTearDown(() => ErrorWidget.builder = old);
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (_) => throw StateError('x'))));
    ErrorWidget.builder = old;
    tester.takeException();
    expect(find.textContaining('StateError'), findsOneWidget);
  });

  test('a burst of the same failure is described a few times, then only counted', () {
    final m = ExperienceMonitor.I..reset();
    m.configure({'url': 'https://x.test/i', 'key': 'k'});
    for (var i = 0; i < 500; i++) {
      m.error(StateError('x'), StackTrace.current, screenLost: true);
    }
    final problems = (m.summary()!['problems'] as List).cast<Map>();
    expect(problems, hasLength(1));
    expect(problems.single['count'], 500);
    m.reset();
  });

  test('the system report is shortened to what the team needs', () {
    const report = 'FYONA exit report\ndevice=samsung SM-S908U sdk=34\napp=1.4.133\n'
        '\n=== ANR at 2026-12-24 18:47:10 ===\n'
        'description=user request after error: Input dispatching timed out (x is not responding. Waited 10001ms for KeyEvent)\n'
        'importance=400 pss=1 rss=2\n"main" prio=5 tid=1 Native\n'
        '  native: #00 pc 009bd964  /data/app/~~a==/b/lib/arm64/libflutter.so (???) (BuildId: 5c0a)\n'
        '  native: #10 pc 01862c74  /data/app/~~a==/b/lib/arm64/libapp.so (???) (BuildId: a6ec08b1)\n'
        '  native: #11 pc 01862c74  /data/app/~~a==/b/lib/arm64/libapp.so (???) (BuildId: a6ec08b1)\n'
        '  native: #12 pc 0080f2d8  /data/app/~~a==/b/lib/arm64/libapp.so (???) (BuildId: a6ec08b1)\n'
        '"FinalizerDaemon" daemon prio=5 tid=6 Waiting\n'
        '  native: #00 pc 000aeb68  /apex/com.android.runtime/lib64/bionic/libc.so (read+8)\n';
    final exits = ExitReport.digest(report);
    expect(exits, hasLength(1));
    expect(exits.single.frozen, isTrue);
    expect(exits.single.waitedMs, 10001);
    expect(exits.single.message, contains('SM-S908U'));
    expect(exits.single.stack.split('\n'), ['build=a6ec08b1', 'libflutter.so 009bd964', 'libapp.so 01862c74', 'libapp.so 0080f2d8']);
  });
}
