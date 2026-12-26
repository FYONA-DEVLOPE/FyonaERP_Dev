part of 'directory_database.dart';

/// No live FX is used. A historic amount may only be converted with the
/// quote pinned to that line when it was issued. Missing cost/FX stays
/// unknown; a partial total is never presented as the full total.
extension BusinessProductStatistics on BusinessLedger {
  Future<Map<String, dynamic>> commerceProductStats(
    BusinessLedgerAccess access,
    String product, {
    String? from,
    String? to,
    String? displayCurrency,
    // The Falcon reads totals for every product: the movement list (the
    // costliest part) is for the statistics screen only.
    bool movements = true,
    // The Falcon's engine: the same totals net of returns, with the dates of
    // the sales, the purchases and the expiry of what is left.
    DateTime? history,
    // With rates, every figure is in [displayCurrency] whatever currency each
    // invoice and each batch was in: the invoice's own rate first, else the
    // saved rate of its day, exactly as the reports value it.
    BusinessReportFx? fx,
  }) {
    final branch = _branch(access, BusinessLedgerAction.readInventory);
    final showCost = access._actions.contains(
      BusinessLedgerAction.readInventoryCost,
    );
    final showProfit = access._actions.contains(
      BusinessLedgerAction.readInventoryProfit,
    );
    final since = from == null ? null : DateTime.parse(from);
    final through = to == null ? null : DateTime.parse(to);
    final until = through == null
        ? null
        : DateTime(through.year, through.month, through.day + 1);
    return _directory._transaction((txn) async {
      final card = (await txn.query(
        _commerceProducts,
        columns: ['cost_currency', 'name', 'unit', 'min_stock_4', 'is_service', 'image', 'created_us'],
        where: 'branch_id = ? AND id = ? AND deleted_us IS NULL',
        whereArgs: [branch, product],
      )).singleOrNull;
      if (card == null) {
        throw const BusinessLedgerError(BusinessLedgerProblem.invalidProduct);
      }
      // The stock on hand NOW (not limited to the chosen period), so the
      // statistics screen shows the quantity beside what was sold.
      final onHand = (await txn.query(
        _commerceStock,
        columns: ['quantity_milli'],
        where: 'branch_id = ? AND product_id = ?',
        whereArgs: [branch, product],
      )).singleOrNull;
      final currencies = [
        for (final row in await txn.query(
          _commercePrices,
          columns: ['currency'],
          where: 'branch_id = ? AND product_id = ?',
          whereArgs: [branch, product],
          orderBy: 'rowid',
        ))
          row['currency'] as String,
      ];
      final rows = await txn.rawQuery(
        '''
        SELECT l.*, i.invoice_type, i.currency, i.date AS invoice_date,
          i.date, i.created_us AS posted_us
        FROM $_commerceLines l JOIN $_commerceInvoices i
          ON i.branch_id = l.branch_id AND i.id = l.invoice_id
        WHERE l.branch_id = ? AND l.product_id = ? AND i.deleted_us IS NULL
          AND i.status NOT IN ('draft', 'cancelled')
          ${from == null ? '' : 'AND i.date >= ?'}
          ${to == null ? '' : 'AND i.date <= ?'}
        ORDER BY i.date, i.created_us, i.id
      ''',
        [branch, product, ?from, ?to],
      );
      final selected = displayCurrency?.trim().toUpperCase();
      final display =
          selected != null &&
              (fx != null || currencies.isEmpty || currencies.contains(selected))
          ? businessCurrency(selected)
          : currencies.firstOrNull ??
                rows.firstOrNull?['currency'] as String? ??
                card['cost_currency'] as String? ??
                'SAR';

      final salesIds = <Object?>{};
      final purchaseIds = <Object?>{};
      var saleQty = BigInt.zero;
      var buyQty = BigInt.zero;
      final sales = _StockStatTotal();
      final purchases = _StockStatTotal();
      final costs = _StockStatTotal();
      final profits = _StockStatTotal();
      final dated = history == null
          ? null
          : await _SalesHistory.read(txn, branch, product, history, display, fx);
      for (final row in rows) {
        final money = row['currency'] as String;
        final price = row['price_currency'] as String?;
        final rate = row['exchange_rate'] as String?;
        final totalMinor = row['total_minor'] as int;
        final base = row['base_micro'] as int;
        final at = fx == null
            ? null
            : _reportOperationUs({...row, 'created_us': row['posted_us']});
        void sum(_StockStatTotal target, int? amount) => target.add(
          amount, money, display, price, rate, fx: fx, at: at);
        if (totalMinor != 0) dated?.currencies.add(money);
        final back = dated?.returned[row['id']];
        if (row['invoice_type'] == 'sale') {
          final kept = back == null ? base : max(0, base - back.base(row));
          salesIds.add(row['invoice_id']);
          saleQty += BigInt.from(kept);
          sum(sales, totalMinor - (back?.total ?? 0));
          final recent = dated?.sale(row, kept) ?? false;
          if (recent) sum(dated!.sales90, totalMinor - (back?.total ?? 0));
          if (showCost || showProfit) {
            final cost =
                row['cost_total_minor'] as int? ??
                (row['is_service'] == 1
                    ? null
                    : await _commerceCapturedCost(
                        txn,
                        branch,
                        row['id'] as String,
                        money,
                        price,
                        rate,
                        base,
                      ));
            if (cost == null && fx != null && row['is_service'] != 1) {
              // Batches bought in a currency the invoice does not know: each
              // one is valued from its own.
              final spent = await dated!.consumed(
                txn, branch, row['id'] as String, base, back, at!);
              if (showCost) costs.addPrecise(spent);
              if (showProfit) {
                final kept = _StockStatTotal();
                sum(kept, totalMinor - (back?.total ?? 0));
                final net = spent == null || kept.incomplete
                    ? null
                    : kept._precise - spent;
                profits.addPrecise(net);
                if (recent) dated.profit90.addPrecise(net);
              }
              continue;
            }
            // What came back to the shelf gives its cost back; what came
            // back spoiled does not.
            final costBack = back?.costBack(row, cost) ?? 0;
            if (showCost) sum(costs, cost == null ? null : cost - costBack);
            if (showProfit) {
              final booked =
                  row['profit_minor'] as int? ??
                  (cost == null ? null : totalMinor - cost);
              final net = booked == null
                  ? null
                  : booked - (back?.total ?? 0) + costBack;
              sum(profits, net);
              if (recent) sum(dated!.profit90, net);
            }
          }
        } else {
          purchaseIds.add(row['invoice_id']);
          buyQty += BigInt.from(
            back == null ? base : max(0, base - back.base(row)),
          );
          sum(purchases, totalMinor - (back?.total ?? 0));
          dated?.purchase(row);
        }
      }
      return {
        'name': card['name'],
        'image': _deviceInventoryImage(card['image']),
        'unit': card['unit'],
        'is_service': card['is_service'] == 1,
        'stock': onHand == null
            ? 0
            : _commerceDecimal(onHand, 'quantity_milli', 1000),
        'min_stock': _commerceDecimal(card, 'min_stock_4', 10000),
        'display_currency': display,
        'priced_currencies': currencies,
        'fx_incomplete':
            sales.incomplete ||
            purchases.incomplete ||
            (showCost && costs.incomplete) ||
            (showProfit && profits.incomplete),
        'sales_total': sales.display,
        'sales_quantity': saleQty.toDouble() / 1000000,
        'sales_count': salesIds.length,
        'purchases_total': purchases.display,
        'purchases_quantity': buyQty.toDouble() / 1000000,
        'purchases_count': purchaseIds.length,
        'cogs': showCost ? costs.display : null,
        'profit': showProfit ? profits.display : null,
        if (dated != null)
          'history': dated.toJson(card['created_us'] as int, showProfit),
        'movements': movements
            ? await _productMovements(
                txn,
                branch,
                product,
                showCost: showCost,
                limit: 200,
                from: since,
                until: until,
              )
            : const [],
      };
    });
  }
}

