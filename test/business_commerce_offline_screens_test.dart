import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/sales/presentation/widgets/sale_field.dart';
import 'package:fyona_flutter/core/config/directory_pilot_build.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/di/providers.dart'
    show secureStorageProvider;
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/network/api_client.dart';
import 'package:fyona_flutter/core/network/dio_provider.dart'
    show apiClientProvider;
import 'package:fyona_flutter/core/router/app_router.dart';
import 'package:fyona_flutter/core/router/route_names.dart';
import 'package:fyona_flutter/core/services/connectivity_service.dart';
import 'package:fyona_flutter/core/services/currency/currency_engine.dart';
import 'package:fyona_flutter/core/storage/secure_storage.dart'
    show SecureStorageService;
import 'package:fyona_flutter/core/theme/app_colors.dart';
import 'package:fyona_flutter/core/theme/app_theme.dart';
import 'package:fyona_flutter/core/utils/currency_formatter.dart';
import 'package:fyona_flutter/features/auth/presentation/providers/auth_provider.dart';
import 'package:fyona_flutter/features/branches/data/branch_api.dart';
import 'package:fyona_flutter/features/branches/data/branch_epoch.dart';
import 'package:fyona_flutter/features/branches/data/branch_scope.dart';
import 'package:fyona_flutter/features/business_banks/presentation/pages/business_banks_page.dart';
import 'package:fyona_flutter/features/core_business/data/local_commerce/local_commerce_api.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_database.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_party.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_scope.dart';
import 'package:fyona_flutter/features/core_business/presentation/pages/customers_page.dart';
import 'package:fyona_flutter/features/core_business/presentation/pages/party_detail_page.dart';
import 'package:fyona_flutter/features/core_business/presentation/pages/suppliers_page.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/business_party_sharing_provider.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/business_relay_http_provider.dart';
import 'package:fyona_flutter/features/core_business/presentation/providers/local_commerce_navigation.dart';
import 'package:fyona_flutter/features/dashboard/presentation/pages/business_income_expense_page.dart';
import 'package:fyona_flutter/features/dashboard/presentation/pages/business_transaction_details_page.dart';
import 'package:fyona_flutter/features/dashboard/presentation/pages/business_transactions_page.dart';
import 'package:fyona_flutter/features/dashboard/presentation/pages/widgets/business_recent_ops.dart';
import 'package:fyona_flutter/features/inventory/presentation/pages/product_detail_page.dart';
import 'package:fyona_flutter/features/inventory/presentation/pages/product_form_page.dart';
import 'package:fyona_flutter/features/inventory/presentation/pages/product_movements_page.dart';
import 'package:fyona_flutter/features/inventory/presentation/providers/inventory_providers.dart';
import 'package:fyona_flutter/features/invoices/presentation/pages/invoice_view_page.dart';
import 'package:fyona_flutter/features/invoices/presentation/providers/invoices_providers.dart';
import 'package:fyona_flutter/features/purchases/presentation/pages/purchase_invoice_page.dart';
import 'package:fyona_flutter/features/purchases/presentation/pages/purchase_success_dialog.dart';
import 'package:fyona_flutter/features/purchases/presentation/providers/purchase_providers.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/invoice_picker_page.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/return_create_page.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/return_success_dialog.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/return_view_page.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/returns_page.dart';
import 'package:fyona_flutter/features/returns/presentation/providers/returns_providers.dart';
import 'package:fyona_flutter/features/sales/presentation/pages/sale_invoice_page.dart';
import 'package:fyona_flutter/features/sales/presentation/pages/sale_success_dialog.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/sale_providers.dart';
import 'package:fyona_flutter/features/subscription/presentation/pages/desktop_subscribe_page.dart';
import 'package:fyona_flutter/shared/models/user_model.dart';
import 'package:fyona_flutter/shared/widgets/currency_selector.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:fyona_flutter/features/reports/data/reports_api.dart';
import 'package:fyona_flutter/features/business_banks/presentation/providers/local_business_banking.dart';
import 'package:fyona_flutter/features/business_banks/presentation/providers/business_banks_providers.dart';
import 'package:fyona_flutter/features/ai/domain/agent/business_device_router.dart';
import 'package:fyona_flutter/features/personal/data/models/personal_models.dart';
import 'package:fyona_flutter/features/subscription/presentation/providers/subscription_providers.dart' show subscriptionStatusProvider;
import 'package:fyona_flutter/features/personal/di/personal_providers.dart' show personalFinanceServiceProvider;
import 'package:fyona_flutter/features/personal/domain/services/personal_finance_service.dart';

import 'package:fyona_flutter/features/personal/data/account_type_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/directory_test_keys.dart';
import 'support/personal_ledger_test_support.dart';

const _enabled =
    DirectoryPilotBuild.signupEnabled &&
    bool.fromEnvironment('FYONA_BUSINESS_LEDGER_QA');
const _owner = UserModel(
  id: '8dfa2ad5-66b2-4762-ae97-2f66fd64fd9b',
  organizationId: '869f687d-0873-4bfa-b4a4-4ae2ebc45bb5',
  role: 'owner',
  status: 'active',
  phoneComplete: true,
  phoneMasked: '***0000',
  preferredUsageMode: 'business',
);
const _branch = 'b539002c-6787-4c7a-af95-11ffe0779ade';
const _sibling = '444f459e-dd4f-43c4-a695-340cb45b75af';
const _currency = 'YER_OLD';
const _bankName = 'بنك الاختبار المحلي';
const _refundBank = 'جيب تجريبي';
const _productName = 'منتج الاختبار المحلي';

class _SignedIn extends StateNotifier<AuthState> implements AuthNotifier {
  _SignedIn()
    : super(const AuthState(status: AuthStatus.authenticated, user: _owner));

  void setUser(UserModel user) =>
      state = AuthState(status: AuthStatus.authenticated, user: user);

  @override
  dynamic noSuchMethod(Invocation call) => super.noSuchMethod(call);
}

class _ReadOnlySession extends SecureStorageService {
  @override
  Future<String?> getToken() async {
    final payload = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'type': 'access',
          'sub': _owner.id,
          'sid': '920ef047-6829-4fee-9f80-bda286cc54fd',
        }),
      ),
    );
    return 'fixture.$payload.signature';
  }
}

String _selectionToken({required String branch, required bool ledger}) {
  // The real endpoint produces this payload; the Flutter scope reader binds
  // the retained server response to the local identity and selected branch.
  final payload = base64Url
      .encode(
        utf8.encode(
          jsonEncode({
            'typ': 'branch_scope',
            'mode': 'branch',
            'sub': _owner.id,
            'org': _owner.organizationId,
            'branch': branch,
            'qa_directory': true,
            if (ledger) 'qa_business_ledger': true,
          }),
        ),
      )
      .replaceAll('=', '');
  return 'fixture.$payload.signature';
}

Future<void> _select({
  required bool ledger,
  String branch = _branch,
  String? claimedBranch,
}) => BranchScope.save(
  token: _selectionToken(branch: claimedBranch ?? branch, ledger: ledger),
  branchId: branch,
  branchName: 'فرع اختبار مستقل',
  allMode: false,
  organizationId: _owner.organizationId,
);

class _Round {
  _Round({this.onShareRequest})
    : connectivity = ConnectivityService(debugOnline: false);

  final void Function(RequestOptions, RequestInterceptorHandler)?
  onShareRequest;
  final ConnectivityService connectivity;
  final attempted = <String>[];
  final keys = FixtureDirectoryKeys();
  late final Directory root;
  late DirectoryPilotStore store;
  ProviderContainer? _container;
  ProviderContainer get container => _container!;

  PersonalFinanceService? personal;

  Future<void> setup({PersonalFinanceService? personal}) async {
    this.personal = personal;
    SharedPreferences.setMockInitialValues({
      'enabled_currencies_biz_${_owner.id}_$_branch': [_currency],
    });
    root = await Directory.systemTemp.createTemp('fyona-commerce-ui-');
    reopen();
  }

  Future<void> closeStore() async {
    _container?.dispose();
    _container = null;
    await store.close();
  }

  Future<void> dispose() async {
    connectivity.dispose();
    await closeStore();
    await BranchScope.clear();
    await root.delete(recursive: true);
  }

