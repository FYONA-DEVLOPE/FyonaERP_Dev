import 'currencies.dart';
import 'package:intl/intl.dart';

double num0(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0;
  return 0;
}

String str(dynamic v, [String def = '']) => v == null ? def : v.toString();

Map<String, dynamic> map(dynamic v) => v is Map ? v.map((k, x) => MapEntry(k.toString(), x)) : <String, dynamic>{};

List<Map<String, dynamic>> maps(dynamic v) => v is List ? [for (final x in v) map(x)] : const [];

DateTime? date(dynamic v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;

int decimalsOf(String cur) => const {'KWD': 3, 'BHD': 3, 'OMR': 3, 'YER': 0, 'YER_OLD': 0, 'YER_NEW': 0}[cur.toUpperCase()] ?? 2;

String fmtMoney(double v, String cur) {
  final d = decimalsOf(cur);
  final f = NumberFormat.decimalPatternDigits(locale: 'en', decimalDigits: d);
  return '${f.format(v)} ${curLabel(cur)}';
}

/// Money with the currency's flag in front (screens only — not the PDF).
String fmtMoneyF(double v, String cur) {
  final f = flagOf(cur);
  return f.isEmpty ? fmtMoney(v, cur) : '$f ${fmtMoney(v, cur)}';
}

String fmtUsd(double v) => '\$${NumberFormat.decimalPatternDigits(locale: 'en', decimalDigits: 2).format(v)}';

String curLabel(String c) => switch (c.toUpperCase()) {
      // Same names as the users app: YER = new rial, YER_OLD = old rial.
      'YER_OLD' => 'YER old',
      'YER' || 'YER_NEW' => 'YER new',
      final x => x,
    };

String fmtDate(DateTime? d, String lang) =>
    d == null ? '—' : DateFormat('d MMM y', lang == 'en' ? 'en' : 'ar').format(d);

String fmtDateTime(DateTime? d, String lang) =>
    d == null ? '—' : DateFormat('d MMM y · h:mm a', lang == 'en' ? 'en' : 'ar').format(d);

String isoDay(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