/// The dated side of a product's statistics, for the Falcon's engine: the
/// quantity kept by customers in each week (0 = the seven days ending on
/// [today]), the last 90 days' money, purchase days, and what is left by
/// expiry date.
final class _SalesHistory {
  _SalesHistory(
    this.today, this.returned, this.lots, this.display, this.fx, this.unitCost);
  final String display;
  final BusinessReportFx? fx;

  /// What one piece of the stock at hand cost, from the batches that are
  /// left, each in its own currency; null when they do not tell.
  final double? unitCost;

  /// The currencies his invoices and batches are in.
  final currencies = <String>{};
  final DateTime today;
  final Map<Object?, _ReturnedLine> returned;
  final List<List<Object?>> lots;
  final weeks = <int, BigInt>{};
  final buys = <int>{};
  final sales90 = _StockStatTotal(), profit90 = _StockStatTotal();
  var qty90 = BigInt.zero, back = BigInt.zero;
  int? first, last, firstBuy;

  static const maxWeeks = 130;

  static Future<_SalesHistory> read(
    DatabaseExecutor db,
    String branch,
    String product,
    DateTime today,
    String display,
    BusinessReportFx? fx,
  ) async {
    final returned = <Object?, _ReturnedLine>{};
    for (final row in await db.rawQuery(
      '''
      SELECT t.item_id, t.quantity_micro, t.total_minor,
        EXISTS (SELECT 1 FROM $_commerceMovements m
          WHERE m.branch_id = r.branch_id AND m.reference_id = r.id
            AND m.product_id = t.product_id
            AND m.movement_type = 'sale_return_no_stock') AS spoiled
      FROM $_commerceReturnLines t JOIN $_commerceReturns r
        ON r.branch_id = t.branch_id AND r.id = t.return_id
      WHERE t.branch_id = ? AND t.product_id = ? AND r.status = 'confirmed'
      ''',
      [branch, product],
    )) {
      (returned[row['item_id']] ??= _ReturnedLine()).add(row);
    }
    // The very batches a return refilled, as the reports cost it.
    if (returned.isNotEmpty) {
      for (final row in await db.rawQuery(
        '''
        SELECT c.item_id, c.quantity_micro, c.restored_micro, c.unit_cost_4,
          c.currency
        FROM $_commerceConsumptions c JOIN $_commerceLines l
          ON l.branch_id = c.branch_id AND l.id = c.item_id
        WHERE l.branch_id = ? AND l.product_id = ? AND EXISTS (
          SELECT 1 FROM $_commerceReturnLines t
          WHERE t.branch_id = l.branch_id AND t.item_id = l.id)
        ''',
        [branch, product],
      )) {
        returned[row['item_id']]?.slices.add(row);
      }
    }
    final lots = [
      for (final row in await db.rawQuery(
        '''
        SELECT expiry_date, SUM(remaining_micro) AS micro FROM $_commerceLots
        WHERE branch_id = ? AND product_id = ? AND remaining_micro > 0
          AND expiry_date IS NOT NULL
        GROUP BY expiry_date ORDER BY expiry_date LIMIT 60
        ''',
        [branch, product],
      ))
        [(row['micro'] as int) / 1000000, row['expiry_date']],
    ];
    final bought = <String>{};
    double? unitCost;
    if (fx != null) {
      var value = BigInt.zero, left = 0;
      var told = true;
      for (final row in await db.rawQuery(
        '''
        SELECT currency, unit_cost_4, source, remaining_micro FROM $_commerceLots
        WHERE branch_id = ? AND product_id = ? AND remaining_micro > 0
        ''',
        [branch, product],
      )) {
        final code = row['currency'] as String?;
        final cost = row['unit_cost_4'] as int;
        final qty = row['remaining_micro'] as int;
        left += qty;
        if (!_reportDocumentedLotCost(code, cost, row['source'])) {
          told = false;
          continue;
        }
        bought.add(code!);
        final v = fx.convert(BigInt.from(cost) * BigInt.from(qty), code, display);
        if (v == null) {
          told = false;
        } else {
          value += v;
        }
      }
      if (told && left > 0) {
        unitCost = value.toDouble() / left / 10000;
      }
    }
    return _SalesHistory(
      DateTime.utc(today.year, today.month, today.day),
      returned,
      lots,
      display,
      fx,
      unitCost,
    )..currencies.addAll(bought);
  }

