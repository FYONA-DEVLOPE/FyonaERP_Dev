import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/debt_report_sheet.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/debt_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the debts card carries the report button, phone and computer widths', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    for (final width in [320.0, 360.0, 1100.0]) {
      var taps = 0;
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: DebtTotalHeroCard(
                currency: 'YER',
                grand: '1500000.00',
                paid: '500000.00',
                remaining: '1000000.00',
                fxGaps: 0,
                title: 'إجمالي الديون',
                subtitle: 'عميل باسم طويل جداً لاختبار المساحة',
                paidLabel: 'المدفوع',
                remainingLabel: 'المتبقي',
                fxGapText: '',
                emptyText: '',
                onPickCurrency: () {},
                action: DebtReportButton(onTap: () => taps++),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'no overflow at $width');
      await tester.tap(find.byType(DebtReportButton));
      expect(taps, 1);
      expect(find.byTooltip('التقارير'), findsOneWidget);
    }
  });
}
