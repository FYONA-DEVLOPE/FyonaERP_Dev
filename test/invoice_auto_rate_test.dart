import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/services/currency/currency_engine.dart';
import 'package:fyona_flutter/features/core_business/data/invoice_rate_lookup.dart';
import 'package:fyona_flutter/features/reports/data/business_report_rates.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/invoice_defaults.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/sale_providers.dart';
import 'package:fyona_flutter/features/sales/presentation/widgets/sale_payment_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine extends CurrencyEngine {
  final rates = <String, double>{};
  var fetches = 0;

  @override
  Future<void> load({bool forceRefresh = false}) async {}

  @override
  Future<void> refreshIfStale({Duration? maxAge, bool refreshSources = true}) async {
    fetches++;
  }

  @override
  double? getRate(String from, String to) => from == to ? 1 : rates['$from>$to'];
}

class _Section extends ConsumerWidget {
  const _Section();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final draft = ref.watch(saleDraftProvider);
    keepInvoiceRatesFilled(
      context,
      ref,
      current: () {
        final d = ref.read(saleDraftProvider);
        return (d.currency, d.payments);
      },
      apply: (c, rows) => ref.read(saleDraftProvider.notifier).setCurrencyAndPayments(c, rows),
    );
    return Text([for (final p in draft.payments) '${p.currency}:${p.exchangeRate}:${p.rateSource}'].join(','),
        textDirection: TextDirection.ltr);
  }
}