  /// The cost of a sold line that stayed sold, in [display].
  Future<BigInt?> consumed(
    DatabaseExecutor db,
    String branch,
    String item,
    int expected,
    _ReturnedLine? back,
    int at,
  ) async {
    var value = BigInt.zero, quantity = 0, restored = 0;
    var refilled = BigInt.zero;
    for (final row in await db.rawQuery(
      '''
      SELECT c.quantity_micro, c.restored_micro, c.unit_cost_4, c.currency,
        l.source
      FROM $_commerceConsumptions c JOIN $_commerceLots l
        ON l.branch_id = c.branch_id AND l.id = c.lot_id
      WHERE c.branch_id = ? AND c.item_id = ?
      ''',
      [branch, item],
    )) {
      final code = row['currency'] as String?;
      final cost = row['unit_cost_4'] as int;
      if (!_reportDocumentedLotCost(code, cost, row['source'])) return null;
      BigInt? worth(Object? micro) => fx!.convert(
        BigInt.from(cost) * BigInt.from(micro as int),
        code!,
        display,
        operationUs: at,
      );
      final all = worth(row['quantity_micro']);
      final again = worth(row['restored_micro']);
      if (all == null || again == null) return null;
      currencies.add(code!);
      value += all;
      refilled += again;
      quantity += row['quantity_micro'] as int;
      restored += row['restored_micro'] as int;
    }
    if (quantity != expected) return null;
    return back == null || restored == 0 ? value : value - refilled;
  }

