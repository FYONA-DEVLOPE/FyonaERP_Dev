import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/invoice_defaults.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/sale_providers.dart';
import 'package:fyona_flutter/features/sales/presentation/widgets/invoice_defaults_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _accounts = [
  {'id': 'cash-sar', 'bank': 'كاش', 'name': 'حساب الكاش', 'currency': 'SAR'},
  {'id': 'rajhi-usd', 'bank': 'الراجحي', 'name': 'جاري', 'currency': 'USD'},
];

/// Owner 16-12: a small pencil beside «الدفع» — the merchant sets the bank,
/// the currency and the payment mode every new invoice starts with; the
/// sale invoice's choice never changes the purchase invoice's.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    invoiceDefaultAccountIds.clear();
    BranchScope.organizationId = 'org';
    BranchScope.branchId = 'branch';
    BranchScope.allMode = false;
  });

  test('nothing chosen: the Cash account, paid in full', () async {
    final d = await loadInvoiceDefaults('sale', 'org|branch');
    expect(d.mode, isNull);
    final row = await defaultPaymentRow(_accounts, 'org|branch', 'sale');
    expect(row!.accountId, 'cash-sar');
    expect(row.method, 'cash');
  });

  test('the sale choice is kept, and the purchase invoice keeps its own', () async {
    await saveInvoiceDefaults('sale', 'org|branch', const InvoiceDefaults(mode: 1, accountId: 'rajhi-usd'));
    final sale = await loadInvoiceDefaults('sale', 'org|branch');
    expect((sale.mode, sale.accountId), (1, 'rajhi-usd'));
    final row = await defaultPaymentRow(_accounts, 'org|branch', 'sale');
    expect((row!.accountId, row.currency, row.method), ('rajhi-usd', 'USD', 'bank'));
    // A default account alone is not something the merchant entered.
    expect(SaleDraft(idempotencyKey: 'k', payments: [row]).hasEnteredData, isFalse);

    final purchase = await loadInvoiceDefaults('purchase', 'org|branch');
    expect((purchase.mode, purchase.accountId), (null, null));
    expect((await defaultPaymentRow(_accounts, 'org|branch', 'purchase'))!.accountId, 'cash-sar');
    // Another branch keeps its own too.
    expect((await loadInvoiceDefaults('sale', 'org|other')).accountId, isNull);
  });

  test('a chosen account that left the branch falls back to Cash', () async {
    await saveInvoiceDefaults('sale', 'org|branch', const InvoiceDefaults(mode: 0, accountId: 'gone'));
    expect((await defaultPaymentRow(_accounts, 'org|branch', 'sale'))!.accountId, 'cash-sar');
  });

  testWidgets('the pencil opens the choices and saves them for its own kind', (tester) async {
    InvoiceDefaults? saved;
    SalePaymentRow? savedRow;
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Center(
          child: InvoiceDefaultsPencil(
            kind: 'purchase',
            accounts: () async => _accounts,
            onSaved: (d, row) {
              saved = d;
              savedRow = row;
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    // Small: it never gets in the way of the section's title.
    expect(tester.getSize(find.byKey(const Key('invoice-defaults-pencil-purchase'))).width, lessThanOrEqualTo(32));
    await tester.tap(find.byKey(const Key('invoice-defaults-pencil-purchase')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-defaults-mode')), findsOneWidget);
    expect(find.byKey(const Key('invoice-defaults-account')), findsOneWidget);
    await tester.tap(find.byKey(const Key('invoice-defaults-save')));
    await tester.pumpAndSettle();
    expect(saved!.mode, 0);
    expect(savedRow!.accountId, 'cash-sar');
    expect((await loadInvoiceDefaults('purchase', 'org|branch')).mode, 0);
    expect((await loadInvoiceDefaults('sale', 'org|branch')).mode, isNull);
  });
}
