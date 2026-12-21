// Owner 21-12: a product priced 2000 «ريال يمني قديم», sold on an invoice in
// «ريال يمني جديد»: only the currency's name changed, the price stayed 2000.
// The price must be converted by itself — for every currency of the world,
// with no internet too — with a pencil to change the rate; the price itself
// can still be typed. Sale and purchase invoices alike.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/services/currency/currency_engine.dart';
import 'package:fyona_flutter/core/services/currency/offline_rates.dart';
import 'package:fyona_flutter/core/utils/currency_formatter.dart';
import 'package:fyona_flutter/features/core_business/data/invoice_line_pricing.dart';
import 'package:fyona_flutter/features/core_business/data/invoice_rate_lookup.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/invoice_line_rate.dart';
import 'package:fyona_flutter/features/purchases/presentation/providers/purchase_providers.dart';
import 'package:fyona_flutter/features/purchases/presentation/widgets/purchase_payment_section.dart';
import 'package:fyona_flutter/features/reports/data/business_report_rates.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/sale_providers.dart';
import 'package:fyona_flutter/features/sales/presentation/widgets/sale_payment_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A device that has never been online: no live table, nothing saved.
class _NoRates extends CurrencyEngine {
  final rates = <String, double>{};

  @override
  Future<void> load({bool forceRefresh = false}) async {}

  @override
  Future<void> refreshIfStale({Duration? maxAge, bool refreshSources = true}) async {
    throw StateError('offline');
  }

  @override
  double? getRate(String from, String to) => from == to ? 1 : rates['$from>$to'];
}