  int _ago(Object? date) {
    final d = DateTime.tryParse('$date');
    if (d == null) return 0;
    return max(0, today.difference(DateTime.utc(d.year, d.month, d.day)).inDays);
  }

  /// Books a sale line; true when it is in the last 90 days.
  bool sale(_CommerceRow row, int kept) {
    final ago = _ago(row['invoice_date']);
    back += BigInt.from((row['base_micro'] as int) - kept);
    if (kept > 0) {
      first = max(first ?? ago, ago);
      last = min(last ?? ago, ago);
      final week = ago ~/ 7;
      if (week < maxWeeks) {
        weeks[week] = (weeks[week] ?? BigInt.zero) + BigInt.from(kept);
      }
    }
    if (ago >= 91) return false;
    qty90 += BigInt.from(kept);
    return true;
  }

  void purchase(_CommerceRow row) {
    final ago = _ago(row['invoice_date']);
    firstBuy = max(firstBuy ?? ago, ago);
    buys.add(ago);
  }

  Map<String, Object?> toJson(int createdUs, bool showProfit) {
    final created = DateTime.fromMicrosecondsSinceEpoch(createdUs);
    double base(BigInt v) => v.toDouble() / 1000000;
    return {
      'w': {for (final e in weeks.entries) '${e.key}': base(e.value)},
      'first': first,
      'last': last,
      'age': [_ago(created.toIso8601String()), first ?? 0, firstBuy ?? 0]
          .reduce(max),
      'q90': base(qty90),
      's90': sales90.display,
      'p90': showProfit ? profit90.display : null,
      'ret': base(back),
      'buys': (buys.toList()..sort()).take(12).toList(),
      'lots': lots,
      'unit_cost': unitCost,
      'currencies': currencies.toList()..sort(),
    };
  }
}

/// What came back of one invoice line, over all its returns.
final class _ReturnedLine {
  var _micro = 0, _shelf = 0, total = 0;
  final slices = <_CommerceRow>[];

  void add(_CommerceRow row) {
    final q = row['quantity_micro'] as int;
    _micro += q;
    if (row['spoiled'] != 1) _shelf += q;
    total += row['total_minor'] as int;
  }

