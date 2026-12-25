import 'dart:convert';

import '../../../../core/utils/currency_formatter.dart';
import 'sara_currency_names.dart';

String saraCurrencyLabel(String code, {required bool arabic}) =>
    (arabic ? saraCurrencyNamesAr : saraCurrencyNamesEn)[code] ?? currencyName(code, locale: arabic ? 'ar' : 'en');

String saraDisplayText(String text, {required bool arabic}) {
  // 35.0 is how a program writes 35.
  text = text.replaceAllMapped(RegExp(r'(\d)\.0(?![\d.])'), (m) => m[1]!);
  if (!arabic) return text;
  text = text.replaceAllMapped(RegExp(r'(?<![\w-])(?:YER_OLD|YER_NEW|[A-Z]{3})(?![\w-])'),
      (m) => saraCurrencyNamesAr.containsKey(m[0]) || isKnownCurrency(m[0]!) ? saraCurrencyLabel(m[0]!, arabic: true) : m[0]!);
  for (final e in {'راجعي': 'راجع', 'تأكدي': 'تأكد', 'أكدي': 'أكد', 'قولي': 'قل',
    'اختاري': 'اختر', 'افتحي': 'افتح', 'استخدمي': 'استخدم', 'تقدري': 'تقدر'}.entries) {
    text = text.replaceAll(e.key, e.value);
  }
  return text;
}

const saraFieldLabels = <String, String>{
  'name': 'الاسم', 'amount': 'المبلغ', 'currency': 'العملة', 'type': 'النوع',
  'from_account_id': 'الحساب المرسل', 'to_account_id': 'الحساب المستلم', 'account_id': 'الحساب',
  'from_currency': 'عملة المصدر', 'to_currency': 'عملة الاستلام', 'exchange_rate': 'سعر الصرف',
  'destination_amount': 'المبلغ المستلم', 'balance': 'رصيد البداية',
  'to_amount': 'المبلغ المستلم',
  'opening_balance': 'رصيد البداية', 'description': 'الوصف', 'notes': 'ملاحظات',
  'target_amount': 'المبلغ المستهدف', 'current_amount': 'المبلغ الحالي', 'due_date': 'موعد السداد',
  'person_name': 'الطرف', 'bank_account_id': 'الحساب البنكي', 'bank_name': 'البنك',
  'account_name': 'اسم الحساب', 'category': 'التصنيف', 'date': 'التاريخ',
  'category_name': 'التصنيف', 'tree_name': 'الشجرة', 'node_name': 'البند', 'merchant_name': 'التاجر',
  'parent_name': 'تحت البند', 'new_parent_name': 'نقله تحت', 'client_name': 'العميل',
  'new_name': 'الاسم الجديد', 'name_ar': 'الاسم بالعربية', 'name_en': 'الاسم بالإنجليزية',
  'new_name_ar': 'الاسم العربي الجديد', 'new_name_en': 'الاسم الإنجليزي الجديد',
  'base_amount': 'المبلغ الأساسي', 'node_type': 'نوع البند',
  'account_type': 'نوع الحساب', 'period': 'المدة', 'frequency': 'التكرار', 'tx_type': 'النوع',
  'debt_type': 'اتجاه الدين', 'deadline': 'تاريخ الهدف', 'operation': 'العملية',
};

/// Choices as the app's own screens name them.
const _saraValuesAr = <String, String>{
  'income': 'دخل', 'expense': 'مصروف', 'transfer': 'تحويل', 'deposit': 'إيداع', 'withdraw': 'سحب',
  'checking': 'جاري', 'savings': 'توفير', 'daily': 'يومية', 'weekly': 'أسبوعية', 'monthly': 'شهرية',
  'yearly': 'سنوية', 'payable': 'دين عليّ', 'receivable': 'دين لي',
};
const _saraValuesEn = <String, String>{'payable': 'I owe', 'receivable': 'Owed to me'};

