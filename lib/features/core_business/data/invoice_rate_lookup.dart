import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/currency/currency_engine.dart';
import '../../reports/data/business_report_rates.dart';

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

String _key(String from, String to) =>
    '${from.trim().toUpperCase()}>${to.trim().toUpperCase()}';

/// What is known now, without waiting. 0 = no rate (manual entry).
double knownInvoiceRate(CurrencyEngine engine, String from, String to) {
  if (from.isEmpty || to.isEmpty) return 0;
  if (from == to) return 1;
  final r = engine.getRate(from, to);
  if (r != null && r > 0) return r;
  return _known[_key(from, to)] ?? 0;
}

/// Finds the rate (see above) and remembers it for [knownInvoiceRate].
Future<double> resolveInvoiceRate(WidgetRef ref, String from, String to) async {
  if (from.isEmpty || to.isEmpty) return 0;
  if (from == to) return 1;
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
  if (rate == null || !rate.isFinite || rate <= 0) return 0;
  _known[_key(from, to)] = rate;
  return rate;
}
