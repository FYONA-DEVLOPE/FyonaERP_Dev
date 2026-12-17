// Owner 16-12b: the marketer code is a small strip, hidden by default; the
// customer opens and closes it himself, and «اختياري» is always shown.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/features/subscription/presentation/widgets/partner_code_field.dart';

void main() {
  testWidgets('code strip: hidden by default, opens and closes, stays small', (t) async {
    await t.runAsync(() => AppLocalizations.preload('ar'));
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: PartnerCodeField())),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('partner-code-optional')), findsOneWidget);
    expect(find.byKey(const Key('partner-code-field')), findsNothing);
    expect(t.getSize(find.byKey(const Key('partner-code-card'))).height, lessThan(48));

    await t.tap(find.byKey(const Key('partner-code-toggle')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('partner-code-field')), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('partner-code-card'))).height, lessThan(110));

    await t.tap(find.byKey(const Key('partner-code-toggle')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('partner-code-field')), findsNothing);
  });

  testWidgets('the code step after «pay now»: open box, continue or close', (t) async {
    bool? went;
    await t.runAsync(() => AppLocalizations.preload('ar'));
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () async => went = await showPartnerCodeStep(c),
              child: const Text('pay'),
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('pay'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('partner-code-step')), findsOneWidget);
    // one field only, already open
    expect(find.byKey(const Key('partner-code-field')), findsOneWidget);
    await t.tap(find.byKey(const Key('partner-code-step-continue')));
    await t.pumpAndSettle();
    expect(went, isTrue);

    await t.tap(find.text('pay'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(20, 20)); // outside the sheet: closed, no payment
    await t.pumpAndSettle();
    expect(went, isFalse);
  });
}
