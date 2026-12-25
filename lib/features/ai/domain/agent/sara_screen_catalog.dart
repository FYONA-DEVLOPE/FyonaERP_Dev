import '../../../gold/gold_feature.dart';
import '../../../workspace/domain/workspace_features.dart';
import '../../../../core/help/help_content.dart';
import '../../../../core/router/route_names.dart';

/// Where today's app keeps what the first app gave a page of its own.
const saraCurrenciesRoute = '${RouteNames.profile}?open=currencies';
const saraRecurringRoute = '${RouteNames.personalTransactions}?tab=recurring';
const saraTransferRoute = '${RouteNames.personalBanks}?transfer=1';
const saraCategoriesRoute = '${RouteNames.personalReportsView}?kind=categories';

/// Live screen catalog streamed to Sara with every query: every route the
/// installed app ships, with a bilingual title + summary. This is what lets
/// Sara know (and open) screens added in newer app versions without any
/// backend update — the app itself is the source of truth for its sections.
class SaraScreenCatalog {
  SaraScreenCatalog._();

  static List<Map<String, String>> entries({required bool arabic, bool business = false}) {
    final out = <Map<String, String>>[];
    final seen = <String>{};
    void add(Map<String, String> entry, String route) {
      final live = liveRoute(route, business: business);
      // A feature the merchant hid is never offered (owner, 01-12).
      if (WorkspaceVisibility.hiddenFeatureOf(live) != null) return;
      if (seen.add(live)) out.add({...entry, 'route': live});
    }

    final help = HelpContent.catalog(arabic: arabic);
    // Only today's screens, under their own names: an old name's text explains
    // the old page. Naming one still finds its replacement (routeForTitle).
    for (final entry in help) {
      final route = entry['route'] ?? '';
      if (!isRetired(route) && !_replaced.containsKey(route)) add(entry, route);
    }
    for (final extra in (arabic ? _extrasAr : _extrasEn)) {
      add(extra, extra['route']!);
    }
    return out;
  }

  /// The live screen for a route Sara may still name from an older catalog
  /// or an old conversation. Every section has its own profile page.
  static String liveRoute(String route, {bool business = false}) {
    final path = route.split('?').first;
    var live = _replaced[path] ??
        (path.startsWith('/personal/account-detail/') ? RouteNames.personalTransactions : route);
    if (business && live.split('?').first == RouteNames.profile) {
      live = live.replaceFirst(RouteNames.profile, RouteNames.businessProfile);
    }
    return live;
  }

  /// A page the user cannot reach in today's app (or an entry page): Sara
  /// never offers it and never opens it (owner 25-12).
  static bool isRetired(String route) {
    final path = route.split('?').first;
    return _removed.contains(path) || _entryPages.contains(path) || (!kGoldFeatureEnabled && path == RouteNames.personalGold);
  }