/// A budget's sections ({name, amount}) as rows: one section, one amount.
List<MapEntry<String, String>> _sectionRows(Object? raw, String? currency, bool arabic) {
  Object? list = raw;
  if (raw is String) {
    try { list = jsonDecode(raw); } catch (_) { return const []; }
  }
  if (list is! List) return const [];
  return [
    for (final c in list)
      if (c is Map && '${c['name'] ?? ''}'.trim().isNotEmpty)
        MapEntry('${c['name']}'.trim(), [
          '${c['amount'] ?? c['allocated_amount'] ?? ''}',
          if (currency != null && currency.isNotEmpty) saraCurrencyLabel(currency, arabic: arabic),
        ].join(' ').trim()),
  ];
}

/// `*_name` params that name what the operation acts on (always shown;
/// other `*_name` keys only label their `*_id`).
const _shownNames = {
  'person_name', 'bank_name', 'account_name', 'category_name', 'tree_name', 'node_name',
  'merchant_name', 'parent_name', 'new_parent_name', 'client_name',
};

String _titled(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

List<MapEntry<String, String>> saraDetailRows(Map<String, dynamic> params, {required bool arabic}) {
  final rows = <MapEntry<String, String>>[];
  for (final e in params.entries) {
    if (e.value == null || e.key == 'token' || e.key == 'idempotency_key' || e.key.endsWith('_label') || e.key.endsWith('_name') && !_shownNames.contains(e.key)) continue;
    if (e.key == 'categories') {
      rows.addAll(_sectionRows(e.value, params['currency']?.toString(), arabic));
      continue;
    }
    // The account is one row, by its name.
    if (e.key == 'account_name' && params['account_id'] != null) continue;
    var value = e.value is double && e.value == (e.value as double).truncateToDouble() && (e.value as double).abs() < 1e15
        ? (e.value as double).toStringAsFixed(0) : e.value.toString();
    if (value.trim().isEmpty) continue;
    if (e.key.endsWith('_id')) {
      value = '${params[e.key.replaceFirst(RegExp(r'_id$'), '_label')] ?? params[e.key.replaceFirst(RegExp(r'_id$'), '_name')] ?? (arabic ? 'محدد في حسابك' : 'Selected account')}';
    }
    if (e.key.contains('currency')) value = saraCurrencyLabel(value, arabic: arabic);
    value = (arabic ? _saraValuesAr : _saraValuesEn)[value] ?? (!arabic && _saraValuesAr.containsKey(value) ? _titled(value) : value);
    rows.add(MapEntry(arabic ? saraFieldLabels[e.key] ?? 'تفصيل العملية' : _titled(e.key.replaceFirst(RegExp(r'_id$'), '').replaceAll('_', ' ')), value));
  }
  return rows;
}

String saraOutcomeMessage(Map<String, dynamic> outcome, {required bool arabic}) {
  if (outcome['success'] == true) return arabic ? 'تم تنفيذ العملية بواسطة سارة.' : 'Operation completed by Sara.';
  final data = outcome['data'];
  final detail = data is Map ? data['message'] ?? data['detail'] : outcome['message'];
  if ('$detail'.contains('رصيد') || '$detail'.toLowerCase().contains('insufficient')) {
    return arabic ? 'لم تُنفذ العملية: الرصيد غير كافٍ. اختر حسابًا آخر أو عدّل المبلغ.'
        : 'Not executed: insufficient balance. Choose another account or adjust the amount.';
  }
  if (outcome['status'] == 422 || detail is List || detail is Map) {
    return arabic ? 'لم تُنفذ العملية: راجع البيانات المطلوبة، بعض الحقول ناقصة أو غير صحيحة.'
        : 'Not executed: check the required fields. Some values are missing or invalid.';
  }
  return arabic ? 'لم يتم تأكيد التنفيذ. ${detail is String ? saraDisplayText(detail, arabic: true) : 'راجع البيانات وسجل العمليات قبل المحاولة مجددًا.'}'
      : 'Execution was not confirmed. Check the operation details and history before retrying.';
}
