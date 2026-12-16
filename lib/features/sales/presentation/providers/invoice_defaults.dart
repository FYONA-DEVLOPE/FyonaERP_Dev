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

/// What the merchant chose with the pencil beside «الدفع» (owner 16-12):
/// the payment mode and the account (its bank and currency) every new
/// invoice of that kind starts with. Kept per branch on this device, sale
/// and purchase apart — changing one never changes the other.
class InvoiceDefaults {
  /// 0 paid in full, 1 partial, 2 credit; null: not chosen (paid in full).
  final int? mode;

  /// Null or gone from the branch: the Cash account, as before.
  final String? accountId;
  const InvoiceDefaults({this.mode, this.accountId});

  static const none = InvoiceDefaults();
}

String _defaultsKey(String kind, String place) => 'invoice_defaults_v1_${kind}_$place';

/// [kind]: `sale` or `purchase`.
Future<InvoiceDefaults> loadInvoiceDefaults(String kind, String place) async {
  try {
    final sp = await SharedPreferences.getInstance();
    final mode = sp.getInt('${_defaultsKey(kind, place)}_mode');
    final account = sp.getString('${_defaultsKey(kind, place)}_account');
    return InvoiceDefaults(
      mode: mode != null && mode >= 0 && mode <= 2 ? mode : null,
      accountId: (account ?? '').isEmpty ? null : account,
    );
  } catch (_) {
    return InvoiceDefaults.none;
  }
}

Future<void> saveInvoiceDefaults(String kind, String place, InvoiceDefaults d) async {
  try {
    final sp = await SharedPreferences.getInstance();
    final key = _defaultsKey(kind, place);
    d.mode == null ? await sp.remove('${key}_mode') : await sp.setInt('${key}_mode', d.mode!);
    d.accountId == null ? await sp.remove('${key}_account') : await sp.setString('${key}_account', d.accountId!);
  } catch (_) {}
}

/// Accounts a new invoice was given by default: alone, they are not
/// something the merchant entered (leaving the page asks nothing).
final Set<String> invoiceDefaultAccountIds = {};

SalePaymentRow _rowOf(Map<String, String> a) {
  final bank = a['bank'] ?? '';
  final name = a['name'] ?? '';
  final cash = _isCash(a);
  return SalePaymentRow(
    accountId: a['id']!,
    accountName: bank.isEmpty ? name : (name.isEmpty ? bank : '$bank - $name'),
    bankName: bank,
    currency: (a['currency'] ?? '').toUpperCase(),
    amount: 0,
    exchangeRate: 1,
    rateSource: 'same',
    method: cash ? 'cash' : 'bank',
  );
}

/// The account a new invoice of [kind] is paid into: the one chosen with
/// the pencil while the branch still has it, otherwise the Cash account.
Future<SalePaymentRow?> defaultPaymentRow(
  List<Map<String, String>> accounts,
  String place,
  String kind, [
  InvoiceDefaults? chosen,
]) async {
  final d = chosen ?? await loadInvoiceDefaults(kind, place);
  SalePaymentRow? row;
  if (d.accountId != null) {
    for (final a in accounts) {
      if (a['id'] == d.accountId && (a['currency'] ?? '').isNotEmpty) row = _rowOf(a);
    }
  }
  row ??= await defaultCashRow(accounts, place);
  if (row != null) invoiceDefaultAccountIds.add(row.accountId);
  return row;
}

/// The currency of the invoice just issued (kept per branch, this device).
Future<void> rememberInvoiceCurrency(String place, String currency) async {
  if (currency.isEmpty) return;
  try {
    await (await SharedPreferences.getInstance()).setString(_prefKey(place), currency);
  } catch (_) {}
}
