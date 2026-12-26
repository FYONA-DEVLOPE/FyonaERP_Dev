import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/config/directory_pilot_build.dart';
import 'package:fyona_flutter/core/services/currency/offline_rates.dart';
import 'package:fyona_flutter/features/core_business/data/local_commerce/local_commerce_api.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/core_business/data/local_ledger/business_money.dart';
import 'package:fyona_flutter/features/core_business/data/local_ledger/business_report_fx.dart';
import 'package:fyona_flutter/features/inventory/domain/falcon_device_summary.dart';
import 'package:uuid/uuid.dart';

import 'support/directory_test_keys.dart';

/// Owner 26-12-2026: the Falcon's report in ANY currency of the world, from
/// purchases and sales each in its own currency, without a difference. The
/// expected figures are worked out here by another method: exact fractions
/// over a hand-kept list of what was bought and sold.
String _id() => const Uuid().v4();

final class Q {
  Q(BigInt n, BigInt d) : n = n ~/ n.gcd(d), d = d ~/ n.gcd(d);
  factory Q.of(num v) {
    final s = v is int ? '$v' : v.toString();
    final e = s.split('e');
    final parts = e[0].split('.');
    final f = parts.length > 1 ? parts[1] : '';
    var n = BigInt.parse('${parts[0]}$f'), d = BigInt.from(10).pow(f.length);
    if (e.length > 1) {
      final x = int.parse(e[1]);
      x < 0 ? d *= BigInt.from(10).pow(-x) : n *= BigInt.from(10).pow(x);
    }
    return n == BigInt.zero ? Q(BigInt.zero, BigInt.one) : Q(n, d);
  }
  final BigInt n, d;
  Q operator +(Q o) => _q(n * o.d + o.n * d, d * o.d);
  Q operator -(Q o) => _q(n * o.d - o.n * d, d * o.d);
  Q operator *(Q o) => _q(n * o.n, d * o.d);
  Q operator /(Q o) => _q(n * o.d, d * o.n);
  static Q _q(BigInt a, BigInt b) =>
      a == BigInt.zero ? Q(BigInt.zero, BigInt.one) : Q(a, b);
  double get v => (n * BigInt.from(10).pow(15) ~/ d).toDouble() / 1e15;
}

final zero = Q.of(0);

