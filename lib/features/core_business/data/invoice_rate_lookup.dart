import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/currency/currency_engine.dart';
import '../../../core/services/currency/offline_rates.dart';
import '../../reports/data/business_report_rates.dart';
import '../../sales/presentation/providers/sale_providers.dart';

/// Exchange rate for a payment whose account currency differs from the
/// invoice currency (owner 14-12: «the automatic rate does not come»).
///
/// The invoice screens asked the currency engine directly; on a device
/// where nothing had loaded the engine's saved table yet (the computer
/// edition has no Personal section doing it) the answer was «no rate» and
/// the merchant had to type it. Now the same sources the branch transfers
/// use are tried in order: the saved table (loaded first), the rates the
/// reports keep, then one fresh fetch when online.
final _known = <String, double>{};

/// Rates the merchant typed on the invoice in hand (the pencil): above every
/// other source until the invoice is issued or left.
final _typed = <String, double>{};

/// The merchant's own rate for this invoice: 1 [from] = [rate] [to].
void setTypedInvoiceRate(String from, String to, double rate) {
  if (from.isEmpty || to.isEmpty || from == to || !rate.isFinite || rate <= 0) return;
  _typed[_key(from, to)] = rate;
  _typed[_key(to, from)] = 1 / rate;
}

/// A new invoice starts from the rates of the day again.
void forgetTypedInvoiceRates() => _typed.clear();

bool isTypedInvoiceRate(String from, String to) => _typed.containsKey(_key(from, to));

String _key(String from, String to) =>
    '${from.trim().toUpperCase()}>${to.trim().toUpperCase()}';

/// What is known now, without waiting. 0 = no rate (manual entry).
double knownInvoiceRate(CurrencyEngine engine, String from, String to) {
  if (from.isEmpty || to.isEmpty) return 0;
  if (from == to) return 1;
  final typed = _typed[_key(from, to)];
  if (typed != null) return typed;
  final r = engine.getRate(from, to);
  if (r != null && r > 0) return r;
  return _known[_key(from, to)] ?? 0;
}

/// Finds the rate (see above) and remembers it for [knownInvoiceRate].
Future<double> resolveInvoiceRate(WidgetRef ref, String from, String to) async {
  if (from.isEmpty || to.isEmpty) return 0;
  if (from == to) return 1;
  final typed = _typed[_key(from, to)];
  if (typed != null) return typed;
  final engine = ref.read(currencyEngineProvider);
  final reports = ref.read(businessReportRatesProvider);

  Future<double?> fromReports() async {
    try {
      final fx = await reports?.read();
      final unit = BigInt.from(10).pow(8);
      final value = fx?.convert(unit, from, to);
      if (value == null || value <= BigInt.zero) return null;
      return value / unit;
    } catch (_) {
      return null;
    }
  }

  double? rate;
  try {
    await engine.load();
    rate = engine.getRate(from, to);
    rate ??= await fromReports();
    if (rate == null || rate <= 0) {
      try {
        await engine
            .refreshIfStale(maxAge: Duration.zero)
            .timeout(const Duration(seconds: 8));
      } catch (_) {}
      rate = engine.getRate(from, to) ?? await fromReports();
    }
  } catch (_) {}
  // Owner 21-12: never «no rate» — with no internet and nothing saved, the
  // table shipped with the app answers for every currency (the merchant
  // sees the rate and changes it with the pencil).
  if (rate == null || !rate.isFinite || rate <= 0) rate = offlineRate(from, to);
  if (rate == null || !rate.isFinite || rate <= 0) return 0;
  _known[_key(from, to)] = rate;
  return rate;
}

/// How long to wait before asking for a missing rate again (tests shorten).
Duration invoiceRateRetryPause = const Duration(seconds: 5);

final _healing = <String>{};
var _warmed = false;

/// True for a payment row that still shows «1 X = ?»: another currency than
/// the invoice's and no rate yet.
bool _lacksRate(SalePaymentRow r, String invoiceCurrency) =>
    r.currency.isNotEmpty &&
    invoiceCurrency.isNotEmpty &&
    r.currency != invoiceCurrency &&
    r.exchangeRate <= 0;

