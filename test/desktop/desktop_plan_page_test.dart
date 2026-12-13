// The computer plan page with the REAL app theme: the theme makes filled and
// outlined buttons full-width, which silently blanked the top bar in release.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/services/connectivity_service.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/features/employees/presentation/providers/employee_providers.dart';
import 'package:fyona_flutter/features/subscription/presentation/pages/desktop_plan_page.dart';
import 'package:fyona_flutter/features/subscription/presentation/providers/subscription_providers.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('plan page lays out cleanly (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await tester.runAsync(() => AppLocalizations.preload('ar'));
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subscriptionStatusProvider.overrideWith(
              (ref) async => {
                'edition': 'desktop',
                'desktop': {
                  'active': false,
                  'trial_available': true,
                  'plan': {
                    'price': 120,
                    'currency': 'USD',
                    'duration_days': 365,
                    'name_ar': 'اشتراك التاجر',
                    'features_ar': ['قسم الأعمال كاملاً على الكمبيوتر'],
                    'trial': {'days': 7},
                  },
                },
              },
            ),
            myInvitationsProvider.overrideWith(
              (ref) async => <Map<String, dynamic>>[],
            ),
          ],
          child: MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const DesktopPlanPage(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('FYONA'), findsOneWidget);
      final bar = tester.getRect(find.text('FYONA'));
      expect(bar.top, lessThan(60), reason: 'the top bar is at the top');
      // drain the page's first-frame refresh
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  // Owner 13-12: «تفعيل الاشتراك» in the side menu — how long is left, and
  // renewing from the same place.
  testWidgets('an active plan shows the days left and a renew button', (
    tester,
  ) async {
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    tester.view.physicalSize = const Size(1093, 614);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final connectivity = ConnectivityService(debugOnline: true);
    addTearDown(connectivity.dispose);
    final end = DateTime.now().add(const Duration(days: 40, hours: 2));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityServiceProvider.overrideWithValue(connectivity),
          subscriptionStatusProvider.overrideWith(
            (ref) async => {
              'edition': 'desktop',
              'desktop': {
                'active': true,
                'end_date': end.toIso8601String(),
                'plan': {
                  'price': 120,
                  'currency': 'USD',
                  'duration_days': 365,
                  'name_ar': 'اشتراك التاجر',
                  'features_ar': ['قسم الأعمال كاملاً على الكمبيوتر'],
                  'trial': {'days': 7},
                },
              },
            },
          ),
          myInvitationsProvider.overrideWith(
            (ref) async => <Map<String, dynamic>>[],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const DesktopPlanPage(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 5 && find.byKey(const ValueKey('desk-plan-days-left')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull, reason: 'fits a 1093x614 window');
    expect(find.byKey(const ValueKey('desk-plan-days-left')), findsOneWidget);
    expect(find.textContaining('40'), findsWidgets);
    expect(find.byKey(const ValueKey('desk-plan-renew')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
