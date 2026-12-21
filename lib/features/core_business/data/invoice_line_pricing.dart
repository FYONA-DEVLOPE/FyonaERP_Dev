import '../../sales/presentation/providers/sale_providers.dart';

double _number(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// The product's own prices, one per currency it is priced in ([buy]: the
/// purchase price where it has one, else the sale price).
Map<String, double> productPricesByCurrency(Map product, {bool buy = false}) {
  final out = <String, double>{};
  for (final e in (product['prices'] as List?)?.whereType<Map>() ?? const <Map>[]) {
    final cur = '${e['currency'] ?? ''}'.toUpperCase();
    if (cur.isEmpty) continue;
    out[cur] = _number(buy && e['buy_price'] != null ? e['buy_price'] : e['price']);
  }
  return out;
}

/// Owner 21-12: a product priced 2000 «ريال يمني قديم» kept the figure 2000
/// on an invoice in «ريال يمني جديد» — only the currency's name changed.
/// A line added from the search box or by a scanner did not carry the
/// currency its price is in (the multi-picker's lines did), so nothing could
/// convert it. Every way of adding a product now goes through here.
///
/// [baseUnit]: the line sells the product's base unit, whose prices per
/// currency are the product's own. Another unit has one price of its own,
/// kept in the product's first currency.
SaleItem pricedInvoiceLine(SaleItem line, Map product, {required bool baseUnit, bool buy = false}) {
  final prices = productPricesByCurrency(product, buy: buy);
  if (prices.isEmpty) return line;
  final first = prices.keys.first;
  return line.copyWith(
    sellPrices: baseUnit ? prices : {first: line.unitPrice},
    priceCurrency: first,
    originalUnitPrice: baseUnit ? (prices[first] ?? line.unitPrice) : line.unitPrice,
  );
}
