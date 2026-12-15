import 'package:shared_preferences/shared_preferences.dart';

import 'sale_providers.dart';

/// Owner 15-12: an invoice is ready to issue as soon as its products are
/// added — cash party, paid in full, into the Cash account. Every one of
/// these stays an ordinary field the merchant can tap and change.
const _cashNames = {'كاش', 'cash', 'الكاش', ''};

bool _isCash(Map<String, String> a) =>
    _cashNames.contains((a['bank'] ?? '').trim().toLowerCase());

String _prefKey(String place) => 'invoice_cash_currency_v1_$place';

/// The Cash account a new invoice is paid into: the cash currency this
/// branch last invoiced in on this device, otherwise its first Cash account.
/// Null when the branch has no Cash account (the field then stays empty).
Future<SalePaymentRow?> defaultCashRow(
  List<Map<String, String>> accounts,
  String place,
) async {
  final cash = [
    for (final a in accounts)
      if (_isCash(a) && (a['id'] ?? '').isNotEmpty && (a['currency'] ?? '').isNotEmpty) a,
  ];
  if (cash.isEmpty) return null;
  String? last;
  try {
    last = (await SharedPreferences.getInstance()).getString(_prefKey(place));
  } catch (_) {}
  final a = cash.firstWhere((x) => x['currency'] == last, orElse: () => cash.first);
  final bank = a['bank'] ?? '';
  final name = a['name'] ?? '';
  return SalePaymentRow(
    accountId: a['id']!,
    accountName: bank.isEmpty ? name : (name.isEmpty ? bank : '$bank - $name'),
    bankName: bank,
    currency: a['currency']!,
    amount: 0,
    exchangeRate: 1,
    rateSource: 'same',
    method: 'cash',
  );
}

/// The currency of the invoice just issued (kept per branch, this device).
Future<void> rememberInvoiceCurrency(String place, String currency) async {
  if (currency.isEmpty) return;
  try {
    await (await SharedPreferences.getInstance()).setString(_prefKey(place), currency);
  } catch (_) {}
}
