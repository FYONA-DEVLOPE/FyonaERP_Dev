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

  // Owner 21-12b: the same pencil on a debt invoice (a new debt on a customer
  // or a supplier) — the account, its currency, and partial payment or debt.
  testWidgets('debt invoice: its own choice, never «paid in full», apart from the ordinary invoice', (tester) async {
    InvoiceDefaults? saved;
    SalePaymentRow? savedRow;
    await saveInvoiceDefaults('sale', 'org|branch', const InvoiceDefaults(mode: 0, accountId: 'cash-sar'));
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Center(
          child: InvoiceDefaultsPencil(
            kind: 'sale',
            debt: true,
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
    await tester.tap(find.byKey(const Key('invoice-defaults-pencil-sale_debt')));
    await tester.pumpAndSettle();
    expect(find.text('الافتراضي لفاتورة دين العميل'), findsOneWidget);
    expect(find.text('طريقة الدين'), findsOneWidget);
    // starts as a debt; the choices are partial payment and debt only
    await tester.tap(find.byKey(const Key('invoice-defaults-mode')));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byKey(const Key('invoice-defaults-save'))));
    expect(find.text(l10n.translate('salePaidFull')), findsNothing);
    expect(find.text(l10n.translate('salePaidCredit')), findsWidgets);
    await tester.tap(find.text(l10n.translate('salePaidPartial')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-defaults-save')));
    await tester.pumpAndSettle();
    expect(saved!.mode, 1);
    expect(savedRow!.accountId, 'cash-sar', reason: 'partial payment goes into an account');
    expect((await loadInvoiceDefaults('sale_debt', 'org|branch')).mode, 1);
    // the ordinary sale invoice and the supplier's debt keep their own
    expect((await loadInvoiceDefaults('sale', 'org|branch')).mode, 0);
    expect((await loadInvoiceDefaults('purchase_debt', 'org|branch')).mode, isNull);
  });

  testWidgets('debt invoice: saved as «دين» with no account takes no account by itself', (tester) async {
    InvoiceDefaults? saved;
    SalePaymentRow? savedRow = const SalePaymentRow(accountId: 'x', accountName: 'x', amount: 0);
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Center(
          child: InvoiceDefaultsPencil(
            kind: 'purchase',
            debt: true,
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
    await tester.tap(find.byKey(const Key('invoice-defaults-pencil-purchase_debt')));
    await tester.pumpAndSettle();
    expect(find.text('الافتراضي لفاتورة دين المورد'), findsOneWidget);
    await tester.tap(find.byKey(const Key('invoice-defaults-save')));
    await tester.pumpAndSettle();
    expect(saved!.mode, 2);
    expect(savedRow, isNull);
    final d = await loadInvoiceDefaults('purchase_debt', 'org|branch');
    expect((d.mode, d.accountId), (2, null));
  });
}
