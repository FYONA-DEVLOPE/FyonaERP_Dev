import 'package:dio/dio.dart';

import '../../../../core/network/api_exceptions.dart';
import '../../../core_business/data/local_directory/directory_database.dart';
import '../../../core_business/data/local_directory/directory_party.dart';
import '../../../core_business/data/local_directory/directory_scope.dart';
import 'sara_display.dart';

/// Why the app said no, in the words its own screens use. [code] picks the
/// button that solves it.
class SaraRefusal implements Exception {
  const SaraRefusal(this.code, this.ar, this.en);
  final String code, ar, en;

  Map<String, dynamic> toJson() => {
        'success': false, 'refused': true, 'code': code,
        'error': ar, 'message': ar, 'message_en': en,
      };

  @override
  String toString() => ar;
}

/// A bank's name without «بنك», «ال» and letter variants, so «الراجحي»,
/// «راجحي» and «بنك الراجحي» are one bank.
String saraBankKey(String name) {
  var t = name.trim().toLowerCase()
      .replaceAll(RegExp('[\u064B-\u065F\u0640]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'\s+'), ' ');
  t = t.replaceFirst(RegExp(r'^(?:البنك|بنك|bank)\s+'), '').replaceFirst(RegExp(r'\s+(?:bank|بنك)$'), '');
  return [for (final w in t.split(' ')) w.startsWith('ال') && w.length > 4 ? w.substring(2) : w].join(' ');
}

String _type(Object? raw) => '${raw ?? ''}'.trim().toLowerCase() == 'savings' ? 'savings' : 'checking';

SaraRefusal saraDuplicateBank(String bank, String currency, String type) => SaraRefusal(
      'DUPLICATE_ACCOUNT',
      'عندك في «$bank» حساب ${type == 'savings' ? 'توفير' : 'جاري'} بعملة ${saraCurrencyLabel(currency, arabic: true)} من قبل. '
          'كل بنك يقبل العملة مرتين فقط: حساب جاري وحساب توفير.',
      'You already have a ${type == 'savings' ? 'savings' : 'checking'} account in ${saraCurrencyLabel(currency, arabic: false)} at “$bank”. '
          'A bank takes each currency twice only: one checking and one savings account.',
    );

SaraRefusal saraCurrencyOff(Iterable<String> codes) {
  final ar = codes.map((c) => saraCurrencyLabel(c, arabic: true)).join('، ');
  final en = codes.map((c) => saraCurrencyLabel(c, arabic: false)).join(', ');
  return SaraRefusal('CURRENCY_NOT_ENABLED',
      'عملة «$ar» غير مفعّلة في هذا القسم. فعّلها من «تخصيص العملات» ثم اطلب العملية من جديد.',
      '“$en” is not enabled in this section. Enable it in “Customize currencies”, then ask again.');
}

/// Every currency an operation names, at any depth.
Set<String> saraBodyCurrencies(Object? node) {
  final out = <String>{};
  void walk(Object? n) {
    if (n is Map) {
      n.forEach((k, v) {
        if ((k == 'currency' || '$k'.endsWith('_currency')) && '${v ?? ''}'.trim().isNotEmpty) {
          out.add('$v'.trim().toUpperCase());
        } else if (v is Map || v is List) {
          walk(v);
        }
      });
    } else if (n is List) {
      n.forEach(walk);
    }
  }

  walk(node);
  return out;
}

const _accountKeys = {'account_id', 'bank_account_id', 'from_account_id', 'to_account_id'};

Set<String> _accountIds(Object? node) {
  final out = <String>{};
  void walk(Object? n) {
    if (n is Map) {
      n.forEach((k, v) {
        if (_accountKeys.contains(k) && '${v ?? ''}'.isNotEmpty) {
          out.add('$v');
        } else if (v is Map || v is List) {
          walk(v);
        }
      });
    } else if (n is List) {
      n.forEach(walk);
    }
  }

  walk(node);
  return out;
}

/// Only an operation that names money or an account has something to ask
/// about; matching (reconciliation) works on the accounts as they are.
bool saraRulesApply(String path, Map<String, dynamic> body) =>
    !path.startsWith('/reconciliation') &&
    (path.startsWith('/banking/') || saraBodyCurrencies(body).isNotEmpty || _accountIds(body).isNotEmpty);

/// The rules the app's screens apply before they save, applied to Sara too:
/// she can do what the user can, never more (owner 25-12c). Returns the
/// refusal, or null when the operation may go on. [body] may be corrected
/// (the bank's name as it is already written in the app).
SaraRefusal? saraBusinessRules({
  required String method,
  required String path,
  required Map<String, dynamic> body,
  required Set<String> enabled,
  required List<Map> accounts,
}) {
  final verb = method.toUpperCase();
  if (verb == 'GET' || verb == 'DELETE' || path.startsWith('/business/project-settings')) return null;
  final used = saraBodyCurrencies(body);
  final ids = _accountIds(body);
  final inPath = RegExp(r'^/banking/accounts/([^/]+)/').firstMatch(path)?.group(1);
  if (inPath != null) ids.add(inPath);
  for (final a in accounts) {
    if (ids.contains('${a['id']}')) used.add('${a['currency'] ?? ''}'.toUpperCase());
  }
  used.remove('');
  final off = used.difference({for (final c in enabled) c.toUpperCase()});
  if (off.isNotEmpty) return saraCurrencyOff(off);

  final edit = verb == 'PUT' ? RegExp(r'^/banking/accounts/([^/]+)$').firstMatch(path)?.group(1) : null;
  if ((verb == 'POST' && path == '/banking/accounts') || edit != null) {
    final own = accounts.where((a) => '${a['id']}' == edit).firstOrNull;
    final asked = '${body['bank_name'] ?? own?['bank_name'] ?? ''}'.trim();
    if (asked.isEmpty) return null;
    final key = saraBankKey(asked);
    final same = accounts.where((a) => saraBankKey('${a['bank_name'] ?? ''}') == key).toList();
    if (edit == null && same.isNotEmpty) body['bank_name'] = '${same.first['bank_name']}';
    final currency = '${body['currency'] ?? own?['currency'] ?? ''}'.toUpperCase();
    final type = _type(body['account_type'] ?? own?['account_type']);
    if (same.any((a) => '${a['id']}' != edit && '${a['currency']}'.toUpperCase() == currency && _type(a['account_type']) == type)) {
      return saraDuplicateBank('${same.first['bank_name']}', currency, type);
    }
  }
  return null;
}

/// Any error of the app as a clear reason. A class's own name (which a
/// released app shows as «Instance of 'erb'») never reaches the user.
SaraRefusal saraReason(Object error) {
  if (error is SaraRefusal) return error;
  if (error is BusinessLedgerError) {
    final (ar, en) = switch (error.problem) {
      BusinessLedgerProblem.invalidAmount => ('المبلغ غير صحيح. اكتب مبلغًا أكبر من صفر.', 'The amount is not valid. Enter an amount above zero.'),
      BusinessLedgerProblem.invalidAccount => ('الحساب غير متاح أو بياناته ناقصة.', 'The account is unavailable or incomplete.'),
      BusinessLedgerProblem.insufficientBalance => ('الرصيد في الحساب لا يكفي لهذه العملية.', 'The account balance is not enough for this operation.'),
      BusinessLedgerProblem.currencyMismatch => ('عملة العملية تختلف عن عملة الحساب.', 'The currency differs from the account currency.'),
      BusinessLedgerProblem.invalidTransfer => ('التحويل غير صحيح. اختر حسابين مختلفين.', 'The transfer is not valid. Choose two different accounts.'),
      BusinessLedgerProblem.noDebtInCurrency => ('لا يوجد دين بهذه العملة على هذا الطرف.', 'There is no debt in this currency for this party.'),
      BusinessLedgerProblem.missingRate => ('لا يوجد سعر صرف لهاتين العملتين.', 'There is no exchange rate for these currencies.'),
      BusinessLedgerProblem.invalidInvoice => ('بيانات الفاتورة ناقصة أو غير صحيحة.', 'The invoice details are missing or not valid.'),
      BusinessLedgerProblem.invoiceChanged => ('تغيّرت الفاتورة للتو. افتحها وراجعها ثم أعد الطلب.', 'The invoice has just changed. Review it and ask again.'),
      BusinessLedgerProblem.noChanges => ('لا يوجد تغيير لحفظه.', 'There is nothing to change.'),
      BusinessLedgerProblem.commandConflict => ('هذه العملية نُفذت من قبل.', 'This operation was already carried out.'),
      BusinessLedgerProblem.sharedCashRequiresArbitration => ('حساب الكاش مستخدم من جهاز آخر الآن. حاول بعد قليل.', 'The cash account is in use on another device. Try again shortly.'),
      BusinessLedgerProblem.duplicateBankAccount => ('هذا الحساب موجود من قبل في نفس البنك، بنفس العملة ونفس النوع.', 'This account already exists at the same bank, in the same currency and type.'),
      BusinessLedgerProblem.cannotDeleteLastCash => ('لا يمكن حذف آخر حساب كاش.', 'The last cash account cannot be deleted.'),
      BusinessLedgerProblem.accountChanged => ('تغيّر الحساب أثناء العملية. راجعه ثم أعد الطلب.', 'The account changed meanwhile. Review it and ask again.'),
      BusinessLedgerProblem.currencyHasPayments => ('على هذه العملة مدفوعات مسجلة، فلا يمكن تغييرها.', 'This currency has recorded payments, so it cannot be changed.'),
      BusinessLedgerProblem.invalidProduct => ('بيانات المنتج ناقصة أو غير صحيحة.', 'The product details are missing or not valid.'),
      BusinessLedgerProblem.duplicateProductCode => ('يوجد منتج آخر بنفس الباركود أو الرمز.', 'Another product has the same barcode or code.'),
      BusinessLedgerProblem.stockChanged => ('تغيّرت كمية المخزون للتو. راجعها ثم أعد الطلب.', 'The stock has just changed. Review it and ask again.'),
      BusinessLedgerProblem.insufficientStock => ('الكمية المتوفرة في المخزون لا تكفي.', 'There is not enough stock.'),
      BusinessLedgerProblem.invalidEmployee => ('بيانات الموظف ناقصة أو غير صحيحة.', 'The employee details are missing or not valid.'),
    };
    final code = switch (error.problem) {
      BusinessLedgerProblem.duplicateBankAccount => 'DUPLICATE_ACCOUNT',
      BusinessLedgerProblem.insufficientBalance => 'INSUFFICIENT_BALANCE',
      _ => 'RULE',
    };
    return SaraRefusal(code, ar, en);
  }
  if (error is DirectoryValidation) {
    return switch (error.problem) {
      DirectoryValidationProblem.duplicateName => const SaraRefusal('DUPLICATE_NAME', 'هذا الاسم مسجل من قبل. اختر اسمًا آخر.', 'This name is already registered. Choose another one.'),
      DirectoryValidationProblem.duplicatePhone => const SaraRefusal('DUPLICATE_PHONE', 'رقم الهاتف مسجل من قبل لاسم آخر.', 'This phone number already belongs to another name.'),
      _ => const SaraRefusal('RULE', 'الاسم أو رقم الهاتف غير صحيح.', 'The name or phone number is not valid.'),
    };
  }
  if (error is DirectoryAccessDenied) {
    return const SaraRefusal('NOT_ALLOWED', 'صلاحياتك في هذا الفرع لا تسمح بهذه العملية.', 'Your permissions in this branch do not allow this.');
  }
  if (error is SharedCatalogReadOnly) {
    return const SaraRefusal('NOT_ALLOWED', 'هذا الصنف مشترك بين الفروع، ويُعدّل من الفرع المالك له.', 'This item is shared between branches and is edited from its own branch.');
  }
  if (error is ApiException) return SaraRefusal('RULE', error.message, error.message);
  if (error is DioException) {
    final data = error.response?.data;
    final detail = data is Map ? data['detail'] ?? data['message'] : null;
    final text = detail is Map ? detail['message'] : detail;
    if (text is String && text.trim().isNotEmpty) return SaraRefusal('RULE', text.trim(), text.trim());
    return const SaraRefusal('NETWORK', 'تعذر الاتصال. تحقق من الإنترنت ثم أعد الطلب.', 'No connection. Check the internet and ask again.');
  }
  // A StateError / ArgumentError / FormatException written by the app
  // itself carries its sentence; anything else has no words of its own.
  final text = switch (error) {
    StateError(:final message) => message,
    ArgumentError(:final message) => '${message ?? ''}',
    FormatException(:final message) => message,
    _ => '',
  }.trim();
  if (text.length <= 300 && RegExp('[ء-ي]').hasMatch(text)) return SaraRefusal('RULE', text, text);
  return const SaraRefusal('RULE', 'رفض التطبيق العملية. راجع البيانات ثم أعد الطلب.', 'The app refused the operation. Review the details and ask again.');
}
