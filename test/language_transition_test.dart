import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/shared/providers/locale_provider.dart';
import 'package:fyona_flutter/shared/widgets/language_transition_overlay.dart';

import 'package:fyona_flutter/core/desktop/desktop_edition.dart';

import 'test_utils.dart';

/// Language-switch globe transition: arming, globe card, locale apply,
/// auto-clear — without touching any other subsystem.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await ensureTestLocalization('ar');
    await ensureTestLocalization('en');
    setInitialLocale('ar');
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('request arms once, ignores repeats and same-locale',
      (tester) async {
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (_, r, __) {
            ref = r;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(ref.read(languageTransitionProvider), isNull);
    await requestLanguageChange(ref, const Locale('en'));
    expect(ref.read(languageTransitionProvider)?.languageCode, 'en');

    // A second request mid-flight is ignored.
    await requestLanguageChange(ref, const Locale('ar'));
    expect(ref.read(languageTransitionProvider)?.languageCode, 'en');

    ref.read(languageTransitionProvider.notifier).state = null;
    // Same locale as current: no-op.
    await requestLanguageChange(ref, const Locale('ar'));
    expect(ref.read(languageTransitionProvider), isNull);
  });

  testWidgets('globe card appears, applies the locale, then clears',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
            body: LanguageTransitionOverlay(child: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('lang_transition_card')), findsNothing);

    final container = ProviderScope.containerOf(
        tester.element(find.byType(Scaffold)));
    container.read(languageTransitionProvider.notifier).state =
        const Locale('en');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // Globe card with spinning earth is on stage.
    expect(find.byKey(const ValueKey('lang_transition_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('lang_globe')), findsOneWidget);
    // Owner 16-12: the real flags — Saudi Arabia and the United States.
    expect(find.byKey(const ValueKey('lang_flag_sa')), findsOneWidget);
    expect(find.byKey(const ValueKey('lang_flag_us')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('lang_flag_sa'))).data, '\u{1F1F8}\u{1F1E6}');
    expect(tester.widget<Text>(find.byKey(const ValueKey('lang_flag_us'))).data, '\u{1F1FA}\u{1F1F8}');

    // Past the midpoint the new locale is applied...
    await tester.pump(const Duration(milliseconds: 900));
    expect(container.read(localeProvider).languageCode, 'en');

    // ...and when the show ends the overlay clears itself.
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lang_transition_card')), findsNothing);
    expect(container.read(languageTransitionProvider), isNull);
  });

  testWidgets('computer: a light one-second change — no planet, the locale applied under the veil', (tester) async {
    DesktopEdition.debugOverride = true;
    addTearDown(() => DesktopEdition.debugOverride = null);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
            body: LanguageTransitionOverlay(child: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();
    final container = ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
    container.read(languageTransitionProvider.notifier).state = const Locale('en');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('lang_transition_card')), findsOneWidget);
    expect(find.byKey(const ValueKey('lang_globe')), findsNothing);
    expect(find.byKey(const ValueKey('lang_flag_sa')), findsOneWidget);
    expect(find.byKey(const ValueKey('lang_flag_us')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(localeProvider).languageCode, 'en');
    // One second of motion (it starts on the frame after the press), then
    // it is over — the planet's version would still be turning.
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.byKey(const ValueKey('lang_transition_card')), findsNothing);
    expect(container.read(languageTransitionProvider), isNull);
    await tester.pumpAndSettle();
  });
}