/// Owner 15-12: a payment split over two currencies still asked for the
/// exchange rate by hand («USD 1 = ? YER_OLD», «يدوي»).
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    invoiceRateRetryPause = const Duration(milliseconds: 50);
  });

  testWidgets('a row left without a rate is filled by itself when the rate arrives', (tester) async {
    final engine = _Engine();
    late ProviderContainer box;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currencyEngineProvider.overrideWithValue(engine),
        businessReportRatesProvider.overrideWithValue(null),
      ],
      child: Consumer(builder: (context, ref, _) {
        box = ProviderScope.containerOf(context);
        return const _Section();
      }),
    ));
    final notifier = box.read(saleDraftProvider.notifier);
    notifier.setPayMode(1);
    // The second account was picked while no source had answered (a
    // currency the table shipped with the app does not know either — since
    // 21-12 every known currency has a rate at once, with no internet).
    notifier.setCurrencyAndPayments('YER_OLD', const [
      SalePaymentRow(accountId: 'a', accountName: 'كاش', currency: 'YER_OLD', amount: 1000),
      SalePaymentRow(
          accountId: 'b', accountName: 'بنك', currency: 'XTS', amount: 2, exchangeRate: 0, rateSource: 'manual'),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(box.read(saleDraftProvider).payments[1].exchangeRate, 0);

    // The sources answer a little later: no tap, no typing.
    engine.rates['XTS>YER_OLD'] = 534;
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    final row = box.read(saleDraftProvider).payments[1];
    expect(row.exchangeRate, 534);
    expect(row.rateSource, 'auto');
    expect(box.read(saleDraftProvider).paid, 1000 + 2 * 534);
    expect(find.textContaining('XTS:534.0:auto'), findsOneWidget);
  });

  testWidgets('a rate the merchant typed is never replaced', (tester) async {
    final engine = _Engine()..rates['USD>YER_OLD'] = 534;
    late ProviderContainer box;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currencyEngineProvider.overrideWithValue(engine),
        businessReportRatesProvider.overrideWithValue(null),
      ],
      child: Consumer(builder: (context, ref, _) {
        box = ProviderScope.containerOf(context);
        return const _Section();
      }),
    ));
    box.read(saleDraftProvider.notifier)
      ..setPayMode(1)
      ..setCurrencyAndPayments('YER_OLD', const [
        SalePaymentRow(accountId: 'a', accountName: 'كاش', currency: 'YER_OLD', amount: 1000),
        SalePaymentRow(
            accountId: 'b', accountName: 'بنك', currency: 'USD', amount: 2, exchangeRate: 540, rateSource: 'manual'),
      ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final row = box.read(saleDraftProvider).payments[1];
    expect(row.exchangeRate, 540);
    expect(row.rateSource, 'manual');
  });

  test('changing the first account re-rates the others into the new invoice currency', () {
    final engine = _Engine()
      ..rates['USD>SAR'] = 3.75
      ..rates['YER_OLD>SAR'] = 0.007;
    final rows = reRateInvoiceRows(
      engine,
      const [
        SalePaymentRow(accountId: 'a', accountName: 'كاش', currency: 'SAR', amount: 10),
        SalePaymentRow(
            accountId: 'b', accountName: 'بنك', currency: 'USD', amount: 2, exchangeRate: 534, rateSource: 'auto'),
        SalePaymentRow(accountId: 'c', accountName: 'بنك', currency: 'SAR', amount: 5, exchangeRate: 140, rateSource: 'auto'),
        SalePaymentRow(accountId: 'd', accountName: 'بنك', currency: 'EUR', amount: 1, exchangeRate: 600, rateSource: 'auto'),
      ],
      'SAR',
      except: 0,
    );
    expect(rows[1].exchangeRate, 3.75);
    expect(rows[1].rateSource, 'auto');
    expect(rows[2].exchangeRate, 1);
    expect(rows[2].rateSource, 'same');
    // Unknown: waits (filled later or typed), never the old currency's rate.
    expect(rows[3].exchangeRate, 0);
    expect(rows[3].rateSource, 'manual');
  });

  test('a new invoice is paid into the Cash account, in the currency last invoiced', () async {
    final accounts = [
      {'id': 'b1', 'bank': 'بنك الكريمي', 'name': 'جاري', 'currency': 'USD'},
      {'id': 'c1', 'bank': 'كاش', 'name': '', 'currency': 'YER_OLD'},
      {'id': 'c2', 'bank': 'كاش', 'name': '', 'currency': 'USD'},
    ];
    var row = await defaultCashRow(accounts, 'o|b');
    expect(row!.accountId, 'c1');
    expect(row.currency, 'YER_OLD');
    expect(row.method, 'cash');
    expect(row.exchangeRate, 1);
    await rememberInvoiceCurrency('o|b', 'USD');
    row = await defaultCashRow(accounts, 'o|b');
    expect(row!.accountId, 'c2');
    // Another branch keeps its own.
    expect((await defaultCashRow(accounts, 'o|other'))!.accountId, 'c1');
    // No Cash account: nothing is invented.
    expect(await defaultCashRow([accounts.first], 'o|b'), isNull);
  });

  test('the defaults alone are not «entered data» (no keep/discard question)', () {
    const cashRow = SalePaymentRow(accountId: 'c1', accountName: 'كاش', currency: 'USD', amount: 0);
    var d = const SaleDraft(idempotencyKey: 'k', customer: SaleCustomer.cash, payMode: 0, payments: [cashRow]);
    expect(d.hasEnteredData, isFalse);
    d = d.copyWith(customer: const SaleCustomer(id: 'x', name: 'عميل'));
    expect(d.hasEnteredData, isTrue);
  });

  // Owner 19-12: a product priced in «ريال يمني جديد» on an invoice in «ريال
  // يمني قديم» stopped the invoice («حدّد سعر الصرف»). The line is priced
  // by the app itself from the saved rates, with no tap and no internet.
  testWidgets('a product line in another currency is priced by itself from the saved rate', (tester) async {
    final engine = _SleepingEngine()..saved['YER_NEW>YER_OLD'] = 0.3;
    late ProviderContainer box;
    late WidgetRef widgetRef;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currencyEngineProvider.overrideWithValue(engine),
        businessReportRatesProvider.overrideWithValue(null),
      ],
      child: Consumer(builder: (context, ref, _) {
        box = ProviderScope.containerOf(context);
        widgetRef = ref;
        return const SizedBox();
      }),
    ));
    final notifier = box.read(saleDraftProvider.notifier);
    notifier.setPayMode(0);
    notifier.setCurrencyAndPayments('YER_OLD', const []);
    notifier.setItems(const [
      SaleItem(
        productId: 'p1',
        description: 'سكر',
        quantity: 2,
        unitPrice: 1000,
        sellPrices: {'YER_NEW': 1000},
        priceCurrency: 'YER_NEW',
        originalUnitPrice: 1000,
      ),
    ]);
    // Nothing loaded the saved table yet: the engine alone knows nothing.
    expect(engine.getRate('YER_NEW', 'YER_OLD'), isNull);
    expect(notifier.validateForIssue(), 'saleErrItemRate');

    applySaleInvoiceCurrency(widgetRef, 'YER_OLD');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    final line = box.read(saleDraftProvider).items.single;
    expect(line.exchangeRateUsed, 0.3);
    expect(line.unitPrice, 300);
    expect(line.priceCurrency, 'YER_NEW');
    expect(line.originalUnitPrice, 1000);
    expect(notifier.validateForIssue(), isNot('saleErrItemRate'));
    expect(engine.fetches, 0, reason: 'the saved rate was enough: no internet was needed');
  });

  test('a line asks only for the currencies it is really priced in', () {
    expect(
      invoiceLineSources(const [
        SaleItem(description: 'a', priceCurrency: 'YER_NEW'),
        SaleItem(description: 'b', priceCurrency: 'YER_OLD'),
        SaleItem(description: 'c', priceManual: true, manualPriceCurrency: 'USD', priceCurrency: 'SAR'),
        SaleItem(description: 'd', sellPrices: {'SAR': 4}),
        SaleItem(description: 'e'),
      ], 'YER_OLD'),
      {'YER_NEW', 'USD', 'SAR'},
    );
  });
}

/// A device where nothing has loaded the saved rates yet (the computer
/// edition has no Personal section doing it): they answer only after
/// [load], and never need the network.
class _SleepingEngine extends CurrencyEngine {
  final saved = <String, double>{};
  var loaded = false;
  var fetches = 0;

  @override
  Future<void> load({bool forceRefresh = false}) async => loaded = true;

  @override
  Future<void> refreshIfStale({Duration? maxAge, bool refreshSources = true}) async {
    fetches++;
  }

  @override
  double? getRate(String from, String to) => from == to ? 1 : (loaded ? saved['$from>$to'] : null);
}