  void reopen() {
    store = DirectoryPilotStore(root: () async => root, keys: keys);
    final tripwire = Dio(BaseOptions(baseUrl: DirectoryPilotBuild.baseUrl));
    tripwire.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          attempted.add('${request.method} ${request.path}');
          handler.reject(
            DioException.connectionError(
              requestOptions: request,
              reason: 'Synthetic transport failure',
            ),
          );
        },
      ),
    );
    final relay = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            if (onShareRequest != null &&
                request.uri.path.startsWith(
                  '/api/v1/business/party-sharing/',
                )) {
              expect(
                request.headers['Authorization'],
                startsWith('Bearer fixture.'),
              );
              expect(request.headers.containsKey('X-Refresh-Token'), isFalse);
              onShareRequest!(request, handler);
              return;
            }
            attempted.add('${request.method} ${request.path}');
            handler.reject(
              DioException.connectionError(
                requestOptions: request,
                reason: 'Unexpected QA relay request',
              ),
            );
          },
        ),
      );
    _container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((_) => _SignedIn()),
        serverBaseUrlProvider.overrideWith((_) => DirectoryPilotBuild.baseUrl),
        directoryPilotStoreProvider.overrideWithValue(store),
        connectivityServiceProvider.overrideWithValue(connectivity),
        branchAccessProvider.overrideWith((_) async => const []),
        apiClientProvider.overrideWithValue(ApiClient(dio: tripwire)),
        businessRelayHttpProvider.overrideWith((ref) {
          ref.onDispose(() => relay.close(force: true));
          return relay;
        }),
        secureStorageProvider.overrideWithValue(_ReadOnlySession()),
        dioProvider.overrideWithValue(tripwire),
        currencyEngineProvider.overrideWithValue(CurrencyEngine()),
        if (personal != null || _shots.isNotEmpty) subscriptionStatusProvider.overrideWith((ref) async => {'status': 'active', 'sections': {
              for (final x in ['personal', 'business']) x: {'active': true, 'plan': 'gold', 'end_date': DateTime.now().add(const Duration(days: 200)).toIso8601String()},
            }}),
        if (personal != null) personalFinanceServiceProvider.overrideWithValue(personal!),
      ],
    );
  }

  Future<void> rememberAccess() async {
    final scope = container.read(directoryPilotAccessProvider)!;
    await store.remember(scope, {
      'status': 'active',
      'business_setup_completed': true,
      'sections': {
        'business': {
          'active': true,
          'end_date': DateTime.now()
              .add(const Duration(days: 2))
              .toIso8601String(),
        },
      },
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'scope comes from the retained branch claim, not a name or directory entitlement',
    () async {
      final lab = _Round();
      await lab.setup();
      addTearDown(lab.dispose);
      await _select(ledger: false);
      await lab.rememberAccess();
      final c = lab.container;
      expect(c.read(directoryPilotAccessProvider)?.branchId, _branch);
      expect(c.read(businessLocalLedgerScopeProvider), isNull);
      expect(c.read(salesApiProvider), isNot(isA<LocalSalesApi>()));
      // The owner opens another branch of the same organization offline with
      // the organization's signed context (no cross-branch session).
      await _select(ledger: true, branch: _sibling, claimedBranch: _branch);
      c.read(branchEpochProvider.notifier).state++;
      expect(c.read(businessLocalLedgerScopeProvider)?.branchId, _sibling);
      expect(c.read(businessLocalLedgerScopeProvider)?.writerSession, isNull);
      await _select(ledger: true);
      c.read(branchEpochProvider.notifier).state++;
      expect(c.read(businessLocalLedgerScopeProvider)?.branchId, _branch);
      expect(c.read(salesApiProvider), isA<LocalSalesApi>());
      (c.read(authProvider.notifier) as _SignedIn).setUser(
        _owner.copyWith(role: 'employee', id: _sibling),
      );
      expect(c.read(directoryPilotAccessProvider), isNull);
      expect(c.read(businessLocalLedgerScopeProvider), isNull);
    },
    skip: !_enabled,
  );

  for (final (online, always) in [
    (false, false),
    (true, false),
    (false, true),
    (true, true),
  ]) {
    testWidgets(
      'original screens reopen with no HTTP: ${online ? 'connected' : 'offline'} '
      'return, ${always ? 'allow always' : 'allow once'}',
      (tester) async {
        final lab = _Round();

        // Widget reads may already hold the store lock in Flutter's fake-clock
        // zone. Pump those continuations while real FFI work finishes.
        Future<void> withDisk(Future<void> Function() action) async {
          var finished = false;
          Object? error;
          StackTrace? trace;
          await tester.runAsync(() async {
            unawaited(
              action().then<void>(
                (_) => finished = true,
                onError: (Object e, StackTrace s) {
                  error = e;
                  trace = s;
                  finished = true;
                },
              ),
            );
          });
          for (var i = 0; !finished && i < 240; i++) {
            await tester.pump(const Duration(milliseconds: 20));
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)),
            );
          }
          if (!finished)
            fail('The encrypted ledger did not finish its disk work');
          if (error != null) Error.throwWithStackTrace(error!, trace!);
        }

        Future<T> withDiskResult<T>(Future<T> Function() action) async {
          late T result;
          await withDisk(() async {
            result = await action();
          });
          return result;
        }

        await tester.runAsync(() async {
          await lab.setup();
          await _select(ledger: true);
          await BranchScope.load();
          await lab.rememberAccess();
          await AppLocalizations.preload('ar');
        });
        tester.view.physicalSize = const Size(760, 2050);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        // Product selection plays a sound. Supply native acknowledgements so
        // this widget test doesn't depend on platform audio or its timeouts.
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const audio = 'xyz.luan/audioplayers';
        const paths = MethodChannel('plugins.flutter.io/path_provider');
        messenger.setMockMethodCallHandler(
          paths,
          (call) async => lab.root.path,
        );
        addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
        for (final name in [
          '$audio.global',
          '$audio.global/events',
          audio,
          for (final id in [
            'fyona_scan_ok',
            'fyona_scan_bad',
            'fyona_recon_eq',
          ])
            '$audio/events/$id',
        ]) {
          final channel = MethodChannel(name);
          messenger.setMockMethodCallHandler(channel, (call) async {
            final event = switch (call.method) {
              'seek' => {'event': 'audio.onSeekComplete'},
              'setSourceUrl' ||
              'setSourceBytes' => {'event': 'audio.onPrepared', 'value': true},
              'resume' => {'event': 'audio.onComplete'},
              _ => null,
            };
            if (name == audio && event != null) {
              final player = call.arguments['playerId'];
              final reply = const StandardMethodCodec().encodeSuccessEnvelope(
                event,
              );
              if (call.method == 'resume') {
                Timer.run(
                  () => messenger.handlePlatformMessage(
                    '$audio/events/$player',
                    reply,
                    null,
                  ),
                );
              } else {
                unawaited(
                  messenger.handlePlatformMessage(
                    '$audio/events/$player',
                    reply,
                    null,
                  ),
                );
              }
            }
            return null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        }

        final router = GoRouter(
          initialLocation: RouteNames.banks,
          routes: [
            GoRoute(
              path: RouteNames.dashboard,
              builder: (_, _) => const Scaffold(body: BusinessRecentOps()),
            ),
            GoRoute(
              path: RouteNames.businessTransactions,
              builder: (_, _) => const BusinessTransactionsPage(),
            ),
            GoRoute(
              path: RouteNames.businessTransactionDetails,
              builder: (_, state) {
                expect(state.uri.query, isEmpty);
                final target = state.extra! as LocalCommerceTarget;
                return BusinessTransactionDetailsPage(
                  sourceType: target.kind!,
                  sourceId: target.id,
                  localTarget: target,
                );
              },
            ),
            GoRoute(
              path: RouteNames.businessIncomeExpense,
              builder: (_, _) => const BusinessIncomeExpensePage(),
            ),
            GoRoute(
              path: RouteNames.banks,
              builder: (_, _) => const Scaffold(body: BusinessBanksPage()),
            ),
            GoRoute(
              path: RouteNames.inventoryProductEdit,
              builder: (_, _) => const ProductFormPage(),
            ),
            GoRoute(
              path: RouteNames.inventoryProduct,
              builder: (_, state) {
                final target = state.extra! as LocalCommerceTarget;
                return ProductDetailPage(id: target.id, localTarget: target);
              },
            ),
            GoRoute(
              path: RouteNames.inventoryProductMovements,
              builder: (_, state) {
                expect(state.uri.query, isEmpty);
                final target = state.extra! as LocalCommerceTarget;
                return ProductMovementsPage(id: target.id, localTarget: target);
              },
            ),
            GoRoute(
              path: RouteNames.salesAdd,
              builder: (_, _) => const SaleInvoicePage(),
            ),
            GoRoute(
              path: RouteNames.purchasesAdd,
              builder: (_, _) => const PurchaseInvoicePage(),
            ),
            GoRoute(
              path: RouteNames.invoicesView,
              builder: (_, state) {
                final target = state.extra! as LocalCommerceTarget;
                return InvoiceViewPage(
                  id: target.id,
                  type: target.kind!,
                  localCommerce: target,
                );
              },
            ),
            GoRoute(
              path: RouteNames.returns,
              builder: (_, _) => const ReturnsPage(),
            ),
            GoRoute(
              path: RouteNames.returnsAdd,
              builder: (_, _) => const ReturnCreatePage(kind: 'sale_return'),
            ),
            GoRoute(
              path: RouteNames.returnsPickInvoice,
              builder: (_, _) => const InvoicePickerPage(kind: 'sale_return'),
            ),
            GoRoute(
              path: RouteNames.returnsView,
              builder: (_, state) {
                final target = state.extra! as LocalCommerceTarget;
                return ReturnViewPage(
                  id: target.id,
                  kind: target.kind!,
                  localTarget: target,
                );
              },
            ),
          ],
        );
        addTearDown(router.dispose);
        Future<void> mount() => tester.pumpWidget(
          UncontrolledProviderScope(
            container: lab.container,
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
            ),
          ),
        );

        Future<void> until(Finder target) async {
          for (var i = 0; i < 120; i++) {
            await tester.pump(const Duration(milliseconds: 45));
            if (target.evaluate().isNotEmpty) return;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)),
            );
          }
          expect(
            target,
            findsWidgets,
            reason: tester
                .widgetList<Text>(find.byType(Text))
                .map((w) => w.data)
                .whereType<String>()
                .take(28)
                .join(' | '),
          );
        }

        Future<void> tap(Finder target) async {
          await until(target);
          await tester.ensureVisible(target);
          final visible = target.hitTestable();
          await until(visible);
          await tester.tap(visible);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 360));
        }

        Finder field(String caption) => find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              (w.decoration?.hintText == caption ||
                  w.decoration?.labelText == caption),
        );
        Finder exact(String value) =>
            find.byWidgetPredicate((w) => w is Text && w.data == value);
        Finder sheet(String label) => find.descendant(
          of: find.byType(BottomSheet),
          matching: exact(label),
        );
        Future<void> enter(String label, String text) async {
          final target = field(label);
          await until(target);
          await tester.ensureVisible(target);
          await tester.enterText(target, text);
          tester.testTextInput.hide();
          await tester.pump();
        }

        Future<void> doubleSubmit(
          Finder label, {
          bool bank = false,
          bool cut = false,
        }) async {
          await until(label);
          final button = find
              .ancestor(
                of: label,
                matching: bank
                    ? find.byType(ElevatedButton)
                    : find.byType(FilledButton),
              )
              .first;
          final handler = bank
              ? tester.widget<ElevatedButton>(button).onPressed!
              : tester.widget<FilledButton>(button).onPressed!;
          // Use the real handler twice before Flutter has a chance to rebuild.
          await tester.runAsync(() async {
            handler();
            if (cut) lab.connectivity.debugSetOnline(false);
            handler();
          });
          await tester.pump();
          expect(
            find.descendant(
              of: button,
              matching: find.byType(CircularProgressIndicator),
            ),
            findsNothing,
          );
        }

        Future<void> accountPicker(
          String button, {
          String bank = _bankName,
        }) async {
          await tap(exact(button));
          await tap(sheet(bank));
          await tap(sheet(currencyLabel(_currency)));
        }

        Future<void> runRound() async {
          await mount();
          await tap(exact('إضافة بنك'));
          await enter('اسم البنك', _bankName);
          await enter('رصيد البداية', '1000');
          await tap(field('اختر العملة'));
          final selector = find.byType(CurrencySelector);
          await tester.enterText(
            find.descendant(of: selector, matching: find.byType(TextField)),
            _currency,
          );
          tester.testTextInput.hide();
          await tester.pump();
          await tap(
            find.descendant(
              of: selector,
              matching: exact(currencyName(_currency)),
            ),
          );
          expect(tester.widget<CurrencySelector>(selector).value, _currency);
          await doubleSubmit(exact('إضافة'), bank: true);
          await until(exact(_bankName));
          expect(field('اسم البنك'), findsNothing);

          // All pickers use the bank commit, not a legacy cash read.
          await withDisk(() async {
            for (final provider in [
              saleAccountsProvider,
              purchaseAccountsProvider,
              returnAccountsProvider,
            ]) {
              // The new bank, next to the branch's own cash account.
              final banks = [
                for (final row in await lab.container.read(provider.future))
                  row['bank'],
              ];
              expect(banks.where((b) => b == _bankName), hasLength(1));
            }
          });

          lab.connectivity.debugSetOnline(true);
          router.go(RouteNames.inventoryProductEdit);
          await enter('اسم المنتج', _productName);
          await enter('الكمية الحالية', '5');
          await doubleSubmit(exact('حفظ'));
          await until(find.byType(ProductDetailPage));
          await until(exact(_productName));
          final product = tester.widget<ProductDetailPage>(
            find.byType(ProductDetailPage),
          );
          final productTarget = product.localTarget!;
          lab.connectivity.debugSetOnline(false);

          Future<void> invoice({required bool purchase}) async {
            router.go(purchase ? RouteNames.purchasesAdd : RouteNames.salesAdd);
            await tap(
              exact(purchase ? 'إضافة منتجات الشراء' : 'إضافة منتجات البيع'),
            );
            await tap(sheet('بحث وتحديد منتجات'));
            await tester.pump(const Duration(milliseconds: 400));
            await tap(sheet(_productName));
            await tap(sheet('حفظ (1)'));
            // Owner 15-12: nothing is asked — the invoice starts paid in
            // full into the branch's Cash account. The account is still the
            // same field: tapped here to pay into the bank instead.
            await until(exact('دفع كامل'));
            expect(exact('تحديد نسبة الدفع'), findsNothing);
            final account = find.byWidgetPredicate(
              (w) => w is SaleField && w.compact && w.value.contains('كاش'),
            );
            await tap(account);
            await tap(sheet(_bankName));
            await tap(sheet(currencyLabel(_currency)));
            final prices = find.byWidgetPredicate(
              (w) =>
                  w is TextField &&
                  (w.decoration?.labelText?.startsWith(
                        purchase ? 'سعر الشراء' : 'السعر',
                      ) ??
                      false),
            );
            await until(prices);
            await tester.enterText(prices.first, purchase ? '200' : '13500');
            tester.testTextInput.hide();
            await tester.pump();
            if (purchase) lab.connectivity.debugSetOnline(true);
            await doubleSubmit(
              exact(purchase ? 'إصدار فاتورة الشراء' : 'إصدار الفاتورة'),
              cut: purchase,
            );
            final success = find.byType(
              purchase ? PurchaseSuccessDialog : SaleSuccessDialog,
            );
            await until(success);
            expect(
              find.descendant(
                of: success,
                matching: find.textContaining(
                  purchase
                      ? 'تم إصدار فاتورة الشراء بنجاح'
                      : 'تم إصدار الفاتورة',
                ),
              ),
              findsOneWidget,
            );
            await tap(exact('عرض المزيد عن الفاتورة'));
            await tap(exact('عرض الفاتورة'));
            await until(find.byType(InvoiceViewPage));
            await until(find.textContaining(purchase ? 'PUR-' : 'INV-'));
            expect(
              GoRouterState.of(
                tester.element(find.byType(InvoiceViewPage)),
              ).uri.query,
              isEmpty,
            );
          }

          await invoice(purchase: false);
          await invoice(purchase: true);
          final refundAccount = await withDiskResult(() async {
            final scope = lab.container.read(businessLocalLedgerScopeProvider)!;
            final grant = BusinessLedgerAccess(scope, {
              BusinessLedgerAction.createBank,
            });
            return lab.store.withLedger(
              grant,
              () => scope,
              (db) => db.createAccount(
                grant,
                commandId: const Uuid().v4(),
                bankName: _refundBank,
                accountName: _refundBank,
                accountNumber: '102',
                currency: _currency,
                openingMinor: 300000,
              ),
            );
          });
          lab.connectivity.debugSetOnline(online);
          router.go(RouteNames.returns);
          await until(exact('المرتجعات'));
          await tap(exact('ارجاع منتجات من قبل العميل'));
          await tap(exact('اختر الفاتورة'));
          final invoiceNumber = find.textContaining('INV-');
          await until(invoiceNumber);
          await tap(invoiceNumber.first);
          await tap(exact('تحديد الكل'));
          await accountPicker('اختر الحساب', bank: _refundBank);
          await doubleSubmit(exact('تأكيد المرتجع'));
          await until(exact(AppLocalizations.t('payNegOnce')));
          expect(
            exact(AppLocalizations.t('payNegAlways')).hitTestable(),
            findsOneWidget,
          );
          expect(find.byType(ReturnSuccessDialog), findsNothing);
          await tap(exact(AppLocalizations.t('payNegCancel')));
          await withDisk(() async {
            final scope = lab.container.read(businessLocalLedgerScopeProvider)!;
            final grant = BusinessLedgerAccess(scope, {
              BusinessLedgerAction.readBank,
              BusinessLedgerAction.changeNegativePolicy,
            });
            final accounts = await lab.store.withLedger(
              grant,
              () => scope,
              (db) => db.accounts(grant),
            );
            expect(
              accounts.singleWhere(
                (a) => a['bank_name'] == _refundBank,
              )['balance_minor'],
              300000,
            );
            expect(
              await lab.container.read(returnsApiProvider).list(),
              isEmpty,
            );
            expect(
              await lab.store.withLedger(
                grant,
                () => scope,
                (db) => db.savedAllowNegative(grant),
              ),
              isNull,
            );
          });
          await doubleSubmit(exact('تأكيد المرتجع'));
          await until(exact(AppLocalizations.t('payNegOnce')));
          await tap(
            exact(AppLocalizations.t(always ? 'payNegAlways' : 'payNegOnce')),
          );
          await until(find.byType(ReturnSuccessDialog));
          expect(find.textContaining('تم تسجيل المرتجع #RTN-'), findsOneWidget);
          expect(tester.takeException(), isNull);
          expect(lab.attempted, isEmpty);

          // Reopening offline proves the refund wasn't waiting in a network queue.
          lab.connectivity.debugSetOnline(false);
          await tester.pumpWidget(const SizedBox.shrink());
          // Dispose the providers and reopen the same encrypted file with the
          // retained scope, no caches, no seeded accounts and no connectivity.
          await withDisk(() async {
            await lab.closeStore();
            await BranchScope.load();
            lab.reopen();
            expect(
              lab.container.read(businessLocalLedgerScopeProvider)?.branchId,
              _branch,
            );
            final rows = await lab.container
                .read(inventoryApiProvider)
                .listProducts();
            expect(rows.single['name'], _productName);
            expect(rows.single['stock'], 6);
            final invoices = lab.container.read(invoicesApiProvider);
            for (final (kind, total, paid) in [
              ('sale', 13500, 0),
              ('purchase', 200, 200),
            ]) {
              final row = (await invoices.list(type: kind)).single;
              final doc = await invoices.getInvoice('${row['id']}');
              expect(doc['total'], total);
              expect(doc['paid_amount'], paid);
              expect((doc['payments'] as List).single['amount'], total);
              expect(doc['balance'], 0);
            }
            expect(
              (await lab.container.read(returnsApiProvider).list())
                  .single['total'],
              13500,
            );
            expect(
              (await lab.container.read(
                saleAccountsProvider.future,
              )).singleWhere((a) => a['bank'] == _refundBank)['balance'],
              '-10500.00',
            );
            final scope = lab.container.read(businessLocalLedgerScopeProvider)!;
            final grant = BusinessLedgerAccess(scope, {
              BusinessLedgerAction.changeNegativePolicy,
              BusinessLedgerAction.readBank,
            });
            await lab.store.withLedger(grant, () => scope, (db) async {
              expect(
                await db.savedAllowNegative(grant),
                always ? isTrue : isNull,
              );
              final legs = await db.statement(
                grant,
                refundAccount['id'] as String,
              );
              expect(legs.map((leg) => leg['delta_minor']), [-1350000, 300000]);
            });
          });
          router.go(RouteNames.returns);
          await mount();
          await tap(find.textContaining('RTN-'));
          await until(find.byType(ReturnViewPage));
          await until(
            find.descendant(
              of: find.byType(ReturnViewPage),
              matching: find.textContaining('RTN-'),
            ),
          );
          expect(
            GoRouterState.of(
              tester.element(find.byType(ReturnViewPage)),
            ).uri.query,
            isEmpty,
          );
          router.go(RouteNames.dashboard);
          await until(exact('أحدث العمليات'));
          final recentReturn = find.descendant(
            of: find.byType(BusinessRecentOps),
            matching: find.textContaining('RTN-'),
          );
          await until(recentReturn);
          expect(recentReturn, findsOneWidget);
          await tap(recentReturn);
          await until(find.byType(BusinessTransactionDetailsPage));
          await tap(exact(AppLocalizations.t('viewInvoice')));
          await until(
            find.descendant(
              of: find.byType(ReturnViewPage),
              matching: find.textContaining('RTN-'),
            ),
          );
          router.go(RouteNames.businessIncomeExpense);
          final manualPage = find.byType(BusinessIncomeExpensePage);
          await until(manualPage);
          await until(
            find.descendant(
              of: manualPage,
              matching: exact(AppLocalizations.t('txEmpty')),
            ),
          );
          expect(
            find.descendant(
              of: manualPage,
              matching: find.textContaining('RTN-'),
            ),
            findsNothing,
          );
          router.go(RouteNames.businessTransactions);
          Finder transaction(String prefix) => find.descendant(
            of: find.byType(BusinessTransactionsPage),
            matching: find.textContaining(prefix),
          );
          await until(transaction('RTN-'));
          expect(transaction('INV-'), findsWidgets);
          expect(transaction('PUR-'), findsWidgets);
          for (final prefix in ['INV-', 'PUR-']) {
            await tap(transaction(prefix).first);
            await tap(exact(AppLocalizations.t('viewInvoice')));
            await until(
              find.descendant(
                of: find.byType(InvoiceViewPage),
                matching: find.textContaining(prefix),
              ),
            );
            router.go(RouteNames.businessTransactions);
            await until(transaction('RTN-'));
          }
          router.go(RouteNames.inventoryProduct, extra: productTarget);
          await tap(exact('${AppLocalizations.t('invShowBatches')} (2)'));
          final batches = find.byType(BottomSheet);
          Finder batchText(String fragment) => find.descendant(
            of: batches,
            matching: find.textContaining(fragment),
          );
          expect(
            find.descendant(of: batches, matching: exact(_productName)),
            findsNWidgets(2),
          );
          expect(
            batchText('${AppLocalizations.t('invBatchReceived')}: 5'),
            findsOneWidget,
          );
          expect(
            batchText('${AppLocalizations.t('invBatchReceived')}: 1'),
            findsOneWidget,
          );
          expect(
            batchText('${AppLocalizations.t('invPurchasePrice')}: 200'),
            findsOneWidget,
          );
          Navigator.of(tester.element(batches)).pop();
          await tester.pumpAndSettle();
          await tap(exact('إحصائيات المنتج'));
          final stats = find.byType(ProductMovementsPage);
          await until(
            find.descendant(
              of: stats,
              matching: exact(AppLocalizations.t('invStatPurchases')),
            ),
          );
          expect(
            find.descendant(
              of: stats,
              matching: exact(AppLocalizations.t('invLoadError')),
            ),
            findsNothing,
          );
          expect(lab.attempted, isEmpty);

          // A purchase movement opens a tidy sheet: the invoice number on its
          // own line, short (PUR-1 in order once the branch's documents were
          // read, else PUR-XXXXXXXX), never inside the notes; «عرض
          // الفاتورة» opens the Business invoice screen, not the old one.
          await tap(find.descendant(
            of: stats,
            matching: exact(AppLocalizations.t('invMovementPurchase')),
          ).first);
          final docNo = find.byKey(const ValueKey('movement-doc-number'));
          await until(docNo);
          final shown = tester.widget<Text>(docNo).data!;
          expect(shown, matches(RegExp(r'^PUR-([0-9]+|[0-9A-F]{8})$')));
          expect(
            find.descendant(
              of: find.byType(BottomSheet),
              matching: exact(AppLocalizations.t('saleNotes')),
            ),
            findsNothing,
          );
          await tap(find.byKey(const ValueKey('movement-open-document')));
          await until(
            find.descendant(
              of: find.byType(InvoiceViewPage),
              matching: find.textContaining('PUR-'),
            ),
          );
          expect(lab.attempted, isEmpty);

          // Deliberately keep an old detail mounted across a connected branch
          // change: neither provider reload nor a later frame may send its ID.
          router.go(RouteNames.inventoryProduct, extra: productTarget);
          await until(exact(_productName));
          await tester.pump(const Duration(milliseconds: 360));
          lab.connectivity.debugSetOnline(true);
          await withDisk(() => _select(ledger: false, branch: _sibling));
          lab.container.read(branchEpochProvider.notifier).state++;
          await until(exact('غير مصرح بالوصول'));
          expect(exact(_productName), findsNothing);
          await withDisk(() async {
            await expectLater(
              lab.container.read(
                productDetailProvider((
                  id: product.id,
                  target: productTarget,
                )).future,
              ),
              throwsA(isA<DirectoryAccessDenied>()),
            );
          });
          expect(tester.takeException(), isNull);
          expect(lab.attempted, isEmpty);
        }

        try {
          await runRound();
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await withDisk(lab.dispose);
        }
      },
      skip: !_enabled,
    );
  }

  testWidgets(
    'original customer and supplier buttons use only scoped consent transport',
    (tester) async {
      const entries = {
        DirectoryPartyKind.customer: 'عميل الاختبار',
        DirectoryPartyKind.supplier: 'مورد الاختبار',
      };
      final localIds = <DirectoryPartyKind, String>{};
      final posted = <String, String>{};
      const code = {'code': '123456'};
      const phone = {'phone': '771234567', 'country': 'YE'};
      final lab = _Round(
        onShareRequest: (request, handler) {
          expect(request.method, 'POST');
          expect(
            request.headers['X-Branch-Token'],
            _selectionToken(branch: _branch, ledger: true),
          );
          final parts = request.uri.pathSegments;
          expect(parts.take(4), ['api', 'v1', 'business', 'party-sharing']);
          final data = Map<String, dynamic>.from(request.data as Map);
          if (parts.last == 'lookup') {
            final kind = data.remove('kind') as String;
            expect(data, kind == 'customer' ? code : phone);
            handler.resolve(
              Response(
                requestOptions: request,
                data: {
                  'data': {'found': true, 'name': 'حساب تجريبي'},
                },
              ),
            );
            return;
          }
          expect(parts.last, 'invite');
          final kind = DirectoryPartyKind.values.byName(parts[4]);
          final shareKey = parts[5];
          expect(isDirectoryId(shareKey), isTrue);
          expect(localIds.values, isNot(contains(shareKey)));
          expect(data, kind == DirectoryPartyKind.customer ? code : phone);
          expect(posted.containsKey(kind.name), isFalse);
          posted[kind.name] = shareKey;
          handler.resolve(
            Response(
              requestOptions: request,
              data: {
                'data': {
                  'id': const Uuid().v4(),
                  'status': 'pending',
                  'revision': 1,
                },
              },
            ),
          );
        },
      );
      await tester.runAsync(() async {
        await lab.setup();
        await _select(ledger: true);
        await lab.rememberAccess();
        await AppLocalizations.preload('ar');
        final scope = lab.container.read(businessLocalLedgerScopeProvider)!;
        for (final entry in entries.entries) {
          localIds[entry.key] = (await lab.store.add(
            scope,
            entry.key,
            name: entry.value,
          )).id;
        }
        lab.connectivity.debugSetOnline(true);
      });
      final router = GoRouter(
        initialLocation: RouteNames.customers,
        routes: [
          GoRoute(
            path: RouteNames.customers,
            builder: (_, _) => const CustomersPage(),
          ),
          GoRoute(
            path: RouteNames.suppliers,
            builder: (_, _) => const SuppliersPage(),
          ),
          GoRoute(
            path: '/customers/detail',
            builder: (_, state) => PartyDetailPage(
              id: '',
              isSupplier: false,
              localParty: state.extra as DirectoryPartyReference,
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      Future<void> see(Finder target) async {
        for (var i = 0; i < 130; i++) {
          await tester.pump(const Duration(milliseconds: 35));
          if (target.evaluate().isNotEmpty) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
        }
        expect(target, findsOneWidget);
      }

      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: lab.container,
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('ar'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
            ),
          ),
        );
        for (final kind in entries.keys) {
          final supplier = kind == DirectoryPartyKind.supplier;
          final list = supplier
              ? find.byType(SuppliersPage)
              : find.byType(CustomersPage);
          if (supplier) router.go(RouteNames.suppliers);
          await see(
            find.descendant(of: list, matching: find.text(entries[kind]!)),
          );
          // Owner 07-12: the invitation is the list tag itself.
          final track = find.descendant(
            of: list,
            matching: find.byKey(const Key('party-link-invite')),
          );
          await see(track.hitTestable());
          await tester.tap(track);
          final title = find.text(
            AppLocalizations.t(
              supplier ? 'trackAddSupplier' : 'trackAddCustomer',
            ),
          );
          await see(title.hitTestable());
          if (supplier) {
            await tester.tap(find.byKey(const ValueKey('tracking-mode-phone')));
            await tester.pump();
          }
          await tester.enterText(
            find.byKey(
              ValueKey(
                supplier ? 'tracking-phone-input' : 'tracking-code-input',
              ),
            ),
            supplier ? '٧٧١٢٣٤٥٦٧' : '١٢٣٤٥٦',
          );
          tester.testTextInput.hide();
          await tester.pumpAndSettle();
          await tester.tap(find.text('بحث'));
          await see(find.text('حساب تجريبي'));
          await tester.tap(find.text('نعم، أرسل الدعوة'));
          await see(find.text(AppLocalizations.t('merchantDone')));
          await tester.pump(const Duration(milliseconds: 350));
          expect(title, findsNothing);
          final scope = lab.container.read(businessLocalLedgerScopeProvider)!;
          final status = await tester.runAsync(
            () => lab.container
                .read(localBusinessPartySharingProvider)!
                .cachedStatus(
                  DirectoryPartyReference(
                    scope: scope,
                    kind: kind,
                    id: localIds[kind]!,
                  ),
                ),
          );
          expect(status?['status'], 'pending');
          await tester.pump(const Duration(seconds: 4));
          await tester.pump(const Duration(milliseconds: 350));
        }
        expect(posted.keys, ['customer', 'supplier']);
        expect(posted.values.toSet(), hasLength(2));
        // The original detail card sees the same persisted invitation offline.
        lab.connectivity.debugSetOnline(false);
        router.go(RouteNames.customers);
        await see(
          find
              .descendant(
                of: find.byType(CustomersPage),
                matching: find.text(entries[DirectoryPartyKind.customer]!),
              )
              .hitTestable(),
        );
        await tester.tap(
          find
              .descendant(
                of: find.byType(CustomersPage),
                matching: find.text(entries[DirectoryPartyKind.customer]!),
              )
              .hitTestable(),
        );
        // Owner 07-12: a pending invitation shows its state, not a second
        // invite button.
        await see(
          find
              .descendant(
                of: find.byType(PartyDetailPage),
                matching: find.byKey(const Key('party-link-pending')),
              )
              .hitTestable(),
        );
        expect(
          find.descendant(
            of: find.byType(PartyDetailPage),
            matching: find.byKey(const Key('party-link-action')),
          ),
          findsNothing,
        );
        expect(lab.attempted, isEmpty);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(lab.dispose);
      }
    },
    skip: !_enabled,
  );

  test(
    'cash is created when the device ledger opens after the home screen',
    () async {
      // Owner 06-12: first launch showed one SAR cash card, then «no bank
      // accounts». The warm-up ran before the ledger opened (server path)
      // and never ran again. It re-runs when the ledger opens.
      final lab = _Round();
      await lab.setup();
      addTearDown(lab.dispose);
      // The branch claim without the device ledger yet (it arrives later).
      await _select(ledger: false);
      final c = lab.container;
      final auth = c.read(authProvider.notifier) as _SignedIn;
      c.read(branchEpochProvider.notifier).state++;
      final keep = c.listen(localCashWarmupProvider, (_, _) {});
      addTearDown(keep.close);
      expect(c.read(localBusinessBankingProvider), isNull);
      await c.read(localCashWarmupProvider.future);
      // The signed ledger claim arrives with the account refresh: the device
      // ledger opens without a branch switch (no epoch change).
      await _select(ledger: true);
      auth.setUser(_owner);
      expect(c.read(localBusinessBankingProvider), isNotNull);
      await lab.rememberAccess();
      expect(await c.read(localCashWarmupProvider.future), isTrue);
      final accounts = await c.read(localBusinessBankingProvider)!.accounts();
      expect(
        accounts.where((a) => a['bank_name'] == 'كاش' && a['currency'] == _currency),
        hasLength(1),
      );
    },
    skip: !_enabled,
  );

  test(
    'a branch born offline opens its ledger with the account grant',
    () async {
      final lab = _Round();
      await lab.setup();
      addTearDown(lab.dispose);
      // The owner worked online in the main branch once.
      await _select(ledger: true);
      await lab.rememberAccess();
      final c = lab.container;
      // A branch created offline: never had a live answer of its own.
      await _select(ledger: true, branch: _sibling, claimedBranch: _branch);
      c.read(branchEpochProvider.notifier).state++;
      expect(c.read(businessLocalLedgerScopeProvider)?.branchId, _sibling);
      final home = await c.read(businessReportsApiProvider).home(null, null, _currency);
      expect(home, isA<Map<String, dynamic>>());
      final banks = c.read(businessBanksProvider.notifier);
      await banks.ensureLocalCash([_currency]);
      final local = c.read(localBusinessBankingProvider)!;
      final accounts = await local.accounts();
      expect(accounts.where((a) => a['bank_name'] == 'كاش' && a['currency'] == _currency), hasLength(1));
      // Branch currency customization (profile) saves on the device.
      final before = await local.cashCurrencies();
      await local.saveCashCurrencies(before, {...before, 'SAR', 'USD'}, const Uuid().v4());
      expect(await local.cashCurrencies(), {_currency, 'SAR', 'USD'});
      await local.saveCashCurrencies(
        await local.cashCurrencies(), {_currency, 'SAR'}, const Uuid().v4());
      expect(await local.cashCurrencies(), {_currency, 'SAR'});
    },
    skip: !_enabled,
  );

  testWidgets('Sara settles and deletes a customer and a supplier on the branch ledger itself', (tester) async {
    final lab = _Round();
    late WidgetRef screen;
    await tester.runAsync(() async {
      await lab.setup();
      SharedPreferences.setMockInitialValues({'enabled_currencies_biz_${_owner.id}_$_branch': ['SAR', 'USD']});
      await _select(ledger: true);
      await BranchScope.load();
      await lab.rememberAccess();
    });
    await tester.pumpWidget(UncontrolledProviderScope(container: lab.container,
        child: Consumer(builder: (_, ref, _) { screen = ref; return const SizedBox(); })));
    await tester.runAsync(() async {
      Future<Map<String, dynamic>> say(String method, String path, [Map<String, dynamic>? body]) =>
          BusinessDeviceRouter.handle(lab.container.read, method: method, path: path, body: body, screen: screen);
      Future<Object?> ok(String method, String path, [Map<String, dynamic>? body]) async {
        final r = await say(method, path, body);
        expect(r['success'], isTrue, reason: '$method $path: $r');
        return r['data'];
      }

      await ok('POST', '/products', {'name': 'سكر', 'unit': 'كيس', 'price': 100, 'stock': 50});
      await ok('POST', '/customers', {'name': 'مطعم الريان'});
      await ok('POST', '/suppliers', {'name': 'النخبة'});
      await ok('POST', '/banking/accounts', {'bank_name': 'الراجحي', 'currency': 'SAR', 'balance': '1000'});
      final bank = (await ok('GET', '/banking/accounts') as List).firstWhere((b) => b['bank_name'] == 'الراجحي');
      final sugar = (await ok('GET', '/products') as List).first, customer = (await ok('GET', '/customers') as List).first,
          supplier = (await ok('GET', '/suppliers') as List).first;
      Map<String, dynamic> credit(String who, Map party, num q) => {who: party['id'], 'currency': 'SAR', 'idempotency_key': const Uuid().v4(),
        'items': [{'product_id': sugar['id'], 'description': 'سكر', 'quantity': q, 'unit_price': 100}], 'payments': const []};
      await ok('POST', '/invoices/issue-sale', credit('customer_id', customer, 3));
      await ok('POST', '/invoices/issue-purchase', credit('supplier_id', supplier, 8));
      Future<double> money() async => double.parse('${(await ok('GET', '/banking/accounts/${bank['id']}') as Map)['balance']}'.replaceAll(',', ''));
      Future<double> owed(String kind, Map party) async {
        final debts = (await ok('GET', '/$kind/${party['id']}/balance') as Map)['debts'] as List;
        return debts.isEmpty ? 0 : double.parse('${debts.first['total']}'.replaceAll(',', ''));
      }

      expect((await owed('customers', customer), await owed('suppliers', supplier), await money()), (300, 800, 1000));
      await ok('POST', '/customers/${customer['id']}/payments', {'amount': 120, 'bank_account_id': bank['id']});
      expect((await owed('customers', customer), await money()), (180, 1120));
      // More than what is left, a foreign amount, an empty account: refused, nothing moves.
      for (final body in [{'amount': 500, 'bank_account_id': bank['id']}, {'amount': 50, 'currency': 'USD', 'bank_account_id': bank['id']}, {'amount': 50}]) {
        expect((await say('POST', '/customers/${customer['id']}/payments', body))['success'], isFalse, reason: '$body');
      }
      await ok('POST', '/suppliers/${supplier['id']}/payments', {'amount': 700, 'bank_account_id': bank['id']});
      expect((await owed('suppliers', supplier), await money()), (100, 420));
      await ok('POST', '/customers/${customer['id']}/payments', {'amount': 180, 'bank_account_id': bank['id']});
      expect((await owed('customers', customer), await money()), (0, 600));
      expect((await say('POST', '/customers/${customer['id']}/payments', {'amount': 1, 'bank_account_id': bank['id']}))['success'], isFalse);
      await ok('DELETE', '/customers/${customer['id']}');
      expect(await ok('GET', '/customers'), isEmpty);
      expect(await ok('GET', '/suppliers'), hasLength(1));
      expect(await money(), 600, reason: 'what was collected stays in the bank');
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(lab.dispose);
  }, skip: !_enabled);

  // The app's own screens for Sara's explanations (owner 25-12b/c): the real
  // pages, with the place of every button read from the page itself, in both
  // languages. Run only to make the pictures (the run ends with a "timer still
  // pending" complaint after every picture is written):
  //   --dart-define=SARA_SHOTS=<folder> --dart-define=SARA_LANG=ar|en
  //   --dart-define=SARA_DEVICE=desk|phone|personal, then tools/sara_shots/build.py.
  testWidgets('screens for Sara', (tester) async {
    final lab = _Round();
    final en = _shotLang == 'en', desk = _shotDevice == 'desk', personal = _shotDevice == 'personal';
    String d(String ar, String english) => en ? english : ar;
    DesktopEdition.debugOverride = desk;
    addTearDown(() => DesktopEdition.debugOverride = null);
    final customer = d('أحمد صالح', 'Ahmed Saleh'), supplier = d('مؤسسة النور', 'Al Noor Trading'), coffee = d('قهوة عربية 500 جرام', 'Arabic coffee 500 g');
    await tester.runAsync(() async {
      if (personal) {
        sqfliteFfiInit();
        databaseFactory = databaseFactoryFfi;
        installPersonalLedgerForTests();
        await PersonalAccountTypeStore.load();   // opened here, outside the page's own clock
      }
      await lab.setup(personal: personal ? _PersonalBook(en) : null);
      SharedPreferences.setMockInitialValues({
        'enabled_currencies_biz_${_owner.id}_$_branch': ['SAR'], 'wallet_currency': 'SAR', 'locale': _shotLang, 'app_locale': _shotLang, 'language': _shotLang,
      });
      await _select(ledger: true);
      await BranchScope.load();
      await lab.rememberAccess();
      if (personal) (lab.container.read(authProvider.notifier) as _SignedIn).setUser(_owner.copyWith(preferredUsageMode: 'personal'));
      await AppLocalizations.preload(_shotLang);
      AppLocalizations.setStaticLanguage(_shotLang);
      setCurrentLocale(_shotLang);
      for (final f in jsonDecode(await rootBundle.loadString('FontManifest.json')) as List) {
        final loader = FontLoader('${f['family']}');
        for (final a in f['fonts'] as List) {
          loader.addFont(rootBundle.load('${a['asset']}'));
        }
        await loader.load();
      }
      if (personal) return;
      Future<Object?> seed(String method, String path, [Map<String, dynamic>? body]) async {
        final r = await BusinessDeviceRouter.handle(lab.container.read, method: method, path: path, body: body);
        if (r['success'] != true) debugPrint('seed $path: $r');
        return r['data'];
      }

      for (final (name, price, stock) in [
        (d('زعفران 5 جرام', 'Saffron 5 g'), 120.0, 12), (d('هيل أخضر 250 جرام', 'Green cardamom 250 g'), 35.0, 40),
        (d('تمر سكري 1 كيلو', 'Sukkari dates 1 kg'), 65.0, 30), (coffee, 45.0, 50),
      ]) {
        await seed('POST', '/products', {'name': name, 'unit': d('قطعة', 'Piece'), 'price': price, 'stock': stock});
      }
      await seed('POST', '/customers', {'name': customer});
      await seed('POST', '/suppliers', {'name': supplier});
      await seed('POST', '/banking/accounts', {'bank_name': d('مصرف الراجحي', 'Al Rajhi Bank'), 'currency': 'SAR', 'balance': '12500', 'account_number': '1020'});
      final banks = await seed('GET', '/banking/accounts') as List? ?? const [];
      final products = await seed('GET', '/products') as List? ?? const [];
      final people = await seed('GET', '/customers') as List? ?? const [];
      final sellers = await seed('GET', '/suppliers') as List? ?? const [];
      if (banks.isEmpty || products.isEmpty || people.isEmpty) return;
      final bank = banks.where((b) => '${b['bank_name']}'.contains(d('الراجحي', 'Rajhi'))).firstOrNull ?? banks.first;
      Map<String, dynamic> line(int i, num q) => {'product_id': products[i]['id'], 'description': products[i]['name'], 'quantity': q, 'unit_price': products[i]['price'] ?? 45};
      await seed('POST', '/invoices/issue-sale', {'customer_id': people.first['id'], 'currency': 'SAR', 'items': [line(0, 2), line(1, 3)],
        'payments': [{'bank_account_id': bank['id'], 'amount': 100, 'currency': 'SAR'}], 'idempotency_key': const Uuid().v4()});
      await seed('POST', '/invoices/issue-purchase', {'supplier_id': sellers.first['id'], 'currency': 'SAR', 'items': [line(2, 5)],
        'payments': [{'bank_account_id': bank['id'], 'amount': 50, 'currency': 'SAR'}], 'idempotency_key': const Uuid().v4()});
    });
    lab.connectivity.debugSetOnline(true);      // no «offline» mark in the pictures
    AppColors.setLightMode(true);
    addTearDown(() => AppColors.setLightMode(false));
    final page = desk ? const Size(1280, 900) : const Size(372, 760);
    tester.view.physicalSize = page;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => lab.root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    final router = lab.container.read(goRouterProvider);
    final shot = GlobalKey();
    Widget frame(Widget app) => RepaintBoundary(key: shot, child: UncontrolledProviderScope(container: lab.container, child: app));
    await tester.pumpWidget(frame(MaterialApp.router(
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: AppTheme.lightTheme,
      locale: const Locale(_shotLang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
    )));
    Future<void> settle([int rounds = 22]) async {
      for (var i = 0; i < rounds; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 6)));
      }
      Object? e;
      while ((e = tester.takeException()) != null) {
        debugPrint('shot: ${'$e'.split('\n').first}');
      }
    }

    final words = await AppLocalizations.delegate.load(const Locale(_shotLang));
    final out = Directory(_shots)..createSync(recursive: true);
    Future<void> take(String id, String ar, String english) async {
      // No notice of a server that is not there in the tests.
      tester.stateList<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).forEach((m) => m.removeCurrentSnackBar());
      await tester.pump();
      final screen = Offset.zero & tester.view.physicalSize;
      final view = Rect.fromLTWH(0, 0, desk && id != 'home' ? 1030 : screen.width, screen.height);
      // Every word in the page's own order: the two languages build the same
      // page, so the same place in the list is the same button.
      final spots = <Object?>[];
      void add(Element e, String? raw, RenderBox? box) {
        final label = (raw ?? '').replaceAll('*', '').trim();
        var ok = box != null && box.hasSize && label.isNotEmpty && label.length <= 60 && !RegExp(r'^[\d.,:%/\s-]+$').hasMatch(label);
        Rect? r;
        if (ok) {
          final whole = box.localToGlobal(Offset.zero) & box.size;
          r = whole.intersect(view);
          ok = r.width >= 8 && r.height >= 8 && r.height >= whole.height * .7;
        }
        spots.add(ok ? [label, r!.left.round(), r.top.round(), r.width.round(), r.height.round()] : null);
      }

      bool shown(Element e) => find.byElementPredicate((x) => x == e).hitTestable().evaluate().isNotEmpty;
      for (final e in find.byType(Text).evaluate()) {
        // The whole button around the words; words alone are not a button.
        RenderBox? box;
        if (shown(e)) {
          e.visitAncestorElements((a) {
            final r = a.renderObject;
            if (r is! RenderBox || !r.hasSize || r.size.width > (desk ? 1010 : 371) || r.size.height > 190) return false;
            if (a.widget is InkWell || a.widget is GestureDetector || a.widget is ButtonStyleButton) box = r;
            return true;
          });
        }
        add(e, (e.widget as Text).data, box);
      }
      for (final e in find.byType(TextField).evaluate()) {
        final d = (e.widget as TextField).decoration;
        add(e, d?.labelText ?? d?.hintText, shown(e) ? e.renderObject as RenderBox? : null);
      }
      for (final e in find.byWidgetPredicate((w) => w is Tooltip || w is IconButton).evaluate()) {
        final w = e.widget;
        add(e, w is Tooltip ? w.message : (w as IconButton).tooltip, shown(e) ? e.renderObject as RenderBox? : null);
      }
      await tester.runAsync(() async {
        final img = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: desk ? 1.25 : 2);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/$id.png').writeAsBytesSync(png!.buffer.asUint8List());
        File('${out.path}/$id.json').writeAsStringSync(jsonEncode({'ar': ar, 'en': english, 'w': screen.width.round(), 'h': screen.height.round(), 'spots': spots}));
      });
      debugPrint('shot $id: ${router.routerDelegate.currentConfiguration.uri} · ${spots.nonNulls.length}/${spots.length}');
    }

    for (final (id, route, ar, english, steps) in desk ? [for (final p in _deskPages) (p.$1, p.$2, p.$3, p.$4, const <String>[])] : (personal ? _personalPages : _phonePages)) {
      if (_shotOnly.isNotEmpty && !_shotOnly.split(',').contains(id)) continue;
      // The first page of the computer is taller: the whole side menu shows.
      tester.view.physicalSize = desk && id == 'home' ? const Size(1280, 1060) : page;
      AppColors.setLightMode(true);
      if (steps.isNotEmpty || id == 'home') {   // the page opens fresh, not where the last picture left it
        router.go(personal ? '/personal/backup' : '/business/workspace');
        await settle(5);
      }
      router.go(route);
      await settle();
      var reached = true;
      for (final step in steps) {
        final (kind, value) = (step.split(':').first, step.substring(step.indexOf(':') + 1));
        final target = switch (kind) {
          'customer' => find.text(customer), 'supplier' => find.text(supplier), 'product' => find.text(coffee),
          'text' => find.text(value.split('|')[en ? 1 : 0]),
          'l' => find.text(words.translate(value)), 'icon' => find.byIcon(value == 'add' ? Icons.add : Icons.more_vert),
          'has' => find.textContaining(value.split('|')[en ? 1 : 0]),
          'key' => find.byKey(ValueKey(value)), 'tip' => find.byTooltip(value.split('|')[en ? 1 : 0]),
          _ => find.byType(Drawer),
        };
        // Further down a long page: it is built only when scrolled to.
        for (var i = 0; i < 6 && kind != 'drawer' && target.evaluate().isEmpty; i++) {
          final page = tester.stateList<ScrollableState>(find.byType(Scrollable)).where((s) => s.axisDirection == AxisDirection.down &&
              s.position.hasContentDimensions && s.position.maxScrollExtent - s.position.pixels > 1 && find.byWidget(s.widget).hitTestable().evaluate().isNotEmpty).lastOrNull;
          if (page == null) break;
          page.position.jumpTo((page.position.pixels + 300).clamp(0, page.position.maxScrollExtent));
          await settle(4);
        }
        if (kind == 'drawer') {
          tester.stateList<ScaffoldState>(find.byType(Scaffold)).where((s) => s.hasDrawer || s.hasEndDrawer).forEach((s) => s.hasDrawer ? s.openDrawer() : s.openEndDrawer());
        } else if (target.evaluate().isEmpty) {
          debugPrint('shot $id: nothing for $step');
          reached = false;
          break;
        } else {
          await tester.ensureVisible(target.first);
          await settle(4);
          await tester.tap(target.first, warnIfMissed: false);
        }
        await settle(14);
      }
      if (!reached) continue;
      if (router.routerDelegate.currentConfiguration.uri.path != Uri.parse(route).path && steps.isEmpty) {
        debugPrint('shot $id: the app went elsewhere');
        continue;
      }
      if (desk && id == 'settings') {
        await tester.ensureVisible(find.text(d('التفضيلات', 'Preferences')).first);
        await settle();
      }
      await take(id, ar, english);
      // A long page goes on in further pictures, each a screen lower.
      for (var part = 2; part <= 5; part++) {
        ScrollPosition? long;
        for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
          if (s.axisDirection != AxisDirection.down || !s.position.hasContentDimensions || s.position.viewportDimension < page.height * .4) continue;
          if (s.position.maxScrollExtent - s.position.pixels > 60 && find.byWidget(s.widget).hitTestable().evaluate().isNotEmpty) long = s.position;
        }
        if (long == null) break;
        long.jumpTo((long.pixels + long.viewportDimension * .8).clamp(0, long.maxScrollExtent));
        await settle(6);
        await take('${id}_$part', ar, english);
      }
      // A sheet or a dialog left open closes before the next page.
      for (var i = 0; i < 4 && steps.isNotEmpty; i++) {
        final nav = tester.stateList<NavigatorState>(find.byType(Navigator)).where((n) => n.canPop()).lastOrNull;
        if (nav == null) break;
        nav.pop();
        await settle(6);
      }
    }
    if (desk && !en && _shotOnly.isEmpty) {
      // Where the merchant writes the marketer's code on a computer.
      tester.view.physicalSize = page;
      await tester.pumpWidget(frame(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: const Locale(_shotLang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const DesktopSubscribePage(plan: {'price': 120, 'currency': 'USD', 'duration_days': 365, 'name_ar': 'اشتراك التاجر'}),
      )));
      await settle();
      await tester.runAsync(() async {
        final img = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 1.25);
        File('${out.path}/pay_pc.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
      });
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 10));
  }, skip: _shots.isEmpty || !_enabled, timeout: const Timeout(Duration(minutes: 12)));
}