  /// Old screens and the screen that does their job now.
  static const Map<String, String> _replaced = {
    '/products': '/inventory',
    '/purchases': '/invoices',
    '/expenses': '/business/income-expense',
    '/payments': '/debts',
    '/debt-aging': '/debts',
    '/statement': '/banks',
    '/banks/statement': '/banks',
    '/banks/transfer': '/banks',
    '/sales-report': '/reports',
    '/purchase-report': '/reports',
    '/profit-loss': '/reports',
    '/cashflow': '/reports',
    '/cashflow-report': '/reports',
    '/comparative-report': '/reports',
    '/custom-report': '/reports',
    '/pos': '/sales/add',
    '/invitations': '/branches/invitations',
    '/users': '/employees',
    '/payroll': '/employees',
    // Personal reports: one entry point (see saraPersonalReportsRoute in
    // sara_action_dispatcher.dart — the new Personal reports page).
    '/personal/reports-center': '/personal/reports',
    '/import': '/data-import/smart-import',
    // The first «الإعدادات» tree: its pages were never removed from the
    // router, but no button of the app leads to them; the profile page took
    // over (owner 25-12: «العملات» opened an empty page from the first app).
    '/settings': RouteNames.profile,
    '/settings/currencies': saraCurrenciesRoute,
    '/settings/customization': RouteNames.profile,
    '/settings/company': RouteNames.invoicesDesign,
    '/design-studio': RouteNames.invoicesDesign,
    '/design/invoice': RouteNames.invoicesDesign,
    '/design/report': RouteNames.invoicesDesign,
    '/design/brand': RouteNames.invoicesDesign,
    '/design/print': RouteNames.invoicesDesign,
    '/sales': RouteNames.invoices,
    '/ai-suggestions': RouteNames.suggestions,
    '/reminders': RouteNames.notifications,
    // First Personal pages, replaced by the tree, the reports, the banks
    // page (statement, exchange), the transactions page (recurring tab) and
    // the report of spending by category.
    '/personal/account-tree': RouteNames.financialTree,
    '/personal/executive': RouteNames.personalReports,
    '/personal/finance-overview': RouteNames.personalReports,
    '/personal/all-banks-report': RouteNames.personalReports,
    '/personal/analytics': RouteNames.personalReports,
    '/personal/bank-statement': RouteNames.personalBanks,
    '/personal/transfer': saraTransferRoute,
    '/personal/recurring': saraRecurringRoute,
    '/personal/categories': saraCategoriesRoute,
    '/personal/categories/add': saraCategoriesRoute,
    '/personal/categories/edit': saraCategoriesRoute,
  };

  /// Screens with no equivalent in this app.
  static const Set<String> _removed = {
    '/accounts', '/admin/subscription-requests', '/attendance',
    '/balance-sheet', '/cheques', '/contracts', '/crm-dashboard',
    '/email/compose', '/email/settings', '/fiscal-years',
    '/fixed-assets', '/hr-reports', '/journal', '/leaves',
    '/ledger', '/projects', '/projects-dashboard', '/recurring-invoices',
    '/settings/custom-fields', '/settings/email-logs', '/settings/email-templates',
    '/settings/files', '/settings/taxes', '/trial-balance',
  };

  /// Pages of the way in: never a button inside a signed-in conversation.
  static const Set<String> _entryPages = {
    '/choose-usage', '/forgot-password', '/login', '/maintenance', '/mfa/setup',
    '/mfa/verify', '/onboarding', '/reentry', '/register', '/splash',
    '/subscription/phone-entry', '/verify-email',
  };

  /// Resolves a mentioned screen title to its route — the fallback used when
  /// an assistant action names a screen without an explicit route.
  /// Case-insensitive; exact matches prefer the personal section when the
  /// same title exists in both modes (e.g. البنوك).
  static String? routeForTitle(String title, {required bool arabic, bool business = false}) {
    final t = title.trim().toLowerCase();
    if (t.isEmpty) return null;
    final all = entries(arabic: arabic, business: business);
    final exact = all
        .where((e) => (e['title'] ?? '').trim().toLowerCase() == t)
        .toList();
    if (exact.isNotEmpty) {
      final personal = exact.firstWhere(
        (e) => (e['route'] ?? '').startsWith('/personal') != business,
        orElse: () => exact.first,
      );
      return personal['route'];
    }
    for (final e in all.reversed) {
      final label = (e['title'] ?? '').trim().toLowerCase();
      if (label.isEmpty) continue;
      if (t.contains(label) || label.contains(t)) {
        return e['route'];
      }
    }
    // The old name of a screen («التصنيفات», «المنتجات»): what does its job.
    for (final e in HelpContent.catalog(arabic: arabic)) {
      final route = e['route'] ?? '';
      if ((e['title'] ?? '').trim().toLowerCase() != t || !_replaced.containsKey(route)) continue;
      final live = liveRoute(route, business: business);
      if (WorkspaceVisibility.hiddenFeatureOf(live) == null) return live;
    }
    return null;
  }

