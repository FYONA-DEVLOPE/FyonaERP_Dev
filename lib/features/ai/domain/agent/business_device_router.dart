import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/currency/business_currency_scope.dart' show bizEnabledCurrenciesProvider;
import '../../../../core/services/currency/currency_engine.dart';
import 'package:uuid/uuid.dart';

import '../../../business_banks/presentation/providers/business_banks_providers.dart';
import '../../../business_banks/presentation/providers/local_business_banking.dart';
import '../../../branches/data/branch_scope.dart';
import '../../../core_business/data/local_directory/directory_database.dart';
import '../../../core_business/data/local_directory/directory_party.dart';
import '../../../core_business/data/local_directory/directory_pilot.dart';
import '../../../core_business/data/local_directory/directory_scope.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../core_business/data/local_ledger/business_money.dart';
import 'sara_display.dart';
import '../../../core_business/presentation/providers/business_ledger_session.dart';
import '../../../core_business/presentation/widgets/local_directory_actions.dart' show deleteLocalDebtParty;
import '../../../personal/data/merchant_api.dart' show merchantApiProvider;
import '../../../core_business/data/project_settings_api.dart';
import '../../../dashboard/presentation/providers/business_dashboard_providers.dart';
import '../../../employees/presentation/providers/employee_providers.dart';
import '../../../inventory/presentation/providers/inventory_providers.dart';
import '../../../invoices/presentation/providers/invoices_providers.dart';
import '../../../purchases/presentation/providers/purchase_providers.dart';
import '../../../reconciliation/data/reconciliation_api.dart';
import '../../../reports/data/reports_api.dart';
import '../../../returns/presentation/providers/returns_providers.dart';
import 'business_sara_guard.dart';
import '../../../sales/presentation/providers/sale_providers.dart';

/// Reads a provider (WidgetRef.read / Ref.read / ProviderContainer.read).
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

typedef _Handler =
    Future<Object?> Function(
      ProviderReader read,
      Map<String, String> path,
      Map<String, dynamic> query,
      Map<String, dynamic> body,
    );