/// Owner 15-12: a payment split over two currencies still asked for the
/// rate by hand. The rate was looked for once, at the moment the account
/// was picked; when the sources had not answered by then the row stayed
/// «يدوي» for good. Now a row without a rate keeps being filled by itself
/// as soon as a rate is known (the merchant can still type his own: a typed
/// rate is above zero and is never touched).
///
/// [current] reads the draft's (invoice currency, rows) now; [apply] stores
/// the rows. Called from the payment section's build; cheap when nothing
/// is missing.
void keepInvoiceRatesFilled(
  BuildContext context,
  WidgetRef ref, {
  required (String, List<SalePaymentRow>) Function() current,
  required void Function(String currency, List<SalePaymentRow> rows) apply,
}) {
  final engine = ref.read(currencyEngineProvider);
  if (!_warmed) {
    // The table is brought before the first account is picked.
    _warmed = true;
    unawaited(engine.refreshIfStale().catchError((_) {}));
  }
  final (currency, rows) = current();
  final pairs = {
    for (final r in rows)
      if (_lacksRate(r, currency)) (r.currency, currency),
  };
  for (final (from, to) in pairs) {
    final key = _key(from, to);
    if (!_healing.add(key)) continue;
    unawaited(() async {
      try {
        for (var attempt = 0; attempt < 12; attempt++) {
          if (!context.mounted) return;
          final (nowCurrency, nowRows) = current();
          if (nowCurrency != to || !nowRows.any((r) => r.currency == from && _lacksRate(r, to))) {
            return;
          }
          var rate = knownInvoiceRate(engine, from, to);
          if (rate <= 0) rate = await resolveInvoiceRate(ref, from, to);
          if (!context.mounted) return;
          if (rate > 0) {
            final (c, list) = current();
            if (c != to) return;
            var changed = false;
            final next = [
              for (final r in list)
                if (r.currency == from && _lacksRate(r, to))
                  () {
                    changed = true;
                    return r.copyWith(
                      exchangeRate: rate,
                      rateSource: 'auto',
                      rateTimestamp: DateTime.now(),
                    );
                  }()
                else
                  r,
            ];
            if (changed) apply(c, next);
            return;
          }
          await Future<void>.delayed(invoiceRateRetryPause);
        }
      } catch (_) {
      } finally {
        _healing.remove(key);
      }
    }());
  }
}

/// The first account (it names the invoice currency) was changed: every
/// other row converts into the NEW currency — its old rate was for the old
/// one. A rate the sources do not know becomes «no rate» (filled later by
/// [keepInvoiceRatesFilled] or typed).
List<SalePaymentRow> reRateInvoiceRows(
  CurrencyEngine engine,
  List<SalePaymentRow> rows,
  String invoiceCurrency, {
  int? except,
}) => [
  for (var i = 0; i < rows.length; i++)
    if (i == except || rows[i].currency.isEmpty)
      rows[i]
    else
      () {
        final r = rows[i];
        final rate = knownInvoiceRate(engine, r.currency, invoiceCurrency);
        return r.copyWith(
          exchangeRate: rate <= 0 ? 0 : rate,
          rateSource: r.currency == invoiceCurrency
              ? 'same'
              : rate > 0
              ? 'auto'
              : 'manual',
          rateTimestamp: r.currency == invoiceCurrency ? null : DateTime.now(),
        );
      }(),
];


/// Owner 19-12: a product priced in «ريال يمني جديد» on an invoice in «ريال
/// يمني قديم» stopped the invoice with «حدّد سعر الصرف». The payment rows
/// were already filled from every saved source; the product LINES asked the
/// engine alone, which on a device that had not loaded its saved table yet
/// knows nothing. The lines now use the same sources (saved table first —
/// it works with no internet — then the reports' rates, then one fetch).
///
/// The currencies a line's price may have to be converted from.
Set<String> invoiceLineSources(List<SaleItem> items, String currency) => {
  for (final it in items)
    for (final from in [
      if (it.priceManual) it.manualPriceCurrency else it.priceCurrency,
      if (!it.priceManual && it.priceCurrency == null)
        it.sellPrices?.keys.firstOrNull,
    ])
      if (from != null && from.isNotEmpty && from != currency) from,
};

/// The rate for a product line, from what is known now (null = none yet).
double? invoiceLineRate(CurrencyEngine engine, String from, String to) {
  final r = knownInvoiceRate(engine, from, to);
  return r > 0 ? r : null;
}

/// Finds every rate the lines still lack. True when at least one was found
/// (the caller then prices the lines again).
Future<bool> resolveInvoiceLineRates(
  WidgetRef ref,
  List<SaleItem> items,
  String currency,
) async {
  if (currency.isEmpty) return false;
  final engine = ref.read(currencyEngineProvider);
  var found = false;
  for (final from in invoiceLineSources(items, currency)) {
    if (knownInvoiceRate(engine, from, currency) > 0) continue;
    if (await resolveInvoiceRate(ref, from, currency) > 0) found = true;
  }
  return found;
}