  static const List<Map<String, String>> _extrasAr = [
    {
      'route': saraRecurringRoute,
      'title': 'المعاملات المتكررة',
      'summary': 'تبويب المتكررة في صفحة المعاملات: الإيجار والراتب والاشتراكات التي تتكرر، تضيفها وتعدلها وتوقفها.',
    },
    {
      'route': saraTransferRoute,
      'title': 'المصارفة بين الحسابات',
      'summary': 'نقل مبلغ بين حساباتك من صفحة البنوك، مع سعر الصرف إذا اختلفت العملة.',
    },
    {
      'route': saraCategoriesRoute,
      'title': 'المصروفات حسب التصنيف',
      'summary': 'تقرير يوضح كم صرفت في كل تصنيف خلال الفترة التي تختارها.',
    },
    {
      'route': saraCurrenciesRoute,
      'title': 'تخصيص العملات',
      'summary': 'نافذة العملات في الملف الشخصي (التفضيلات): تختار العملات التي تتعامل بها في هذا القسم وتحفظ.',
    },
    {
      'route': RouteNames.invoicesDesign,
      'title': 'تصميم الفواتير',
      'summary': 'شعارك وبيانات نشاطك وشكل الفواتير والمستندات المطبوعة (قسم الأعمال).',
    },
    if (kGoldFeatureEnabled)
    {
      'route': '/personal/gold',
      'title': 'محفظة الذهب',
      'summary': 'سعر الذهب مباشر بكل العيارات والعملات، ذهب المستخدم وقيمته وأرباحه، التحليل والتنبيهات (القسم الشخصي فقط).',
    },
    {
      'route': '/business/workspace',
      'title': 'تخصيص الأعمال',
      'summary': 'إظهار وإخفاء مميزات قسم الأعمال حسب نشاطك (المخزون، المبيعات، الموظفين...).',
    },
    // Business screens the help catalog does not describe yet: Sara must
    // be able to open them (business_sara only allows catalog routes).
    {
      'route': '/invoices',
      'title': 'الفواتير',
      'summary': 'كل فواتير البيع والشراء في الفرع ومتابعة حالتها.',
    },
    {
      'route': '/returns',
      'title': 'المرتجعات',
      'summary': 'مرتجعات البيع والشراء على الفواتير.',
    },
    {
      'route': '/business/income-expense',
      'title': 'الإيرادات والمصروفات',
      'summary': 'تسجيل إيرادات ومصروفات النشاط ومتابعتها.',
    },
    {
      'route': '/business/transactions',
      'title': 'الحركات المالية',
      'summary': 'كل حركات الفرع المالية في مكان واحد.',
    },
    {
      'route': '/inventory/categories',
      'title': 'تصنيفات المنتجات',
      'summary': 'تصنيفات المخزون وصورها ومنتجاتها.',
    },
    {
      'route': '/debts/customers',
      'title': 'ديون العملاء',
      'summary': 'ما لك على العملاء وتحصيله.',
    },
    {
      'route': '/debts/suppliers',
      'title': 'ديون الموردين',
      'summary': 'ما عليك للموردين وسداده.',
    },
    {
      'route': '/branches',
      'title': 'الفروع',
      'summary': 'فروع النشاط وأعضاؤها وصلاحياتهم.',
    },
    {
      'route': '/branches/transfers',
      'title': 'تحويلات الفروع',
      'summary': 'تحويل البضاعة والمال بين الفروع.',
    },
    {
      'route': '/reconciliation',
      'title': 'المطابقة',
      'summary': 'مطابقة أرصدة البنوك والصندوق والمخزون مع الفعلي.',
    },
    {
      'route': '/reconciliation/bank',
      'title': 'مطابقة البنوك',
      'summary': 'مقارنة الرصيد الفعلي للبنوك والصندوق برصيد النظام.',
    },
    {
      'route': '/reconciliation/inventory',
      'title': 'مطابقة المخزون',
      'summary': 'جرد المخزون ومقارنته بكميات النظام.',
    },
    {
      'route': '/reconciliation/archive',
      'title': 'أرشيف المطابقات',
      'summary': 'المطابقات السابقة ونتائجها.',
    },
    {
      'route': '/business/backup',
      'title': 'النسخ الاحتياطي للأعمال',
      'summary': 'نسخة احتياطية مشفرة لبيانات الفرع، وفيها زر «تصدير البيانات» لإخراج البيانات من النظام في ملف.',
    },
    {
      'route': '/data-import/smart-import',
      'title': 'الاستيراد الذكي',
      'summary': 'إدخال البيانات إلى النظام من ملف (ليس للتصدير): العملاء والموردون والمنتجات وأرصدتهم، مع مراجعة كل صف قبل الحفظ.',
    },
    {
      'route': '/personal/debts?debtId=',
      'title': 'تفاصيل دين',
      'summary': 'دين واحد في القسم الشخصي بدفعاته. أكملي الرابط بمعرف الدين: /personal/debts?debtId=<id>.',
    },
    {
      'route': '/personal/budget/detail?id=',
      'title': 'تفاصيل ميزانية',
      'summary': 'ميزانية واحدة وأصنافها وصرفها. /personal/budget/detail?id=<id>.',
    },
    {
      'route': '/personal/recurring/detail?id=',
      'title': 'تفاصيل عملية متكررة',
      'summary': 'عملية متكررة واحدة: التنفيذ الآن، التخطي، التأجيل. /personal/recurring/detail?id=<id>.',
    },
    {
      'route': '/personal/savings-detail/',
      'title': 'تفاصيل هدف ادخار',
      'summary': 'هدف واحد ومساهماته. /personal/savings-detail/<goal id>.',
    },
    {
      'route': '/personal/bank-detail/',
      'title': 'تفاصيل بنك شخصي',
      'summary': 'بنك واحد بعملاته وحركاته. /personal/bank-detail/<اسم البنك>?currency=<رمز العملة>.',
    },
    {
      'route': '/inventory/product',
      'title': 'تفاصيل منتج',
      'summary': 'بطاقة منتج واحد: الكمية والأسعار والدفعات والإحصاءات. أضيفي ?id=<معرف المنتج>.',
    },
    {
      'route': '/inventory/product/edit',
      'title': 'تعديل منتج',
      'summary': 'تعديل الاسم والسعر والحد الأدنى والباركود والتصنيف والصورة. أضيفي ?id=<معرف المنتج>.',
    },
    {
      'route': '/inventory/product/movements',
      'title': 'حركة منتج',
      'summary': 'كل ما دخل وخرج من منتج واحد. أضيفي ?id=<معرف المنتج>.',
    },
    {
      'route': '/inventory/category',
      'title': 'تفاصيل تصنيف',
      'summary': 'منتجات تصنيف واحد وصورته. أضيفي ?id=<معرف التصنيف>.',
    },
  ];