/// Sara's hands on this phone. The model speaks the app's API language
/// ("GET /customers", "POST /invoices/issue-sale"); every request is answered
/// here by the SAME device APIs the buttons use, so Sara reads this branch's
/// own ledger and can do exactly what the user can — no more: the same
/// validations, stock/balance floors and employee permissions apply.
abstract final class BusinessDeviceRouter {
  static final List<(String, String, _Handler)> _routes = [
    // ── customers / suppliers ────────────────────────────────────────────
    ('GET', '/customers', (r, p, q, b) => r(purchaseApiProvider).searchCustomers(_s(q, 'search'))),
    ('GET', '/customers/{id}', (r, p, q, b) => _find(r(purchaseApiProvider).searchCustomers(''), p['id']!)),
    ('POST', '/customers', (r, p, q, b) => r(purchaseApiProvider).createCustomer(name: _req(b, 'name'), phone: b['phone']?.toString())),
    ('PUT', '/customers/{id}', (r, p, q, b) => r(purchaseApiProvider).updateCustomer(p['id']!, name: b['name']?.toString(), phone: b['phone']?.toString())),
    ('GET', '/customers/{id}/balance', (r, p, q, b) => r(purchaseApiProvider).customerBalance(p['id']!)),
    ('DELETE', '/customers/{id}', (r, p, q, b) => _deleteParty(r, DirectoryPartyKind.customer, p['id']!)),
    ('POST', '/customers/{id}/payments', (r, p, q, b) => _payParty(r, DirectoryPartyKind.customer, p['id']!, b)),
    ('GET', '/suppliers', (r, p, q, b) => r(purchaseApiProvider).searchSuppliers(_s(q, 'search'))),
    ('GET', '/suppliers/{id}', (r, p, q, b) => _find(r(purchaseApiProvider).searchSuppliers(''), p['id']!)),
    ('POST', '/suppliers', (r, p, q, b) => r(purchaseApiProvider).createSupplier(name: _req(b, 'name'), phone: b['phone']?.toString())),
    ('PUT', '/suppliers/{id}', (r, p, q, b) => r(purchaseApiProvider).updateSupplier(p['id']!, name: b['name']?.toString(), phone: b['phone']?.toString())),
    ('GET', '/suppliers/{id}/balance', (r, p, q, b) => r(purchaseApiProvider).supplierBalance(p['id']!)),
    ('DELETE', '/suppliers/{id}', (r, p, q, b) => _deleteParty(r, DirectoryPartyKind.supplier, p['id']!)),
    ('POST', '/suppliers/{id}/payments', (r, p, q, b) => _payParty(r, DirectoryPartyKind.supplier, p['id']!, b)),

    // ── invoices ─────────────────────────────────────────────────────────
    ('GET', '/invoices', (r, p, q, b) => r(invoicesApiProvider).list(type: _o(q, 'invoice_type'), search: _o(q, 'search'), perPage: _i(q, 'per_page', 100))),
    ('GET', '/invoices/{id}', (r, p, q, b) => r(invoicesApiProvider).getInvoice(p['id']!)),
    ('POST', '/invoices/issue-sale', (r, p, q, b) => r(salesApiProvider).issueSale(b)),
    ('POST', '/invoices/issue-purchase', (r, p, q, b) => r(purchaseApiProvider).issuePurchase(b)),
    ('POST', '/invoices/{id}/returns', (r, p, q, b) => r(returnsApiProvider).create(p['id']!, b)),
    ('GET', '/returns', (r, p, q, b) => r(returnsApiProvider).list(kind: _o(q, 'kind'), search: _o(q, 'search'), invoiceId: _o(q, 'invoice_id'), page: _i(q, 'page', 1))),
    ('GET', '/returns/{kind}/{id}', (r, p, q, b) => r(returnsApiProvider).detail(p['kind']!, p['id']!)),
    ('GET', '/business/payment-options', (r, p, q, b) => r(salesApiProvider).bankAccounts()),

    // ── products / stock ─────────────────────────────────────────────────
    ('GET', '/products', (r, p, q, b) => r(inventoryApiProvider).listProducts(search: _s(q, 'search'), stockStatus: _o(q, 'stock_status'), categoryId: _o(q, 'category_id'), page: _i(q, 'page', 1), perPage: _i(q, 'per_page', 50))),
    ('GET', '/products/resolve-barcode', (r, p, q, b) => r(inventoryApiProvider).resolveBarcode(_req(q, 'code'))),
    ('GET', '/products/{id}', (r, p, q, b) => r(inventoryApiProvider).getProduct(p['id']!)),
    ('POST', '/products', (r, p, q, b) => r(inventoryApiProvider).createProduct(b)),
    ('PUT', '/products/{id}', (r, p, q, b) => r(inventoryApiProvider).updateProduct(p['id']!, b)),
    ('DELETE', '/products/{id}', (r, p, q, b) => _done(r(inventoryApiProvider).deleteProduct(p['id']!))),
    ('GET', '/products/{id}/units', (r, p, q, b) => r(inventoryApiProvider).productUnits(p['id']!)),
    ('POST', '/products/{id}/units', (r, p, q, b) => r(inventoryApiProvider).createUnit(p['id']!, b)),
    ('DELETE', '/products/units/{id}', (r, p, q, b) => _done(r(inventoryApiProvider).deleteUnit(p['id']!))),
    ('POST', '/products/{id}/barcodes', (r, p, q, b) => r(inventoryApiProvider).addBarcode(p['id']!, b)),
    ('DELETE', '/products/barcodes/{id}', (r, p, q, b) => _done(r(inventoryApiProvider).deleteBarcode(p['id']!))),
    ('GET', '/products/{id}/prices', (r, p, q, b) => r(inventoryApiProvider).productPrices(p['id']!)),
    ('PUT', '/products/{id}/prices', (r, p, q, b) => _done(r(inventoryApiProvider).setProductPrices(p['id']!, _maps(b['prices'])))),
    ('GET', '/products/{id}/lots', (r, p, q, b) => r(inventoryApiProvider).productLots(p['id']!)),
    ('GET', '/products/{id}/stats', (r, p, q, b) => r(inventoryApiProvider).productStats(p['id']!, from: _o(q, 'from'), to: _o(q, 'to'), displayCurrency: _o(q, 'display_currency'))),
    ('GET', '/inventory/movements/product/{id}', (r, p, q, b) => r(inventoryApiProvider).productMovements(p['id']!, limit: _i(q, 'limit', 60))),
    ('POST', '/inventory/adjust', (r, p, q, b) => r(inventoryApiProvider).adjustStock(b)),
    ('PUT', '/inventory/warehouse-settings', (r, p, q, b) => _done(r(inventoryApiProvider).setWarehouseSettings(expiryEnabled: b['expiry_enabled'] == true, warnDays: _i(b, 'warn_days', 30)))),
    ('GET', '/categories', (r, p, q, b) => r(inventoryApiProvider).categories()),
    ('POST', '/categories', (r, p, q, b) => r(inventoryApiProvider).createCategory(_req(b, 'name'))),
    ('PUT', '/categories/{id}', (r, p, q, b) => r(inventoryApiProvider).updateCategory(p['id']!, _req(b, 'name'))),
    ('DELETE', '/categories/{id}', (r, p, q, b) => _done(r(inventoryApiProvider).deleteCategory(p['id']!))),
    ('DELETE', '/categories/{id}/image', (r, p, q, b) => _done(r(inventoryApiProvider).deleteCategoryImage(p['id']!))),

    // ── money: banks, cash, expenses, timeline ───────────────────────────
    // Banks/cash: the same local banking the banks screen reads, and the
    // same notifier its buttons call (which writes the device ledger).
    ('GET', '/banking/accounts', (r, p, q, b) => _bankAccounts(r)),
    ('GET', '/banking/accounts/{id}', (r, p, q, b) => _find(_bankAccounts(r), p['id']!)),
    ('GET', '/banking/accounts/{id}/transactions', (r, p, q, b) async {
      final all = r(allBranchesBankingProvider);
      if (all != null) return all.history([p['id']!]);
      final local = r(localBusinessBankingProvider);
      return local != null ? local.history([p['id']!]) : r(businessBanksApiProvider).transactions(p['id']!);
    }),
    ('POST', '/banking/accounts', (r, p, q, b) => _done(r(businessBanksProvider.notifier).addAccount(bankName: _req(b, 'bank_name'), accountName: _s(b, 'account_name').isEmpty ? _req(b, 'bank_name') : _s(b, 'account_name'), accountNumber: _s(b, 'account_number'), iban: _o(b, 'iban'), currency: _req(b, 'currency'), accountType: _o(b, 'account_type') ?? 'checking', balance: _d(b, 'balance') ?? 0, decimalBalance: _o(b, 'balance')))),
    ('PUT', '/banking/accounts/{id}', (r, p, q, b) => _done(r(businessBanksProvider.notifier).updateAccount(p['id']!, bankName: _o(b, 'bank_name'), accountName: _o(b, 'account_name'), accountNumber: _o(b, 'account_number'), iban: _o(b, 'iban'), currency: _o(b, 'currency'), accountType: _o(b, 'account_type')))),
    ('DELETE', '/banking/accounts/{id}', (r, p, q, b) => _done(r(businessBanksProvider.notifier).deleteAccount(p['id']!))),
    ('POST', '/banking/accounts/{id}/deposit', (r, p, q, b) => _done(r(businessBanksProvider.notifier).deposit(p['id']!, _amount(b), description: _o(b, 'description')))),
    ('POST', '/banking/accounts/{id}/withdraw', (r, p, q, b) => _done(r(businessBanksProvider.notifier).withdraw(p['id']!, _amount(b), description: _o(b, 'description')))),
    ('POST', '/banking/transfer', (r, p, q, b) async {
      final ok = await r(businessBanksProvider.notifier).transfer(fromId: _req(b, 'from_account_id'), toId: _req(b, 'to_account_id'), amount: _amount(b), decimalAmount: _o(b, 'amount'), toAmount: _d(b, 'to_amount'), rate: _d(b, 'exchange_rate') ?? _d(b, 'rate'));
      if (!ok) throw StateError('لم يتم التحويل. راجع الرصيد والحسابين.');
      return {'done': true};
    }),
    ('GET', '/expenses', (r, p, q, b) => r(businessFinanceApiProvider).listTransactions(kind: 'expense', dateFrom: _o(q, 'date_from'), dateTo: _o(q, 'date_to'))),
    ('POST', '/expenses', (r, p, q, b) => _expense(r, b)),
    ('GET', '/business/transactions', (r, p, q, b) => r(businessFinanceApiProvider).listTransactions(kind: _o(q, 'kind'), period: _o(q, 'period'), search: _o(q, 'search'), dateFrom: _o(q, 'date_from'), dateTo: _o(q, 'date_to'))),
    ('GET', '/business/transactions/{type}/{id}', (r, p, q, b) => r(businessFinanceApiProvider).getTransaction(p['type']!, p['id']!)),

    // ── reconciliation ───────────────────────────────────────────────────
    ('GET', '/reconciliation/accounts', (r, p, q, b) => r(reconciliationApiProvider).accounts()),
    ('GET', '/reconciliation', (r, p, q, b) => r(reconciliationApiProvider).archive(rtype: _o(q, 'rtype'), status: _o(q, 'status'), dateFrom: _o(q, 'date_from'), dateTo: _o(q, 'date_to'), search: _o(q, 'search'), page: _i(q, 'page', 1))),
    ('GET', '/reconciliation/{id}', (r, p, q, b) => r(reconciliationApiProvider).detail(p['id']!)),
    ('POST', '/reconciliation/bank/check', (r, p, q, b) => _bankCheck(r, b)),
    ('POST', '/reconciliation/bank/{id}/approve', (r, p, q, b) => r(reconciliationApiProvider).bankApprove(reconId: p['id']!, entries: _maps(b['entries']), notes: _o(b, 'notes'))),
    ('POST', '/reconciliation/inventory/start', (r, p, q, b) => r(reconciliationApiProvider).inventoryStart(scope: _o(b, 'scope') ?? 'all', productId: _o(b, 'product_id'), categoryId: _o(b, 'category_id'), notes: _o(b, 'notes'), idempotencyKey: ReconciliationApi.newOperationId())),
    ('POST', '/reconciliation/inventory/{id}/save', (r, p, q, b) => r(reconciliationApiProvider).inventorySave(reconId: p['id']!, counts: _maps(b['counts']))),
    ('POST', '/reconciliation/inventory/{id}/check', (r, p, q, b) => r(reconciliationApiProvider).inventoryCheck(reconId: p['id']!)),
    ('POST', '/reconciliation/inventory/{id}/approve', (r, p, q, b) => r(reconciliationApiProvider).inventoryApprove(reconId: p['id']!, settlements: _maps(b['settlements']), notes: _o(b, 'notes'))),

    // ── reports ──────────────────────────────────────────────────────────
    ('GET', '/business-reports/home', (r, p, q, b) => r(businessReportsApiProvider).home(_o(q, 'from'), _o(q, 'to'), _o(q, 'currency') ?? 'SAR')),
    ('GET', '/business-reports/sales-purchases', (r, p, q, b) => r(businessReportsApiProvider).salesPurchases(_o(q, 'from'), _o(q, 'to'), _o(q, 'currency') ?? 'SAR')),
    ('GET', '/business-reports/money', (r, p, q, b) => r(businessReportsApiProvider).money(_o(q, 'from'), _o(q, 'to'), _o(q, 'currency') ?? 'SAR', _o(q, 'account_id'))),
    ('GET', '/business-reports/inventory', (r, p, q, b) => r(businessReportsApiProvider).inventory(_o(q, 'from'), _o(q, 'to'), _o(q, 'currency') ?? 'SAR')),
    ('GET', '/business-reports/debts', (r, p, q, b) => r(businessReportsApiProvider).debts(_o(q, 'from'), _o(q, 'to'), _o(q, 'currency') ?? 'SAR')),
    ('GET', '/business-reports/overview', (r, p, q, b) => r(businessReportsApiProvider).overview(_o(q, 'from'), _o(q, 'to'), _o(q, 'currency') ?? 'SAR')),

    // ── employees ────────────────────────────────────────────────────────
    ('GET', '/employees', (r, p, q, b) => r(employeeApiProvider).list()),
    ('POST', '/employees', (r, p, q, b) => r(employeeApiProvider).create(b)),
    ('PUT', '/employees/{id}', (r, p, q, b) => r(employeeApiProvider).update(p['id']!, b)),
    ('DELETE', '/employees/{id}', (r, p, q, b) => _done(r(employeeApiProvider).remove(p['id']!))),
    ('GET', '/employees/{id}/salary', (r, p, q, b) => r(employeeApiProvider).salary(p['id']!)),
    ('POST', '/employees/{id}/salary', (r, p, q, b) => r(employeeApiProvider).paySalary(p['id']!, b)),
    ('GET', '/employees/{id}/debts', (r, p, q, b) => r(employeeApiProvider).debts(p['id']!)),
    ('POST', '/employees/{id}/debts', (r, p, q, b) => r(employeeApiProvider).addDebt(p['id']!, b)),

    // ── settings ─────────────────────────────────────────────────────────
    ('GET', '/business/project-settings', (r, p, q, b) => r(projectSettingsApiProvider).load()),
    ('PUT', '/business/project-settings', (r, p, q, b) => _done(_saveSettings(r, b))),
    // The phone's own approved rates (same as every screen); never invented.
    ('GET', '/business/exchange-rate', (r, p, q, b) async {
      final from = _req(q, 'from').toUpperCase(), to = _req(q, 'to').toUpperCase();
      final rate = r(currencyEngineProvider).getRate(from, to);
      if (rate == null || !rate.isFinite || rate <= 0) {
        return {'error': 'لا يوجد سعر صرف موثق لهاتين العملتين. لا تنفذ ولا تخترع سعرًا.'};
      }
      return {'from': from, 'to': to, 'rate': rate};
    }),
    ('GET', '/business/enabled-currencies', (r, p, q, b) async {
      // The very set the screens' currency pickers show.
      return {'enabled_branch_currencies': (await r(bizEnabledCurrenciesProvider.future)).toList()..sort()};
    }),
  ];