/// The personal section's book for the pictures: an ordinary month.
class _PersonalBook extends PersonalFinanceService {
  _PersonalBook(this.en) : super();
  final bool en;
  String d(String ar, String english) => en ? english : ar;
  DateTime day(int ago) => DateTime.now().subtract(Duration(days: ago));

  @override
  Future<List<PersonalBankAccount>> getBankAccounts() async => [
        PersonalBankAccount(id: 'a1', bankName: d('مصرف الراجحي', 'Al Rajhi Bank'), balance: 5200, currency: 'SAR'),
        PersonalBankAccount(id: 'a2', bankName: d('كاش', 'Cash'), balance: 640, currency: 'SAR'),
      ];
  @override
  Future<List<PersonalTransaction>> getTransactions({String? accountId, int month = 0, int year = 0}) async => [
        PersonalTransaction(id: 't1', type: 'income', amount: 8000, category: 'salary', description: d('راتب الشهر', 'Monthly salary'), date: day(6), accountId: 'a1'),
        PersonalTransaction(id: 't2', type: 'expense', amount: 85, category: 'food', description: d('عشاء', 'Dinner'), date: day(1), accountId: 'a2'),
        PersonalTransaction(id: 't3', type: 'expense', amount: 230, category: 'bills', description: d('فاتورة الكهرباء', 'Electricity bill'), date: day(3), accountId: 'a1'),
      ];
  @override
  Future<List<PersonalTransaction>> getBankTransactions(String accountId) async => [for (final t in await getTransactions()) if (t.accountId == accountId) t];
  @override
  Future<List<SavingsGoal>> getSavingsGoals() async => [SavingsGoal(id: 'g1', name: d('سفر العائلة', 'Family trip'), targetAmount: 10000, currentAmount: 3500)];
  @override
  Future<List<PersonalDebt>> getDebts() async => [
        PersonalDebt(id: 'd1', type: 'receivable', personName: d('خالد', 'Khaled'), amount: 1000, paid: 350, dueDate: day(-12)),
        PersonalDebt(id: 'd2', type: 'payable', personName: d('سامي', 'Sami'), amount: 400, dueDate: day(-20)),
      ];
  @override
  Future<List<PersonalDebtPayment>> getDebtPayments(String debtId) async => [];
  @override
  Future<List<ExchangeRate>> getExchangeRates() async => [];
  @override
  Future<List<PersonalBudget>> getAllBudgets() async => [
        PersonalBudget(id: 'b1', name: d('ميزانية الشهر', 'Monthly budget'), totalAmount: 4000, totalSpent: 1250, startDate: day(8), endDate: day(-22), categories: [
          BudgetCategory(id: 'c1', budgetId: 'b1', name: d('طعام', 'Food'), type: 'expense', allocatedAmount: 1500, spentAmount: 600),
        ]),
      ];
  @override
  Future<List<PersonalBudget>> getBudgets(int month, int year) => getAllBudgets();
  @override
  Future<List<RecurringTransaction>> getRecurring() async =>
      [RecurringTransaction(id: 'r1', name: d('إيجار الشقة', 'Flat rent'), type: 'expense', amount: 1800, category: d('سكن', 'Housing'), nextDate: day(-9), bankAccountId: 'a1')];
  @override
  Future<List<RecurringTransaction>> getActiveRecurring() => getRecurring();
  @override
  Future<List<RecurringTransaction>> processDueRecurring({CurrencyEngine? currencyEngine}) async => [];
}