void main() {
  final workspace = DirectoryWorkspace(
    server: DirectoryPilotBuild.baseUrl, accountId: _id(), organizationId: _id());
  late Directory root;
  late DirectoryPilotStore store;
  late DirectoryAccess access;
  late BusinessLedgerAccess auth;

  // 1 dollar in every currency; the rials as their two markets quote them.
  Q perDollar(String c) => Q.of(offlineRate('USD', c)!);
  Q rate(String from, String to) => perDollar(to) / perDollar(from);
  final fx = BusinessReportFx([
    for (final c in offlineRateCurrencies)
      if (c != 'USD' && c != 'YER') ('USD', c, '${offlineRate('USD', c)}', null),
  ]);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('falcon-fx-');
    store = DirectoryPilotStore(root: () async => root, keys: FixtureDirectoryKeys());
    access = DirectoryAccess(
      workspace: workspace, branchId: _id(),
      readable: DirectoryPartyKind.values.toSet(),
      writable: DirectoryPartyKind.values.toSet(), financialCutover: true);
    auth = BusinessLedgerAccess(access, BusinessLedgerAction.values.toSet());
    await store.remember(access, {
      'status': 'active', 'business_setup_completed': true,
      'sections': {'business': {'active': true,
        'end_date': DateTime.now().add(const Duration(days: 1)).toIso8601String()}},
    });
  });
  tearDown(() async {
    await store.close();
    await root.delete(recursive: true);
  });

  if (!DirectoryPilotBuild.signupEnabled) return;

  Future<T> on<T>(Future<T> Function(BusinessLedger) run) =>
      store.withLedger(auth, () => access, run);

  LocalCommerceBridge bridge({bool Function(String)? can}) => LocalCommerceBridge(
      store, () => access, can ?? (_) => true, fx: () async => fx);

  Future<String> party(DirectoryPartyKind kind) async => (await store.add(
        access, kind, id: _id(), name: 'Party ${kind.name}')).id;

  Future<String> issue(BusinessInvoiceKind kind, String party, String money,
      String product, int qty, int minor, {BusinessRate? quote}) async =>
      (await on((l) => l.issueCommerceDocument(auth,
            commandId: _id(), kind: kind, currency: money, partyId: party,
            lines: [CommerceIssueLine(description: 'x', quantity: '$qty',
                unitMinor: minor, productId: product,
                priceCurrency: quote?.from, priceRate: quote)],
          )))['id'] as String;

  test('one product bought and sold in eight currencies: every world currency',
      () async {
    final p = (await on((l) => l.createCommerceProduct(auth,
        commandId: _id(), name: 'Tea', unit: 'box', price: 3000, costPrice: 1500,
        costCurrency: 'YER_OLD', stock: 10,
        prices: [{'currency': 'YER_OLD', 'price': 3000}, {'currency': 'EUR', 'price': 5.5}],
    )))['id'] as String;
    final supplier = await party(DirectoryPartyKind.supplier);
    final customer = await party(DirectoryPartyKind.customer);
    // (qty, unit cost, currency), first in first out.
    final lots = [(10, Q.of(1500), 'YER_OLD')];
    var bought = <(Q, String)>[];
    for (final (money, qty, minor) in [
      ('USD', 12, 287), ('SAR', 20, 1099), ('CNY', 15, 2033), ('YER_NEW', 30, 465050)]) {
      await issue(BusinessInvoiceKind.purchase, supplier, money, p, qty, minor);
      lots.add((qty, Q.of(minor) / Q.of(100), money));
      bought.add((Q.of(minor * qty) / Q.of(100), money));
    }
    final sold = <(int, Q, String)>[];
    String? euros;
    for (final (money, qty, minor) in [
      ('YER_OLD', 7, 299900), ('YER_NEW', 9, 899950), ('USD', 6, 579), ('SAR', 11, 2175),
      ('EUR', 8, 533), ('SYP_NEW', 4, 71000), ('INR', 13, 48050)]) {
      final invoice = await issue(BusinessInvoiceKind.sale, customer, money, p, qty, minor);
      if (money == 'EUR') euros = invoice;
      sold.add((qty, Q.of(minor) / Q.of(100), money));
    }

    // What it all comes to in [to], by the list above.
    Map<String, Q> expected(String to) {
      Q sum(Iterable<Q> xs) => xs.fold(zero, (a, b) => a + b);
      final sales = sum([for (final (q, u, c) in sold) Q.of(q) * u * rate(c, to)]);
      var need = sold.fold(0, (a, s) => a + s.$1);
      var cost = zero, left = zero, pieces = 0;
      for (final (q, u, c) in lots) {
        final take = need < q ? need : q;
        need -= take;
        cost += Q.of(take) * u * rate(c, to);
        left += Q.of(q - take) * u * rate(c, to);
        pieces += q - take;
      }
      return {'sales': sales, 'cogs': cost, 'profit': sales - cost,
        'purchases': sum([for (final (a, c) in bought) a * rate(c, to)]),
        'value': left, 'cost_price': left / Q.of(pieces)};
    }

    var checked = 0;
    for (final to in offlineRateCurrencies) {
      if (to == 'SYP' || to == 'YER') continue; // names of the new pound and rial
      final row = (await bridge().falconFigures('product', p, to)).items.single;
      expect(row['fx_incomplete'], isFalse, reason: to);
      final want = expected(to);
      for (final f in ['sales', 'cogs', 'profit', 'purchases']) {
        // Hundredths are the ledger's own unit; an invoice cost is stored to
        // the hundredth of ITS currency (never more than half of one a sale).
        final slack = f == 'sales' || f == 'purchases'
            ? 0.0051
            : 0.0101 + sold.fold(0.0, (a, s) => a + .005 * rate(s.$3, to).v);
        expect(row[f], closeTo(want[f]!.v, slack), reason: '$f in $to');
        checked++;
      }
      expect(row['cost_price'], closeTo(want['cost_price']!.v,
          want['cost_price']!.v * 1e-9 + 1e-12), reason: 'cost $to');
      // The price list has euros and old rials; every other one from the first.
      expect(row['sell_price'],
          closeTo(to == 'EUR' ? 5.5 : 3000 * rate('YER_OLD', to).v,
              1e-7 * (1 + 3000 * rate('YER_OLD', to).v)), reason: 'price $to');
      final rates = row['rates'] as Map;
      for (final (_, _, c) in sold) {
        if (c == to) continue;
        expect(rates[c], closeTo(rate(c, to).v, rate(c, to).v * 1e-6 + 1e-12),
            reason: '1 $c in $to');
      }
      // What leaves the phone keeps the value of the stock.
      final e = falconEngine([row]);
      final sent = (e['items'] as List).single as Map;
      expect((sent['cost'] as num) * (sent['stock'] as num),
          closeTo(want['value']!.v, 0.01 + want['value']!.v * 1e-6), reason: 'value $to');
      expect(e['rates'], isNotEmpty);
    }
    expect(checked, greaterThan(600));

    // A return gives back what it sold for and what it cost, in each currency.
    final item = ((await on((l) => l.commerceInvoice(
            auth, BusinessInvoiceKind.sale, euros!)))!['items'] as List).single['id'] as String;
    final before = {for (final to in ['USD', 'YER_OLD', 'JPY'])
      to: (await bridge().falconFigures('product', p, to)).items.single};
    await on((l) => l.confirmCommerceReturn(auth,
        commandId: _id(), kind: BusinessInvoiceKind.sale, invoiceId: euros!,
        lines: [CommerceReturnLine(itemId: item, quantity: '8')]));
    for (final to in before.keys) {
      final row = (await bridge().falconFigures('product', p, to)).items.single;
      expect(row['sales'], closeTo((before[to]!['sales'] as num) - 42.64 * rate('EUR', to).v, 0.011));
      expect(row['qty_sold'], 50);
      expect((row['profit'] as num) + (row['cogs'] as num), closeTo(row['sales'] as num, 0.021));
    }
  });

  test('the rate written on the invoice wins over the rate of the day', () async {
    final p = (await on((l) => l.createCommerceProduct(auth,
        commandId: _id(), name: 'Oil', unit: 'can', price: 10, costPrice: 4,
        costCurrency: 'USD', stock: 5, prices: [{'currency': 'USD', 'price': 10}],
    )))['id'] as String;
    final customer = await party(DirectoryPartyKind.customer);
    // Priced 10 dollars, sold in old rials at 500 a dollar (the market: 534).
    await issue(BusinessInvoiceKind.sale, customer, 'YER_OLD', p, 2, 500000,
        quote: BusinessRate('USD', 'YER_OLD', '500'));
    final usd = (await bridge().falconFigures('product', p, 'USD')).items.single;
    expect([usd['sales'], usd['cogs'], usd['profit']], [20.0, 8.0, 12.0]);
    final rial = (await bridge().falconFigures('product', p, 'YER_OLD')).items.single;
    expect([rial['sales'], rial['cogs'], rial['profit']], [10000.0, 4000.0, 6000.0]);
    final sar = (await bridge().falconFigures('product', p, 'SAR')).items.single;
    expect(sar['sales'], closeTo(75, .001));
    expect(sar['profit'], closeTo(45, .001));
  });

  test('an unknown currency is told, never guessed; costs stay hidden', () async {
    final p = (await on((l) => l.createCommerceProduct(auth,
        commandId: _id(), name: 'Rice', unit: 'bag', price: 10, costPrice: 4,
        costCurrency: 'USD', stock: 5, prices: [{'currency': 'USD', 'price': 10}],
    )))['id'] as String;
    final customer = await party(DirectoryPartyKind.customer);
    await issue(BusinessInvoiceKind.sale, customer, 'USD', p, 2, 1000);
    final none = LocalCommerceBridge(store, () => access, (_) => true,
        fx: () async => const BusinessReportFx.empty());
    final row = (await none.falconFigures('product', p, 'SAR')).items.single;
    expect(row['fx_incomplete'], isTrue);
    expect(row['sales'], 0);
    final blind = (await bridge(can: (x) => !x.contains('cost') && !x.contains('profit'))
        .falconFigures('product', p, 'SAR')).items.single;
    expect(blind['sales'], closeTo(75, .001));
    expect([blind['cost_price'], blind['cogs'], blind['profit']], [0, 0, 0]);
  });
}