SaleItem _milk({String currency = 'YER_OLD', double price = 2000}) => SaleItem(
      productId: 'p1',
      description: 'حليب',
      unitName: 'قطعة',
      quantity: 1,
      unitPrice: price,
      stock: 10,
      sellPrices: {currency: price},
      priceCurrency: currency,
      originalUnitPrice: price,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    forgetTypedInvoiceRates();
    invoiceRateRetryPause = const Duration(milliseconds: 20);
  });

  test('the table shipped with the app knows every currency of the app — and no Israel', () {
    expect(offlineRate('YER_OLD', 'YER_NEW'), closeTo(1554 / 534, 1e-9));
    expect(2000 * offlineRate('YER_OLD', 'YER_NEW')!, closeTo(5820, 1));
    expect(offlineRate('USD', 'SAR'), 3.75);
    expect(offlineRate('SYP_NEW', 'SYP_OLD'), closeTo(100, 1e-6));
    expect(offlineRate('usd', ' usd '), 1);
    expect(offlineRate('USD', 'XXQ'), isNull);
    expect(offlineRateCurrencies.contains('ILS'), isFalse);
    expect(offlineRateCurrencies.contains('PSS'), isTrue);
    expect(currencyName('PSS', locale: 'ar'), 'شيكل فلسطيني');
    expect(offlineRateCurrencies.length, greaterThan(160));
    for (final code in offlineRateCurrencies) {
      final there = offlineRate(code, 'USD'), back = offlineRate('USD', code);
      expect(there != null && there > 0 && back != null && (there * back - 1).abs() < 1e-9, isTrue, reason: code);
    }
  });

  for (final purchase in [false, true]) {
    testWidgets('${purchase ? 'purchase' : 'sale'}: never online, no saved rate — the price is converted by itself; '
        'the pencil changes the rate; a typed price stays', (tester) async {
      await tester.runAsync(() => AppLocalizations.preload('ar'));
      final engine = _NoRates();
      late WidgetRef ref;
      List<SaleItem> items() =>
          purchase ? ref.read(purchaseDraftProvider).items : ref.read(saleDraftProvider).items;
      void reprice() {
        if (purchase) {
          applyPurchaseInvoiceCurrency(ref, ref.read(purchaseDraftProvider).currency);
        } else {
          applySaleInvoiceCurrency(ref, ref.read(saleDraftProvider).currency);
        }
      }

      await tester.pumpWidget(ProviderScope(
        overrides: [
          currencyEngineProvider.overrideWithValue(engine),
          businessReportRatesProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Consumer(builder: (context, r, _) {
              ref = r;
              final list = purchase ? r.watch(purchaseDraftProvider).items : r.watch(saleDraftProvider).items;
              final cur = purchase ? r.watch(purchaseDraftProvider).currency : r.watch(saleDraftProvider).currency;
              return Column(children: [
                for (final it in list) ...[
                  Text('price:${it.unitPrice}', textDirection: TextDirection.ltr),
                  InvoiceLineRate(item: it, invoiceCurrency: cur, reprice: reprice),
                ],
              ]);
            }),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // The product (2000 old) on an invoice in the new rial.
      if (purchase) {
        ref.read(purchaseDraftProvider.notifier)
          ..addItem(_milk())
          ..setCurrency('YER_NEW');
      } else {
        ref.read(saleDraftProvider.notifier)
          ..addItem(_milk())
          ..setCurrency('YER_NEW');
      }
      reprice();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      final rate = 1554 / 534;
      expect(items().single.unitPrice, closeTo(2000 * rate, .01), reason: 'not 2000 with another name');
      expect(items().single.exchangeRateUsed, closeTo(rate, 1e-9));
      expect(items().single.priceCurrency, 'YER_OLD');
      expect(items().single.originalUnitPrice, 2000);
      expect(find.textContaining('1 ريال يمني قديم = 2.9101 ريال يمني جديد'), findsOneWidget);
      // Nothing stops the invoice: the line has a real rate.
      expect(purchase
          ? ref.read(purchaseDraftProvider.notifier).validateForIssue()
          : ref.read(saleDraftProvider.notifier).validateForIssue(),
          isNot(contains('Rate')));

      // The pencil: the merchant's own rate, 1 old = 3 new → 6000.
      await tester.tap(find.byKey(const Key('invLineRateEdit')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('invLineRateField')), '3');
      await tester.tap(find.byKey(const Key('invLineRateSave')));
      await tester.pumpAndSettle();
      expect(items().single.unitPrice, 6000);
      expect(items().single.exchangeRateUsed, 3);
      expect(find.textContaining('1 ريال يمني قديم = 3 ريال يمني جديد'), findsOneWidget);
      // Another product in the same currency follows the same rate.
      final second = _milk(price: 500).copyWith(description: 'خبز');
      if (purchase) {
        ref.read(purchaseDraftProvider.notifier).addItem(second);
      } else {
        ref.read(saleDraftProvider.notifier).addItem(second);
      }
      reprice();
      await tester.pump();
      expect(items().map((e) => e.unitPrice), [6000, 1500]);
      // The other way round is asked the way it is said: «1 new = ? old» is
      // never shown as 0.33.
      if (purchase) {
        ref.read(purchaseDraftProvider.notifier).setCurrency('USD');
      } else {
        ref.read(saleDraftProvider.notifier).setCurrency('USD');
      }
      reprice();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(items().first.unitPrice, closeTo(2000 / 534, .001));
      expect(find.textContaining('1 دولار أمريكي = 534 ريال يمني قديم'), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('invLineRateEdit')).first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('invLineRateField')), '500');
      await tester.tap(find.byKey(const Key('invLineRateSave')));
      await tester.pumpAndSettle();
      expect(items().map((e) => e.unitPrice), [4, 1]);
      // A new invoice starts from the day's rates again.
      if (purchase) {
        ref.read(purchaseDraftProvider.notifier).reset();
      } else {
        ref.read(saleDraftProvider.notifier).reset();
      }
      expect(isTypedInvoiceRate('YER_OLD', 'USD'), isFalse);
      await tester.pump(const Duration(milliseconds: 200));
    });
  }

  test('the live or saved rate comes before the shipped table; the merchant\'s typed rate before both', () {
    final engine = _NoRates()..rates['YER_OLD>YER_NEW'] = 2.5;
    expect(knownInvoiceRate(engine, 'YER_OLD', 'YER_NEW'), 2.5);
    setTypedInvoiceRate('YER_OLD', 'YER_NEW', 3);
    expect(knownInvoiceRate(engine, 'YER_OLD', 'YER_NEW'), 3);
    expect(knownInvoiceRate(engine, 'YER_NEW', 'YER_OLD'), closeTo(1 / 3, 1e-12));
    final priced = resolveSalePrices([_milk()], 'YER_NEW', (a, b) => invoiceLineRate(engine, a, b));
    expect(priced.single.unitPrice, 6000);
    // A price kept in the invoice's own currency is used as it is.
    final own = resolveSalePrices(
        [_milk().copyWith(sellPrices: {'YER_OLD': 2000, 'YER_NEW': 5500})], 'YER_NEW', (a, b) => invoiceLineRate(engine, a, b));
    expect(own.single.unitPrice, 5500);
    expect(InvoiceLineRate.sourceOf(own.single, 'YER_NEW'), isNull);
    // A price typed by hand is never converted over.
    final manual = _milk().copyWith(unitPrice: 7000, priceManual: true, manualPriceCurrency: 'YER_NEW');
    expect(resolveSalePrices([manual], 'YER_NEW', (a, b) => invoiceLineRate(engine, a, b)).single.unitPrice, 7000);
    expect(InvoiceLineRate.sourceOf(manual, 'YER_NEW'), isNull);
    forgetTypedInvoiceRates();
    expect(knownInvoiceRate(engine, 'YER_OLD', 'YER_NEW'), 2.5);
  });

  test('a product added from the search box or by a scanner carries the currency of its price', () {
    final product = {
      'id': 'p1',
      'name': 'حليب',
      'price': 2000,
      'cost_price': 1500,
      'prices': [
        {'currency': 'yer_old', 'price': '2000', 'buy_price': 1500},
        {'currency': 'SAR', 'price': 14, 'buy_price': null},
      ],
    };
    const line = SaleItem(productId: 'p1', description: 'حليب', unitName: 'قطعة', quantity: 1, unitPrice: 2000, stock: 5);
    final engine = _NoRates();
    double? rate(String a, String b) => invoiceLineRate(engine, a, b) ?? offlineRate(a, b);
    // Base unit: the product's own prices, each in its currency.
    final sale = pricedInvoiceLine(line, product, baseUnit: true);
    expect(sale.sellPrices, {'YER_OLD': 2000.0, 'SAR': 14.0});
    expect(sale.priceCurrency, 'YER_OLD');
    expect(resolveSalePrices([sale], 'YER_NEW', rate).single.unitPrice, closeTo(5820.22, .01));
    expect(resolveSalePrices([sale], 'SAR', rate).single.unitPrice, 14, reason: 'its own price in that currency');
    expect(resolveSalePrices([sale], 'YER_OLD', rate).single.unitPrice, 2000);
    // A carton with its own price: one price, in the product's first currency.
    final carton = pricedInvoiceLine(line.copyWith(unitPrice: 22000, factor: 12), product, baseUnit: false);
    expect(carton.sellPrices, {'YER_OLD': 22000.0});
    expect(resolveSalePrices([carton], 'YER_NEW', rate).single.unitPrice, closeTo(22000 * 1554 / 534, .01));
    // Purchase: the buy price where there is one, else the sale price.
    final buy = pricedInvoiceLine(line.copyWith(unitPrice: 1500), product, baseUnit: true, buy: true);
    expect(buy.sellPrices, {'YER_OLD': 1500.0, 'SAR': 14.0});
    expect(resolvePurchasePrices([buy], 'YER_NEW', rate).single.unitPrice, closeTo(1500 * 1554 / 534, .01));
    // A product with no listed prices is left as it was.
    expect(identical(pricedInvoiceLine(line, {'id': 'p1', 'price': 5}, baseUnit: true), line), isTrue);
  });
}
