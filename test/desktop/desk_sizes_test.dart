// Owner 13-12: «أزرار وقوائم حجمها كبير في الكمبيوتر». The wide-screen steps
// enlarged every size by a third on a computer; phones keep their steps.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/desktop/desktop_shortcuts.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/responsive/r_api.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/features/profile/presentation/pages/desktop_shortcuts_page.dart';
import 'package:fyona_flutter/features/subscription/presentation/pages/desktop_plan_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => DesktopEdition.debugOverride = null);

  testWidgets('a computer keeps the phone sizes; a wide tablet still grows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(home: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      })),
    );
    DesktopEdition.debugOverride = false;
    expect(R.fontSize(context, 20), 27);
    expect(TypographySizes.size(TypographySizes.body, 1600), closeTo(21.6, .01));
    DesktopEdition.debugOverride = true;
    expect(R.fontSize(context, 20), 20);
    expect(R.icon(context, 22), 22);
    expect(R.spacing(context, 12), 12);
    expect(TypographySizes.size(TypographySizes.body, 1600), 16);
  });

  test('days left of a subscription', () {
    final now = DateTime(2026, 12, 13, 10);
    expect(deskDaysLeft(DateTime(2027, 1, 12, 10), now), 30);
    expect(deskDaysLeft(DateTime(2026, 12, 13, 22), now), 0);
    expect(deskDaysLeft(DateTime(2026, 12, 1), now), 0);
  });

  // Owner 13-12: the shortcuts page crashed («تعذّر عرض هذه الشاشة») because
  // two actions had no picture. Every action draws its row.
  testWidgets('the shortcuts page draws a row for every action', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    tester.view.physicalSize = const Size(1600, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DesktopEdition.debugOverride = true;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const DesktopShortcutsPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    final l10n = AppLocalizations.of(tester.element(find.byType(DesktopShortcutsPage)));
    for (final action in DesktopAction.values) {
      expect(DesktopShortcutsPage.iconOf(action), isNotNull, reason: '$action');
    }
    expect(find.text(l10n.translate('deskShortcutsTitle')), findsOneWidget);
  });
}