const _shots = String.fromEnvironment('SARA_SHOTS');
const _shotLang = String.fromEnvironment('SARA_LANG', defaultValue: 'ar');
const _shotDevice = String.fromEnvironment('SARA_DEVICE', defaultValue: 'desk');
const _shotOnly = String.fromEnvironment('SARA_ONLY');

/// (id, route, title, title, steps to open what is not a page of its own)
const _phonePages = <(String, String, String, String, List<String>)>[
  ('home', '/dashboard', 'الرئيسية', 'Home', []),
  ('menu', '/dashboard', 'القائمة الجانبية', 'Side menu', ['drawer:']),
  ('sale', '/sales/add', 'فاتورة بيع', 'Sale invoice', []),
  ('sale_customer', '/sales/add', 'اختيار العميل في فاتورة البيع', 'Choosing the customer', ['l:saleCashCustomer']),
  ('pay_kind', '/sales/add', 'اختيار طريقة الدفع', 'Choosing the payment method', ['l:salePaidFull']),
  ('sale_products', '/sales/add', 'اختيار منتجات البيع', 'Choosing the products', ['l:saleAddProducts']),
  ('purchase', '/purchases/add', 'فاتورة شراء', 'Purchase invoice', []),
  ('invoices', '/invoices', 'الفواتير', 'Invoices', []),
  ('invoice_view', '/invoices', 'عرض الفاتورة', 'The invoice', ['has:INV-|INV-']),
  ('invoice_design', '/invoices/design', 'تصميم الفواتير', 'Invoice design', []),
  ('invoice_design_edit', '/invoices/design/edit', 'تعديل قالب الفاتورة', 'Editing the invoice template', []),
  ('returns', '/returns', 'المرتجعات', 'Returns', []),
  ('recon_start', '/reconciliation/bank', 'بدء مطابقة حساب', 'Starting a reconciliation', ['l:reconStartRecon']),
  ('contact', '/dashboard', 'تواصل معنا', 'Contact us', ['drawer:', 'l:contactSupportTitle']),
  ('return_new', '/returns/add?kind=sale_return', 'مرتجع جديد', 'A new return', []),
  ('inventory', '/inventory', 'المخزون', 'Inventory', []),
  ('product_add', '/inventory/product/edit', 'إضافة منتج', 'Add a product', []),
  ('product', '/inventory', 'صفحة المنتج', 'The product page', ['product:']),
  ('inventory_settings', '/inventory/settings', 'إعدادات المخزن', 'Stock settings', []),
  ('categories', '/inventory/categories', 'تصنيفات المنتجات', 'Product categories', []),
  ('falcon', '/inventory/falcon', 'الصقر — تحليل المخزون', 'Falcon — stock analysis', []),
  ('smart_import', '/data-import/smart-import', 'الاستيراد الذكي', 'Smart import', []),
  ('customers', '/customers', 'العملاء', 'Customers', []),
  ('customer', '/customers', 'صفحة العميل', 'The customer page', ['customer:']),
  ('customer_add', '/customers', 'إضافة عميل', 'Add a customer', ['icon:add']),
  ('supplier_add', '/suppliers', 'إضافة مورد', 'Add a supplier', ['icon:add']),
  ('suppliers', '/suppliers', 'الموردين', 'Suppliers', []),
  ('supplier', '/suppliers', 'صفحة المورد', 'The supplier page', ['supplier:']),
  ('debts', '/debts', 'الديون', 'Debts', []),
  ('debts_customers', '/debts/customers', 'ديون العملاء', 'Customers\' debts', []),
  ('debts_customer', '/debts/customers', 'ديون عميل', 'One customer\'s debts', ['customer:']),
  ('debts_individual', '/debts/customers', 'الديون المنفردة للعميل', 'The customer\'s single debts', ['customer:', 'l:debtIndividualRow']),
  ('debts_groups', '/debts/customers', 'مجموعات ديون العميل', 'The customer\'s debt sections', ['customer:', 'l:debtGroupsRow']),
  ('debt_invoice', '/debts/customers', 'تفاصيل الدين', 'Debt details', ['customer:', 'l:debtIndividualRow', 'has:INV-|INV-']),
  ('collect', '/debts/customers', 'تحصيل من العميل', 'Collect from the customer', ['customer:', 'l:debtIndividualRow', 'has:INV-|INV-', 'l:debtCollectCustomer']),
  ('debts_suppliers', '/debts/suppliers', 'ديون الموردين', 'Suppliers\' debts', []),
  ('banks', '/banks', 'البنوك', 'Banks', []),
  ('bank_page', '/banks', 'صفحة البنك', 'The bank page', ['has:الراجحي|Rajhi']),
  ('bank_add', '/banks', 'إضافة بنك', 'Add a bank', ['l:addBank']),
  ('exchange', '/banks', 'المصارفة بين الحسابات', 'Move between accounts', ['l:muzarfa']),
  ('income_expense', '/business/income-expense', 'المصروف/المدخول', 'Income and expenses', []),
  ('income_add', '/business/income-expense', 'إضافة دخل', 'Add income', ['l:bizAddIncome']),
  ('expense_add', '/business/income-expense', 'سحب مصروف', 'Record an expense', ['l:bizWithdrawExpense']),
  ('transactions', '/business/transactions', 'المعاملات', 'Transactions', []),
  ('reconciliation', '/reconciliation', 'المطابقة', 'Reconciliation', []),
  ('recon_bank', '/reconciliation/bank', 'مطابقة البنوك والكاش', 'Reconciling banks and cash', []),
  ('recon_inventory', '/reconciliation/inventory', 'مطابقة المخزون', 'Reconciling the stock', []),
  ('recon_archive', '/reconciliation/archive', 'المطابقات السابقة', 'Earlier reconciliations', []),
  ('reports', '/reports', 'التقارير', 'Reports', []),
  ('report_sales', '/reports/view?kind=sales', 'تقرير المبيعات والمشتريات', 'Sales and purchases report', []),
  ('report_money', '/reports/view?kind=money', 'تقرير حركة الأموال', 'Money report', []),
  ('report_inventory', '/reports/view?kind=inventory', 'تقرير المخزون', 'Stock report', []),
  ('report_debts', '/reports/view?kind=debts', 'تقرير الديون', 'Debts report', []),
  ('employees', '/employees', 'الموظفون', 'Employees', []),
  ('employee_add', '/employees/add', 'إضافة موظف', 'Add an employee', []),
  ('branches', '/branches', 'إدارة الفروع', 'Branches', []),
  ('branch_transfers', '/branches/transfers', 'التحويل بين الفروع', 'Transfers between branches', []),
  ('backup', '/business/backup', 'النسخ الاحتياطي', 'Backup', []),
  ('settings', '/business/profile', 'الملف الشخصي', 'Profile', []),
  ('settings_prefs', '/business/profile', 'الملف الشخصي — التفضيلات', 'Profile — preferences', ['key:profile-fold-preferences']),
  ('settings_security', '/business/profile', 'الملف الشخصي — الأمان والخصوصية', 'Profile — security and privacy', ['key:profile-fold-security']),
  ('settings_backup', '/business/profile', 'الملف الشخصي — النسخ الاحتياطي', 'Profile — backup', ['key:profile-fold-backup']),
  ('customize', '/business/workspace', 'تخصيص قسم الأعمال', 'Customise Business', []),
  ('sessions', '/sessions', 'الأجهزة المسجلة', 'Signed-in devices', []),
  ('change_phone', '/security/change-phone', 'تغيير رقم الهاتف', 'Change the phone number', []),
  ('notifications', '/notifications', 'الإشعارات', 'Notifications', []),
  ('suggestions', '/suggestions', 'اقتراحات والتطوير', 'Suggestions', []),
];
const _personalPages = <(String, String, String, String, List<String>)>[
  ('p_home', '/personal', 'الرئيسية', 'Home', []),
  ('p_menu', '/personal', 'القائمة الجانبية', 'Side menu', ['drawer:']),
  ('p_income', '/personal', 'إضافة دخل', 'Add income', ['l:homeServiceAddIncome']),
  ('p_expense', '/personal', 'سحب مصروف', 'Record an expense', ['l:homeServiceAddExpense']),
  ('p_transactions', '/personal/transactions', 'المعاملات', 'Transactions', []),
  ('p_recurring', '/personal/transactions?tab=recurring', 'المعاملات المتكررة', 'Recurring entries', []),
  ('p_recurring_add', '/personal/recurring/add', 'معاملة متكررة جديدة', 'A new recurring entry', []),
  ('p_banks', '/personal/banks', 'البنوك', 'Banks', []),
  ('p_bank_add', '/personal/banks', 'إضافة بنك', 'Add a bank', ['l:addBank']),
  ('p_exchange', '/personal/banks?transfer=1', 'المصارفة بين الحسابات', 'Move between accounts', []),
  ('p_debts', '/personal/debts', 'الديون', 'Debts', []),
  ('p_debt_add', '/personal/debts', 'إضافة دين جديد', 'Add a debt', ['l:addNewDebt']),
  ('p_goals', '/personal/savings', 'الأهداف', 'Goals', []),
  ('p_goal_add', '/personal/savings', 'هدف ادخار جديد', 'A new saving goal', ['l:newSavingsGoal']),
  ('p_goal', '/personal/savings-detail/g1', 'تفاصيل الهدف', 'The goal', []),
  ('p_budget', '/personal/budget', 'الميزانية', 'Budget', []),
  ('p_budget_new', '/personal/budget/add', 'إنشاء ميزانية جديدة', 'Create a budget', []),
  ('p_reports', '/personal/reports', 'التقارير', 'Reports', []),
  ('p_report', '/personal/reports/view?kind=overview', 'التقرير الشامل', 'The full report', []),
  ('p_merchants', '/personal/merchant-accounts', 'حساباتي مع التجار', 'My accounts with merchants', []),
  ('p_receipts', '/personal/receipt-design', 'تخصيص التقارير والفواتير', 'Reports and receipts design', []),
  ('p_backup', '/personal/backup', 'النسخ الاحتياطي', 'Backup', []),
  ('p_settings', '/profile', 'الملف الشخصي', 'Profile', []),
  ('p_settings_prefs', '/profile', 'الملف الشخصي — التفضيلات', 'Profile — preferences', ['key:profile-fold-preferences']),
  ('p_settings_security', '/profile', 'الملف الشخصي — الأمان والخصوصية', 'Profile — security and privacy', ['key:profile-fold-security']),
  ('p_settings_backup', '/profile', 'الملف الشخصي — النسخ الاحتياطي', 'Profile — backup', ['key:profile-fold-backup']),
];
const _deskPages = [
  ('home', RouteNames.dashboard, 'الرئيسية', 'Home'),
  ('sale', RouteNames.salesAdd, 'فاتورة بيع', 'Sale invoice'),
  ('purchase', RouteNames.purchasesAdd, 'فاتورة شراء', 'Purchase invoice'),
  ('returns', RouteNames.returns, 'المرتجعات', 'Returns'),
  ('inventory', RouteNames.inventory, 'المخزون', 'Inventory'),
  ('product_add', RouteNames.inventoryProductEdit, 'إضافة منتج', 'Add a product'),
  ('customers', RouteNames.customers, 'العملاء', 'Customers'),
  ('suppliers', RouteNames.suppliers, 'الموردين', 'Suppliers'),
  ('debts', RouteNames.debts, 'الديون', 'Debts'),
  ('banks', RouteNames.banks, 'البنوك', 'Banks'),
  ('income_expense', RouteNames.businessIncomeExpense, 'المصروف/المدخول', 'Income and expenses'),
  ('reconciliation', '/reconciliation', 'المطابقة', 'Reconciliation'),
  ('invoices', RouteNames.invoices, 'الفواتير', 'Invoices'),
  ('reports', RouteNames.reports, 'التقارير', 'Reports'),
  ('employees', RouteNames.employees, 'الموظفون', 'Employees'),
  ('employee_add', RouteNames.employeesAdd, 'إضافة موظف', 'Add an employee'),
  ('branches', '/branches', 'إدارة الفروع', 'Branches'),
  ('backup', '/business/backup', 'النسخ الاحتياطي', 'Backup'),
  ('settings', RouteNames.businessProfile, 'الملف الشخصي — التفضيلات', 'Profile — preferences'),
  ('customize', '/business/workspace', 'تخصيص قسم الأعمال', 'Customise Business'),
  ('shortcuts', RouteNames.desktopShortcuts, 'اختصارات لوحة المفاتيح', 'Keyboard shortcuts'),
];