  /// Every "VERB /template" the phone answers; the server shows Sara only
  /// these in device mode.
  static List<String> get supportedRoutes => [
    for (final (verb, template, _) in _routes) '$verb $template',
  ];

  /// «جميع الفروع» is read-only: Sara reads and advises, never executes.
  static List<String> get readRoutes => [
    for (final (verb, template, _) in _routes)
      if (verb == 'GET') '$verb $template',
  ];

  static (_Handler, Map<String, String>)? _match(String method, String path) {
    final clean = path.split('?').first;
    for (final (verb, template, handler) in _routes) {
      if (verb != method.toUpperCase()) continue;
      final names = <String>[];
      final pattern = RegExp(
        '^${template.replaceAllMapped(RegExp(r'\{([^}]+)\}'), (m) {
          names.add(m.group(1)!);
          return '([^/]+)';
        })}\$',
      );
      final m = pattern.firstMatch(clean);
      if (m == null) continue;
      return (handler, {for (var i = 0; i < names.length; i++) names[i]: Uri.decodeComponent(m.group(i + 1)!)});
    }
    return null;
  }

  static bool supports(String method, String path) => _match(method, path) != null;

  /// Answer one request from this phone's ledger. Never throws: a refusal
  /// (validation, stock/balance floor, permission) comes back as data so
  /// Sara can explain it, exactly as the screen would.
  static Future<Map<String, dynamic>> handle(
    ProviderReader read, {
    required String method,
    required String path,
    Map<String, dynamic>? params,
    Map<String, dynamic>? body,
    WidgetRef? screen,
  }) async {
    _screen = screen;
    if (BranchScope.readOnly && method.toUpperCase() != 'GET') {
      const reason =
          'أنت في جميع الفروع: قراءة واستشارة فقط. انتقل إلى الفرع المطلوب لتنفيذ العملية.';
      return {'success': false, 'error': reason, 'message': reason};
    }
    final hit = _match(method, path);
    if (hit == null) {
      const reason = 'هذه العملية غير متاحة على الجهاز. استخدم مسارًا آخر من الدليل.';
      return {'success': false, 'error': reason, 'message': reason};
    }
    try {
      final sent = <String, dynamic>{...?body};
      final refusal = await check(read, method: method, path: path, body: sent);
      if (refusal != null) return refusal.toJson();
      final data = await hit.$1(read, hit.$2, {...?params}, sent);
      return {'success': true, 'data': data};
    } catch (error) {
      return saraReason(error).toJson();
    }
  }

  /// The card names the accounts it moves money in; an account that cannot be
  /// named is left out, never shown as a code.
  static Future<Map<String, dynamic>> named(ProviderReader read, Map<String, dynamic> details, {required bool onDevice}) async {
    final ids = [for (final k in details.keys) if (k.endsWith('account_id') && details[k] != null) k];
    if (ids.isEmpty) return details;
    List accounts = const [];
    if (onDevice) {
      try {
        accounts = [for (final a in await _bankAccounts(read)) if (a is Map) a];
      } catch (_) {}
    }
    return {
      for (final e in details.entries)
        if (!ids.contains(e.key)) e.key: e.value
        else if (accounts.where((a) => '${a['id']}' == '${e.value}').firstOrNull case final Map a) ...{
          e.key: e.value,
          e.key.replaceFirst(RegExp(r'_id$'), '_label'): ['${shownBankName(a['bank_name'])}', saraCurrencyLabel('${a['currency'] ?? ''}', arabic: AppLocalizations.currentLanguage == 'ar')].where((x) => x.isNotEmpty).join(' · '),
        },
    };
  }

  /// The rules the screens apply before saving (enabled currencies, one
  /// account per bank + currency + type), asked before anything runs. The
  /// body may be corrected in place.
  static Future<SaraRefusal?> check(
    ProviderReader read, {
    required String method,
    required String path,
    required Map<String, dynamic> body,
  }) async {
    if (method.toUpperCase() == 'GET' || method.toUpperCase() == 'DELETE') return null;
    final clean = path.split('?').first;
    if (!saraRulesApply(clean, body)) return null;
    try {
      final accounts = [for (final a in await _bankAccounts(read)) if (a is Map) a];
      return saraBusinessRules(method: method, path: clean, body: body,
          enabled: await read(bizEnabledCurrenciesProvider.future), accounts: accounts);
    } catch (error) {
      return saraReason(error);
    }
  }

  /// Enabling currencies on a device-ledger branch goes through the same
  /// save as «تخصيص العملات»; other settings keep their own way.
  static Future<void> _saveSettings(ProviderReader read, Map<String, dynamic> body) async {
    final codes = body['enabled_currencies'];
    final local = read(localBusinessBankingProvider);
    if (codes is! List || local == null) return read(projectSettingsApiProvider).save(body);
    final wanted = {for (final c in codes) '$c'.toUpperCase()};
    final before = await local.cashCurrencies();
    // Sara only adds: switching a currency off belongs to the user's screen.
    if (!wanted.containsAll(before)) {
      throw StateError('إيقاف عملة يتم من شاشة «تخصيص العملات» فقط.');
    }
    await local.saveCashCurrencies(before, wanted, const Uuid().v4());
    final rest = {...body}..remove('enabled_currencies');
    if (rest.isNotEmpty) await read(projectSettingsApiProvider).save(rest);
  }

  /// The chat screen's ref while a request runs (local writes that need
  /// the screen's session, exactly like the expense sheet).
  static WidgetRef? _screen;

  static Future<List<dynamic>> _bankAccounts(ProviderReader read) async {
    // «جميع الفروع»: one bank per name, its currencies summed over branches;
    // each row lists the branches it comes from.
    final all = read(allBranchesBankingProvider);
    if (all != null) return all.accounts();
    final local = read(localBusinessBankingProvider);
    return local != null ? local.accounts() : read(businessBanksApiProvider).listAccounts();
  }

  static Future<Object?> _expense(ProviderReader read, Map<String, dynamic> b) async {
    final account = _req(b, 'bank_account_id');
    final raw = _s(b, 'amount');
    _amount(b);
    final category = _o(b, 'category') ?? 'أخرى';
    final description = _o(b, 'description') ?? category;
    final scope = read(businessLocalLedgerScopeProvider);
    final screen = _screen;
    if (scope != null && screen != null) {
      await withBusinessLedger(screen, scope, BusinessLedgerAction.moveMoney, ['expenses'],
          (ledger, grant) => ledger.move(grant, commandId: const Uuid().v4(), accountId: account,
              amountMinor: BusinessMoney.minor(raw), withdraw: true,
              description: description, expenseCategory: category));
      return {'done': true};
    }
    return read(businessFinanceApiProvider).withdraw(account, _amount(b),
        description: description, isExpense: true, category: category);
  }

  /// «الريان سدد 500 في الصندوق» / «ادفع للنخبة 1000 من الراجحي»: the same
  /// settlement the party's page saves, oldest debt first. The account's
  /// currency is the payment's; another debt currency needs the app's rate.
  static Future<Object?> _payParty(ProviderReader read, DirectoryPartyKind kind, String id, Map<String, dynamic> b) async {
    final accountId = _req(b, 'bank_account_id');
    _amount(b);
    final account = await _find(_bankAccounts(read), accountId) as Map;
    final pay = '${account['currency']}'.toUpperCase();
    final said = (_o(b, 'currency') ?? pay).toUpperCase();
    if (said != pay) throw StateError('عملة الحساب $pay وعملة المبلغ $said. اختر حسابًا بنفس العملة أو حوّل المبلغ.');
    final api = read(purchaseApiProvider);
    final supplier = kind == DirectoryPartyKind.supplier;
    final scope = read(businessLocalLedgerScopeProvider);
    final screen = _screen;
    if (scope == null || screen == null) {
      final body = {...b, 'currency': pay, 'payment_method': 'bank'};
      return supplier ? api.paySupplier(id, body) : api.collectCustomer(id, body);
    }
    final balance = supplier ? await api.supplierBalance(id) : await api.customerBalance(id);
    final open = {
      for (final d in (balance['debts'] as List? ?? const []))
        if ((double.tryParse('${d['total']}'.replaceAll(',', '')) ?? 0) > 0) '${d['currency']}'.toUpperCase(): '${d['total']}',
    };
    if (open.isEmpty) throw StateError(supplier ? 'لا يوجد دين مستحق لهذا المورد.' : 'لا يوجد دين على هذا العميل.');
    if (!open.containsKey(pay) && open.length > 1) {
      throw StateError('الديون بعدة عملات (${open.keys.join('، ')}). اختر حسابًا بعملة الدين المقصود.');
    }
    final owed = open.containsKey(pay) ? pay : open.keys.first;
    BusinessRate? rate;
    if (owed != pay) {
      final value = read(currencyEngineProvider).getRate(pay, owed);
      if (value == null || !value.isFinite || value <= 0) {
        throw StateError('الدين بعملة $owed ولا يوجد سعر صرف لها. اختر حسابًا بنفس العملة.');
      }
      rate = BusinessRate(pay, owed, value.toStringAsFixed(8));
    }
    final left = double.parse(open[owed]!.replaceAll(',', ''));
    if (_amount(b) * (rate == null ? 1 : double.parse(rate.decimal)) > left + .011) {
      throw StateError('المتبقي ${open[owed]} $owed فقط، والمبلغ أكبر منه.');
    }
    await withBusinessLedger(screen, scope, BusinessLedgerAction.settleDebt,
        ['debts.settle', 'debts.details', '${kind.name}s.details'],
        (ledger, grant) => ledger.settle(grant, DirectoryPartyReference(scope: grant.directory, kind: kind, id: id),
            commandId: const Uuid().v4(), accountId: accountId, currency: pay,
            amountMinor: BusinessMoney.minor(_s(b, 'amount')), rate: rate));
    return {'done': true};
  }

  /// The customers' and suppliers' pages' own deletion (its permission too).
  static Future<Object?> _deleteParty(ProviderReader read, DirectoryPartyKind kind, String id) async {
    final scope = read(businessLocalLedgerScopeProvider);
    final screen = _screen;
    if (scope != null && screen != null) {
      await deleteLocalDebtParty(screen, scope, kind, id);
    } else {
      await read(merchantApiProvider).deleteParty(partyKind: kind.name, partyId: id);
    }
    return {'done': true};
  }

  // ── reconciliation: actual amounts only; system balances read here ──
  static Future<Map<String, dynamic>> _bankCheck(ProviderReader read, Map<String, dynamic> body) async {
    final api = read(reconciliationApiProvider);
    final accounts = await api.accounts();
    final entries = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final actual in _maps(body['actuals'] ?? body['entries'])) {
      final currency = '${actual['currency'] ?? ''}'.toUpperCase();
      final name = '${actual['account_name'] ?? ''}'.trim().toLowerCase();
      final cash = const {'كاش', 'الكاش', 'cash'}.contains(name);
      final id = '${actual['account_id'] ?? ''}';
      final candidates = [
        for (final a in accounts)
          if ((id.isNotEmpty
                  ? '${a['id']}' == id
                  : name.isEmpty ||
                        (cash && a['is_cash'] == true) ||
                        {'${a['name'] ?? ''}', '${a['account_name'] ?? ''}', '${a['bank_name'] ?? ''}'}
                            .map((e) => e.toLowerCase())
                            .contains(name)) &&
              (currency.isEmpty || '${a['currency'] ?? ''}'.toUpperCase() == currency))
            a,
      ];
      if (candidates.length != 1) {
        throw StateError('حدد الحساب وعملته؛ رصيد النظام يُقرأ تلقائيًا.');
      }
      final account = '${candidates.single['id']}';
      final amount = num.tryParse('${actual['actual']}');
      if (amount == null || !amount.isFinite || !seen.add(account)) {
        throw StateError('رصيد فعلي غير صالح أو حساب مكرر.');
      }
      entries.add({'account_id': account, 'actual': '$amount'});
    }
    if (entries.isEmpty) throw StateError('أدخل الرصيد الفعلي للحساب المطلوب.');
    return api.bankCheck(entries: entries, idempotencyKey: ReconciliationApi.newOperationId());
  }

  // ── small argument helpers ──
  static String _s(Map m, String k) => '${m[k] ?? ''}'.trim();
  static String? _o(Map m, String k) {
    final v = _s(m, k);
    return v.isEmpty ? null : v;
  }

  static String _req(Map m, String k) {
    final v = _s(m, k);
    if (v.isEmpty) throw StateError('الحقل $k مطلوب.');
    return v;
  }

  static int _i(Map m, String k, int fallback) => int.tryParse(_s(m, k)) ?? fallback;
  static double? _d(Map m, String k) => double.tryParse(_s(m, k));
  static double _amount(Map m) {
    final v = _d(m, 'amount');
    if (v == null || !v.isFinite || v <= 0) throw StateError('المبلغ غير صالح.');
    return v;
  }

  static List<Map<String, dynamic>> _maps(Object? v) => [
    for (final e in v is List ? v : const [])
      if (e is Map) Map<String, dynamic>.from(e),
  ];
  static List<String> _strings(Object? v) => [for (final e in v is List ? v : const []) '$e'];

  static Future<Object?> _done(Future<void> f) async {
    await f;
    return {'done': true};
  }

  static Future<Object?> _find(Future<List<dynamic>> rows, String id) async {
    for (final row in await rows) {
      if (row is Map && '${row['id']}' == id) return row;
    }
    throw StateError('غير موجود');
  }
}
