import '../../../../core/router/route_names.dart';

/// One thing Sara does for the user, as the chat shows it (owner 25-12c):
/// a single message whose state moves on — asked, running, done or refused
/// with the reason — instead of several loose bubbles.
enum SaraOpState {
  /// Waiting for the user's yes (sensitive operations only).
  review,
  running,
  done,

  /// Saved on this phone; still travelling to the user's other devices.
  saved,

  /// A rule of the app said no — the same rule that stops the button.
  refused,
  failed,
  cancelled,

  /// The outcome could not be read (the app closed while it ran).
  unknown,
}

class SaraOperation {
  const SaraOperation({
    required this.state,
    required this.title,
    this.rows = const [],
    this.note = '',
    this.critical = false,
    this.tool,
    this.params = const {},
  });

  final SaraOpState state;

  /// What is being done, in the user's words («إنشاء حساب بنكي باسم جيب»).
  final String title;
  final List<MapEntry<String, String>> rows;

  /// The reason of a refusal or a short remark under the details.
  final String note;
  final bool critical;

  /// Personal section only: what runs when he confirms.
  final String? tool;
  final Map<String, dynamic> params;

  bool get settled => state != SaraOpState.review && state != SaraOpState.running;
  bool get succeeded => state == SaraOpState.done || state == SaraOpState.saved;

  SaraOperation to(SaraOpState state, {String? note, String? title, List<MapEntry<String, String>>? rows}) => SaraOperation(
        state: state,
        title: title ?? this.title,
        rows: rows ?? this.rows,
        note: note ?? this.note,
        critical: critical,
        tool: tool,
        params: params,
      );

  static String label(SaraOpState s, {required bool arabic}) => switch (s) {
        SaraOpState.review => arabic ? 'تحتاج تأكيدك' : 'Needs your confirmation',
        SaraOpState.running => arabic ? 'جاري التنفيذ' : 'Working on it',
        SaraOpState.done => arabic ? 'تم التنفيذ' : 'Done',
        SaraOpState.saved => arabic ? 'تم الحفظ على جهازك' : 'Saved on your device',
        SaraOpState.refused => arabic ? 'لم تُنفذ' : 'Not carried out',
        SaraOpState.failed => arabic ? 'تعذر التنفيذ' : 'Could not be carried out',
        SaraOpState.cancelled => arabic ? 'ألغيت العملية' : 'Cancelled',
        SaraOpState.unknown => arabic ? 'تحقق من النتيجة' : 'Check the result',
      };

  /// The same content as plain words: for copying and for Sara's memory.
  String plain({required bool arabic}) =>
      ['${label(state, arabic: arabic)}: $title', if (note.isNotEmpty) note].join('\n');

  Map<String, dynamic> toJson() => {
        'state': state.name,
        'title': title,
        'rows': [for (final r in rows) [r.key, r.value]],
        'note': note,
        'critical': critical,
      };

  /// From the saved conversation. What was still open when the chat closed
  /// is never shown as if it were live: an unconfirmed operation did not
  /// run, and one that was running must be checked.
  factory SaraOperation.fromJson(Map<String, dynamic> j, {required bool arabic}) {
    final state = SaraOpState.values.firstWhere((s) => s.name == j['state'], orElse: () => SaraOpState.unknown);
    final op = SaraOperation(
      state: state,
      title: '${j['title'] ?? ''}',
      rows: [
        for (final r in j['rows'] is List ? j['rows'] as List : const [])
          if (r is List && r.length == 2) MapEntry('${r[0]}', '${r[1]}'),
      ],
      note: '${j['note'] ?? ''}',
      critical: j['critical'] == true,
    );
    return switch (state) {
      SaraOpState.review => op.to(SaraOpState.cancelled,
          note: arabic ? 'لم تؤكدها فلم يُنفذ شيء. اطلبها مرة ثانية إذا تحتاجها.' : 'You did not confirm it, so nothing was carried out. Ask again if you need it.'),
      SaraOpState.running => op.to(SaraOpState.unknown,
          note: arabic ? 'أُغلقت المحادثة أثناء التنفيذ. تأكد من السجل قبل إعادة الطلب.' : 'The chat closed while this was running. Check the records before asking again.'),
      _ => op,
    };
  }
}

