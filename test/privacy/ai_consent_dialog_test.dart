// Owner 08-12: the iPhone consent is a short, tidy glass card with Sara's
// photo in an animated glass ring — it must fit a small phone in both
// themes and answer exactly what was chosen.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/privacy/ai_consent.dart';
import 'package:fyona_flutter/core/theme/app_colors.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final dark in [false, true]) {
    for (final answer in [true, false]) {
      testWidgets('glass consent (${dark ? 'dark' : 'light'}) returns $answer', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.runAsync(() => AppLocalizations.preload('ar'));
        bool? result;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async => result = await showGeneralDialog<bool>(
                    context: context,
                    pageBuilder: (_, _, _) => const AiConsentDialog(),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('ai-consent-dialog')), findsOneWidget);
        expect(find.byType(SaraGlassAvatar), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(Key(answer ? 'ai-consent-accept' : 'ai-consent-decline')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(result, answer);
        expect(find.byKey(const Key('ai-consent-dialog')), findsNothing);
      });
    }
  }

  // Owner 25-12: the consent says what is processed, why, by whom, and that
  // it can be taken back; the settings switch gives and takes it back.
  testWidgets('the consent is one short sentence with a clear «Allow»; the settings switch withdraws and gives it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    AiConsent.requiredOverride = true;
    addTearDown(() {
      AiConsent.requiredOverride = null;
      AiConsent.askOverride = null;
    });
    for (final lang in ['ar', 'en']) {
      await tester.runAsync(() => AppLocalizations.preload(lang));
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(lang),
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: AiConsentDialog()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: lang);
      final l10n = AppLocalizations.of(tester.element(find.byType(AiConsentDialog)));
      String t(String key) => l10n.translate(key);
      expect(find.text(t('aiConsentWhat')), findsOneWidget);
      // Owner 25-12b: short, and no provider or technology named on screen;
      // it still says that the data leaves to a service outside FYONA.
      for (final key in ['aiConsentTitle', 'aiConsentWhat', 'aiConsentSetting', 'aiConsentDeclined', 'aiConsentOff']) {
        expect(t(key), isNot(matches(RegExp('DeepSeek|ذكاء|\\bAI\\b', caseSensitive: false))), reason: '$lang $key');
      }
      expect(t('aiConsentWhat').length, lessThan(200));
      expect(t('aiConsentWhat'), contains(lang == 'ar' ? 'خارجية' : 'external'));
      // «Allow» is the filled one, the full width of the card
      final allow = tester.widget<FilledButton>(find.byKey(const Key('ai-consent-accept')));
      expect(allow.style?.backgroundColor?.resolve({}), AppColors.primary);
    }
    var asked = 0;
    AiConsent.askOverride = () async { asked++; return true; };
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(body: Builder(builder: (context) => Column(children: [
        const AiConsentSwitch(),
        TextButton(onPressed: () => AiConsentSwitch.toggle(context), child: const Text('row')),
      ]))),
    ));
    await tester.pumpAndSettle();
    Switch sw() => tester.widget<Switch>(find.byKey(const Key('ai-consent-switch')));
    expect(sw().value, isFalse, reason: 'never allowed yet');
    await tester.tap(find.byKey(const Key('ai-consent-switch')));
    await tester.pumpAndSettle();
    expect(asked, 1, reason: 'turning it on shows the consent first');
    expect(sw().value, isTrue);
    expect(await AiConsent.granted(), isTrue);
    await tester.tap(find.text('row'));
    await tester.pumpAndSettle();
    expect(sw().value, isFalse);
    expect(await AiConsent.granted(), isFalse);
    expect(find.text(AppLocalizations.of(tester.element(find.byType(AiConsentSwitch))).translate('aiConsentOff')), findsOneWidget);
    expect(asked, 1, reason: 'taking it back asks nothing');
  });
}