  static const List<Map<String, String>> _extrasEn = [
    {
      'route': saraRecurringRoute,
      'title': 'Recurring entries',
      'summary': 'The recurring tab of Transactions: rent, salary and subscriptions that repeat; add, edit or pause them.',
    },
    {
      'route': saraTransferRoute,
      'title': 'Move between accounts',
      'summary': 'Move money between your accounts from the Banks page, with the exchange rate when currencies differ.',
    },
    {
      'route': saraCategoriesRoute,
      'title': 'Spending by category',
      'summary': 'A report of how much you spent in each category in the period you choose.',
    },
    {
      'route': saraCurrenciesRoute,
      'title': 'Customize currencies',
      'summary': 'The currencies window of the profile (preferences): choose the currencies this section works with and save.',
    },
    {
      'route': RouteNames.invoicesDesign,
      'title': 'Invoice design',
      'summary': 'Your logo, business details and the look of printed invoices and documents (Business).',
    },
    if (kGoldFeatureEnabled)
    {
      'route': '/personal/gold',
      'title': 'Gold Wallet',
      'summary': "Live gold prices in every karat and currency, the user's gold, its value and gains, analysis and alerts (Personal only).",
    },
    {
      'route': '/business/workspace',
      'title': 'Business customization',
      'summary': 'Show or hide business features for your activity (inventory, sales, employees...).',
    },
    {
      'route': '/invoices',
      'title': 'Invoices',
      'summary': 'All sale and purchase invoices of the branch and their status.',
    },
    {
      'route': '/returns',
      'title': 'Returns',
      'summary': 'Sale and purchase returns on invoices.',
    },
    {
      'route': '/business/income-expense',
      'title': 'Income & Expenses',
      'summary': 'Record and follow the business income and expenses.',
    },
    {
      'route': '/business/transactions',
      'title': 'Transactions',
      'summary': 'Every money movement of the branch in one place.',
    },
    {
      'route': '/inventory/categories',
      'title': 'Product categories',
      'summary': 'Inventory categories with their photos and products.',
    },
    {
      'route': '/debts/customers',
      'title': 'Customer debts',
      'summary': 'What customers owe you and its collection.',
    },
    {
      'route': '/debts/suppliers',
      'title': 'Supplier debts',
      'summary': 'What you owe suppliers and its payment.',
    },
    {
      'route': '/branches',
      'title': 'Branches',
      'summary': 'Business branches, their members and permissions.',
    },
    {
      'route': '/branches/transfers',
      'title': 'Branch transfers',
      'summary': 'Move goods and money between branches.',
    },
    {
      'route': '/reconciliation',
      'title': 'Reconciliation',
      'summary': 'Match bank, cash and inventory balances with the actual ones.',
    },
    {
      'route': '/reconciliation/bank',
      'title': 'Bank reconciliation',
      'summary': 'Compare actual bank and cash balances with the system.',
    },
    {
      'route': '/reconciliation/inventory',
      'title': 'Inventory count',
      'summary': 'Count the stock and compare it with the system quantities.',
    },
    {
      'route': '/reconciliation/archive',
      'title': 'Reconciliation archive',
      'summary': 'Past reconciliations and their results.',
    },
    {
      'route': '/business/backup',
      'title': 'Business backup',
      'summary': 'An encrypted backup of the branch data, and the “Export data” button that takes data out as a file.',
    },
    {
      'route': '/data-import/smart-import',
      'title': 'Smart import',
      'summary': 'Brings data INTO the system from a file (never an export): customers, suppliers, products and balances, reviewing every row first.',
    },
    {
      'route': '/personal/debts?debtId=',
      'title': 'Debt details',
      'summary': 'One Personal debt with its payments: /personal/debts?debtId=<id>.',
    },
    {
      'route': '/personal/budget/detail?id=',
      'title': 'Budget details',
      'summary': 'One budget with its categories and spending: /personal/budget/detail?id=<id>.',
    },
    {
      'route': '/personal/recurring/detail?id=',
      'title': 'Recurring details',
      'summary': 'One recurring item: run now, skip, postpone. /personal/recurring/detail?id=<id>.',
    },
    {
      'route': '/personal/savings-detail/',
      'title': 'Savings goal details',
      'summary': 'One goal and its contributions: /personal/savings-detail/<goal id>.',
    },
    {
      'route': '/personal/bank-detail/',
      'title': 'Personal bank details',
      'summary': 'One bank with its currencies and movements: /personal/bank-detail/<bank name>?currency=<code>.',
    },
    {
      'route': '/inventory/product',
      'title': 'Product details',
      'summary': 'One product: stock, prices, batches and stats. Add ?id=<product id>.',
    },
    {
      'route': '/inventory/product/edit',
      'title': 'Edit product',
      'summary': 'Edit name, price, minimum stock, barcode, category and photo. Add ?id=<product id>.',
    },
    {
      'route': '/inventory/product/movements',
      'title': 'Product movements',
      'summary': 'Everything in and out of one product. Add ?id=<product id>.',
    },
    {
      'route': '/inventory/category',
      'title': 'Category details',
      'summary': 'The products and photo of one category. Add ?id=<category id>.',
    },
  ];
}