/// What Sara is doing right now, named by the data she is really reading.
/// [path] is an API path (Business) or a tool name (Personal).
String saraStepLabel(String path, {required bool arabic}) {
  final p = path.toLowerCase();
  bool has(String s) => p.contains(s);
  final (ar, en) = has('exchange') || has('currenc')
      ? ('أراجع العملات وسعر الصرف', 'Checking currencies and rates')
      : has('reconciliation')
          ? ('أراجع أرصدة المطابقة', 'Checking the reconciliation balances')
          : has('bank') || has('balance')
              ? ('أراجع حساباتك البنكية', 'Checking your bank accounts')
              : has('customer')
                  ? ('أراجع بيانات العملاء', 'Checking your customers')
                  : has('supplier')
                      ? ('أراجع بيانات الموردين', 'Checking your suppliers')
                      : has('invoice') || has('sales') || has('purchase')
                          ? ('أراجع الفواتير', 'Checking the invoices')
                          : has('return')
                              ? ('أراجع المرتجعات', 'Checking the returns')
                              : has('product') || has('inventory')
                                  ? ('أراجع المخزون', 'Checking the stock')
                                  : has('categor')
                                      ? ('أراجع التصنيفات', 'Checking the categories')
                                      : has('employee')
                                          ? ('أراجع بيانات الموظفين', 'Checking the employees')
                                          : has('debt')
                                              ? ('أراجع الديون', 'Checking the debts')
                                              : has('budget')
                                                  ? ('أراجع ميزانياتك', 'Checking your budgets')
                                                  : has('goal')
                                                      ? ('أراجع أهداف الادخار', 'Checking your savings goals')
                                                      : has('recurring')
                                                          ? ('أراجع المعاملات المتكررة', 'Checking the recurring transactions')
                                                          : has('report') || has('summary') || has('analytic')
                                                              ? ('أحسب الأرقام والتقارير', 'Working out the figures')
                                                              : has('transaction') || has('expense')
                                                                  ? ('أراجع الحركات المالية', 'Checking the transactions')
                                                                  : ('أراجع بياناتك', 'Checking your data');
  return arabic ? ar : en;
}

/// The sentence the server puts beside a prepared operation; the operation's
/// own message already says it.
bool saraReviewLine(String text) => text.length < 220 &&
    RegExp(r'^\s*(?:راجعي?\s+تفاصيل|Review\s+(?:and|the))').hasMatch(text);

/// Where the result of a Business operation is seen, and its button.
(String, String)? saraResultScreen(String path, {required bool arabic}) {
  bool at(String p) => path.startsWith(p);
  final (route, ar, en) = at('/banking')
      ? (RouteNames.banks, 'عرض البنوك', 'Show banks')
      : at('/customers')
          ? (RouteNames.customers, 'عرض العملاء', 'Show customers')
          : at('/suppliers')
              ? (RouteNames.suppliers, 'عرض الموردين', 'Show suppliers')
              : at('/products') || at('/inventory') || at('/categories')
                  ? (RouteNames.inventory, 'عرض المخزون', 'Show stock')
                  : at('/returns')
                      ? (RouteNames.returns, 'عرض المرتجعات', 'Show returns')
                      : at('/purchase')
                          ? (RouteNames.invoices, 'عرض المشتريات', 'Show purchases')
                          : at('/invoices') || at('/sales')
                              ? (RouteNames.invoices, 'عرض المبيعات', 'Show sales')
                              : at('/employees') || at('/salar')
                                  ? (RouteNames.employees, 'عرض الموظفين', 'Show employees')
                                  : at('/debts')
                                      ? (RouteNames.debts, 'عرض الديون', 'Show debts')
                                      : at('/expense') || at('/income') || at('/business/income')
                                          ? (RouteNames.businessIncomeExpense, 'عرض الدخل والمصروف', 'Show income and expenses')
                                          : ('', '', '');
  return route.isEmpty ? null : (route, arabic ? ar : en);
}
