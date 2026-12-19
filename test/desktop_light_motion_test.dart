// Owner 19-12: the computer edition was fast on the laptop and very heavy on
// a weaker PC — slow to move between pages.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_frame.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';

void main() {
  test('the side menu draws no blur (it had one per button, on every frame)', () {
    final source = File('lib/core/desktop/desktop_frame.dart').readAsStringSync();
    expect(source.contains('BackdropFilter('), isFalse);
    expect(source.contains('ImageFilter.blur('), isFalse);
  });

  testWidgets('a page opens in a short fade; the page under it is not animated', (t) async {
    final theme = DeskContentFrame.theme(AppTheme.lightTheme).copyWith(platform: TargetPlatform.windows);
    expect(theme.pageTransitionsTheme.builders[TargetPlatform.windows], isA<DeskPageTransitionsBuilder>());
    await t.pumpWidget(MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('second'))),
            ),
            child: const Text('first'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('first'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 70));
    // Mid-way: the old page stands still, full size, fully opaque.
    final first = find.text('first');
    expect(first, findsOneWidget);
    expect(find.ancestor(of: first, matching: find.byType(ScaleTransition)), findsNothing);
    expect(find.ancestor(of: first, matching: find.byType(SlideTransition)), findsNothing);
    for (final f in t.widgetList<FadeTransition>(find.ancestor(of: first, matching: find.byType(FadeTransition)))) {
      expect(f.opacity.value, 1.0);
    }
    // Done in 140 ms (the framework's own takes 300).
    await t.pump(const Duration(milliseconds: 80));
    await t.pump();
    expect(find.text('second'), findsOneWidget);
    expect(find.text('first'), findsNothing, reason: 'the change is over: the old page is off the screen');
    // Phones keep their own transitions.
    expect(AppTheme.lightTheme.pageTransitionsTheme.builders[TargetPlatform.android],
        isNot(isA<DeskPageTransitionsBuilder>()));
  });
}
