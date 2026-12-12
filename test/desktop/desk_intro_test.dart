import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fyona_flutter/core/desktop/desk_intro.dart';

void main() {
  test('the computer intro shows once every 3 days', () {
    final now = DateTime(2026, 12, 11, 10);
    expect(DeskIntroGate.due(null, now), isTrue);
    expect(
      DeskIntroGate.due(now.subtract(const Duration(hours: 5)), now),
      isFalse,
    );
    expect(
      DeskIntroGate.due(now.subtract(const Duration(days: 2, hours: 23)), now),
      isFalse,
    );
    expect(
      DeskIntroGate.due(now.subtract(const Duration(days: 3)), now),
      isTrue,
    );
  });

  group('the way out is calm, never a cut', () {
    setUp(() {
      DesktopEdition.debugOverride = true;
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => DesktopEdition.debugOverride = null);

    double curtain(WidgetTester tester) => tester
        .widgetList<Opacity>(find.descendant(
            of: find.byType(DeskIntroGate), matching: find.byType(Opacity)))
        .first
        .opacity;

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: DeskIntroGate(child: Scaffold(body: Text('the app'))),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('a click thins the scene out; the app is not shown bare at once',
        (tester) async {
      await open(tester);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(curtain(tester), 1);
      await tester.tapAt(const Offset(200, 200));
      await tester.pump();
      // Right after the click the scene still covers the app.
      expect(curtain(tester), greaterThan(.95));
      await tester.pump(DeskIntroGate.leaveOnSkip ~/ 2);
      expect(curtain(tester), inExclusiveRange(.2, .8));
      await tester.pump(DeskIntroGate.leaveOnSkip);
      await tester.pump();
      // Gone: only the app is left, at its own size.
      expect(
          find.descendant(
              of: find.byType(DeskIntroGate), matching: find.byType(Opacity)),
          findsNothing);
      expect(find.text('the app'), findsOneWidget);
    });

    testWidgets('left alone, the scene ends by lifting slowly', (tester) async {
      await open(tester);
      await tester.pump(const Duration(milliseconds: 3900));
      expect(curtain(tester), greaterThan(.9));
      await tester.pump(DeskIntroGate.leave ~/ 2);
      expect(curtain(tester), inExclusiveRange(.2, .8));
      await tester.pump(DeskIntroGate.leave);
      await tester.pump();
      expect(
          find.descendant(
              of: find.byType(DeskIntroGate), matching: find.byType(Opacity)),
          findsNothing);
    });

    testWidgets('a second click while it lifts changes nothing', (tester) async {
      await open(tester);
      await tester.tapAt(const Offset(200, 200));
      await tester.pump(const Duration(milliseconds: 200));
      final before = curtain(tester);
      await tester.tapAt(const Offset(200, 200));
      await tester.pump(const Duration(milliseconds: 16));
      expect(curtain(tester), lessThanOrEqualTo(before));
      await tester.pump(DeskIntroGate.leaveOnSkip);
      await tester.pump();
      expect(find.text('the app'), findsOneWidget);
    });
  });
}
