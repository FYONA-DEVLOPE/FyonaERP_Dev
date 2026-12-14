import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_keys.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/business_number_field.dart';

/// Computer (owner 14-12): Enter saves — the window's main button is pressed
/// from the keyboard, the same as a click.
void main() {
  setUp(() => DesktopEdition.debugOverride = true);
  tearDown(() => DesktopEdition.debugOverride = null);

  testWidgets('Enter in a field of a window presses its main button, not «cancel»',
      (tester) async {
    var saved = 0, cancelled = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DeskEnterSubmit(child: child!),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                content: const TextField(autofocus: true),
                actions: [
                  TextButton(onPressed: () => cancelled++, child: const Text('cancel')),
                  FilledButton(onPressed: () => saved++, child: const Text('save')),
                ],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'أحمد');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(saved, 1);
    expect(cancelled, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(saved, 2);
  });

  testWidgets('a page with one save button: Enter in its field saves; '
      'a multi-line note keeps Enter for a new line', (tester) async {
    var saved = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DeskEnterSubmit(child: child!),
      home: Scaffold(
        body: Column(children: [
          const TextField(key: Key('name')),
          const TextField(key: Key('note'), maxLines: 3),
          ElevatedButton(onPressed: () => saved++, child: const Text('save')),
        ]),
      ),
    ));
    await tester.tap(find.byKey(const Key('name')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(saved, 1);
    await tester.tap(find.byKey(const Key('note')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(saved, 1);
  });

  testWidgets('a number field and two buttons: Enter presses the lowest, never the red one',
      (tester) async {
    var started = 0, other = 0, deleted = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DeskEnterSubmit(child: child!),
      home: Scaffold(
        body: Column(children: [
          FilledButton(onPressed: () => other++, child: const Text('filter')),
          const BusinessNumberField(key: Key('count')),
          FilledButton(onPressed: () => started++, child: const Text('start')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => deleted++,
              child: const Text('delete')),
        ]),
      ),
    ));
    await tester.tap(find.byKey(const Key('count')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect((started, other, deleted), (1, 0, 0));
  });

  testWidgets('on phones nothing changes', (tester) async {
    DesktopEdition.debugOverride = false;
    var saved = 0;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => DeskEnterSubmit(child: child!),
      home: Scaffold(
        body: Column(children: [
          const TextField(),
          ElevatedButton(onPressed: () => saved++, child: const Text('save')),
        ]),
      ),
    ));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(saved, 0);
  });
}