  static int _share(int whole, int part, int of) => of <= 0
      ? 0
      : BusinessMoney.roundRatio(
          BigInt.from(whole) * BigInt.from(min(part, of)),
          BigInt.from(of),
        ).toInt();

  /// The returned quantity in the product's base unit.
  int base(_CommerceRow line) => _share(
    line['base_micro'] as int,
    _micro,
    line['quantity_micro'] as int,
  );

  /// The cost that went back to the shelf: that of the batches refilled when
  /// they account for the whole return, else the line's average.
  int costBack(_CommerceRow line, int? cost) {
    if (cost == null) return 0;
    var whole = BigInt.zero, part = BigInt.zero, restored = 0;
    for (final s in slices) {
      final unit = BigInt.from(s['unit_cost_4'] as int);
      whole += unit * BigInt.from(s['quantity_micro'] as int);
      part += unit * BigInt.from(s['restored_micro'] as int);
      restored += s['restored_micro'] as int;
    }
    final shelf = _share(
      line['base_micro'] as int, _shelf, line['quantity_micro'] as int);
    if (whole > BigInt.zero &&
        restored == shelf &&
        {for (final s in slices) s['currency']}.length == 1) {
      return BusinessMoney.roundRatio(BigInt.from(cost) * part, whole).toInt();
    }
    return _share(cost, _shelf, line['quantity_micro'] as int);
  }
}

final _statPrecision = BigInt.from(100000000);

BusinessRate? _frozenPriceQuote(String? price, String money, String? rate) {
  if (price == null || money == price || rate == null) return null;
  try {
    return BusinessRate(price, money, rate);
  } on FormatException {
    return null;
  }
}

final class _StockStatTotal {
  BigInt _precise = BigInt.zero;
  bool incomplete = false;

  void add(
    int? minor,
    String money,
    String target,
    String? price,
    String? rate, {
    BusinessReportFx? fx,
    int? at,
  }) {
    if (minor == 0) return;
    final quote = _frozenPriceQuote(price, money, rate);
    if (minor != null && fx != null) {
      addPrecise(
        fx.convert(
          BigInt.from(minor) * _statPrecision,
          money,
          target,
          operationUs: at,
          frozen: quote,
        ),
      );
      return;
    }
    if (minor == null || (money != target && quote?.from != target)) {
      incomplete = true;
      return;
    }
    final precise = BigInt.from(minor) * _statPrecision;
    _precise += money == target ? precise : quote!.originalScaled(precise);
  }

  /// An amount already in the target currency; null: it has no known value.
  void addPrecise(BigInt? amount) {
    if (amount == null) {
      incomplete = true;
    } else {
      _precise += amount;
    }
  }

  String? get display => incomplete
      ? null
      : BusinessMoney.displayTotal(
          BusinessMoney.roundRatio(_precise, _statPrecision),
        );
}

Future<int?> _commerceCapturedCost(
  DatabaseExecutor db,
  String branch,
  String item,
  String money,
  String? price,
  String? rate,
  int expected, {
  bool outstandingOnly = false,
}) async {
  final rows = await db.query(
    _commerceConsumptions,
    where: 'branch_id = ? AND item_id = ?',
    whereArgs: [branch, item],
  );
  var quantity = 0;
  var precise = BigInt.zero;
  final quote = _frozenPriceQuote(price, money, rate);
  for (final row in rows) {
    final qty =
        (row['quantity_micro'] as int) -
        (outstandingOnly ? row['restored_micro'] as int : 0);
    if (qty == 0) continue;
    final currency = row['currency'] as String?;
    final cost4 = row['unit_cost_4'] as int;
    if (currency == null || (currency != money && quote?.from != currency)) {
      return null;
    }
    final cost = BigInt.from(cost4) * BigInt.from(qty);
    precise += currency == money ? cost : quote!.convertScaled(cost);
    quantity += qty;
  }
  return quantity != expected
      ? null
      : BusinessMoney.roundRatio(precise, _statPrecision).toInt();
}
