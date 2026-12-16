import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/shared/widgets/currency_selector.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Owner 16-12 (computer, «إضافة حساب جديد»): the currencies opened as two
/// large, half-cut boxes. Every tile keeps one height on any width, and a
/// wide form shows more of them per row.
void main() {
  Future<void> open(WidgetTester tester, double width) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: const CurrencySelector(
                value: 'USD',
                scope: 'business',
                enabledBusinessCurrencies: {'USD', 'SAR', 'YER'},
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CurrencySelector));
    await tester.pumpAndSettle();
  }

  for (final (width, columns) in [(340.0, 2), (620.0, 3), (1200.0, 5)]) {
    testWidgets('a $width wide form: $columns per row, each 48 high and whole', (tester) async {
      await open(tester, width);
      final grid = tester.widget<GridView>(find.byType(GridView));
      final delegate = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, columns);
      expect(delegate.mainAxisExtent, 48);
      // The list is as tall as its rows: nothing is cut.
      final rows = (grid.childrenDelegate.estimatedChildCount! / columns).ceil();
      expect(tester.getSize(find.byType(GridView)).height, greaterThanOrEqualTo(rows * 48.0 > 280 ? 280 : rows * 48.0));
      expect(tester.takeException(), isNull);
    });
  }
}
