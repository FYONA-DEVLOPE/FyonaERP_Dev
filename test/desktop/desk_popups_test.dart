// Computer (owner 13-12): windows open quickly and close on Esc, on Space
// and on a click in the empty area — never by a key meant for a button.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_popups.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';

void main() {
  setUp(() => DesktopEdition.debugOverride = true);
  tearDown(() => DesktopEdition.debugOverride = null);

  Future<void> open(WidgetTester tester, {bool dismissible = true, bool autofocus = false}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showFyDialog<void>(
            context: context,
            barrierDismissible: dismissible,
            builder: (_) => AlertDialog(
              title: const Text('window'),
              actions: [TextButton(autofocus: autofocus, onPressed: () {}, child: const Text('ok'))],
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('window'), findsOneWidget, reason: 'drawn while it opens');
    expect(deskPopupIn, lessThanOrEqualTo(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
  }

  testWidgets('Space closes a window', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('window'), findsNothing);
  });

  testWidgets('Esc closes a window', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('window'), findsNothing);
  });

  testWidgets('a click in the empty area closes a window', (tester) async {
    await open(tester);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('window'), findsNothing);
  });

  testWidgets('Space on a focused button presses it, the window stays', (tester) async {
    await open(tester, autofocus: true);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('window'), findsOneWidget);
  });

  testWidgets('a must-answer window ignores Space, Esc and the empty area', (tester) async {
    await open(tester, dismissible: false);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(find.text('window'), findsOneWidget);
  });

  testWidgets('phones keep their own dialog', (tester) async {
    DesktopEdition.debugOverride = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showFyDialog<void>(context: context, builder: (_) => const AlertDialog(title: Text('window'))),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('window'), findsOneWidget);
  });
}
