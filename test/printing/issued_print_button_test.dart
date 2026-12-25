import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desktop_edition.dart';
import 'package:fyona_flutter/core/desktop/desktop_shortcuts.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/router/route_names.dart';
import 'package:fyona_flutter/core/router/shell_keys.dart';
import 'package:fyona_flutter/features/core_business/data/local_directory/directory_pilot.dart';
import 'package:fyona_flutter/features/printing/data/print_engine.dart';
import 'package:fyona_flutter/features/printing/data/print_service.dart';
import 'package:fyona_flutter/features/printing/data/printer_discovery.dart';
import 'package:fyona_flutter/features/printing/data/printer_store.dart';
import 'package:fyona_flutter/features/printing/domain/printer_models.dart';
import 'package:fyona_flutter/features/printing/presentation/issued_print_button.dart';
import 'package:fyona_flutter/features/printing/presentation/pages/print_page.dart';
import 'package:fyona_flutter/features/printing/presentation/providers/printing_providers.dart';
import 'package:fyona_flutter/features/purchases/presentation/pages/purchase_success_dialog.dart';
import 'package:fyona_flutter/features/returns/data/returns_api.dart';
import 'package:fyona_flutter/features/returns/presentation/pages/return_success_dialog.dart';
import 'package:fyona_flutter/features/returns/presentation/providers/returns_providers.dart';
import 'package:fyona_flutter/features/sales/presentation/pages/sale_success_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_printers.dart';

// Owner 25-12b: «طباعة» right under «بيع / شراء / مرتجع جديد» prints with the
// saved settings: it pales and turns while printing, the window stays, a new
// invoice or ✕ can be pressed meanwhile; on a computer one key does the same.

/// Rendering waits here, so the test sees the button while it prints.
Completer<void> _gate = Completer<void>();
int _jobs = 0;

Future<List<RasterPage>> _raster(Uint8List pdf, double dpi) async {
  _jobs++;
  await _gate.future;
  const w = 576, h = 120;
  return [(rgba: Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255), width: w, height: h)];
}

class _QuietDiscovery extends PrinterDiscovery {
  _QuietDiscovery() : super(sweep: false);
  @override
  Stream<PrinterDevice> discover() => const Stream.empty();
}

class _Returns extends Fake implements ReturnsApi {
  @override
  Future<Map<String, dynamic>> detail(String kind, String id) async =>
      {'kind': kind, 'return_number': 'RTN-7', 'party': 'عميل', 'currency': 'SAR', 'total': 10, 'items': [{'description': 'منتج', 'quantity': 1, 'unit_price': 10, 'total': 10}]};
}

const _invoice = <String, dynamic>{
  'id': 'inv-1', 'invoice_number': 'S-0001', 'invoice_type': 'sale', 'customer_name': 'عميل', 'currency': 'SAR', 'total': 10,
  'items': [{'description': 'منتج', 'quantity': 1, 'unit_price': 10, 'total': 10}],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeEscPosPrinter printer;
  String? closedWith;

  // On Windows the computer edition plays its own sounds; a test has no
  // sound player, and its missing event channel would fail the test.
  setUp(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockStreamHandler(
      const EventChannel('xyz.luan/audioplayers.global/events'), MockStreamHandler.inline(onListen: (_, _) {})));

  Future<void> wait(WidgetTester t, bool Function() until, {int tries = 80}) async {
    for (var i = 0; i < tries && !until(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  Future<void> start(WidgetTester t, Widget dialog, {bool saved = true, bool wide = false}) async {
    _gate = Completer<void>();
    _jobs = 0;
    closedWith = null;
    IssuedInvoice.last = null;
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = wide ? const Size(1366, 768) : const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = PrinterStore(scope: () => 'org/b1');
    await t.runAsync(() async {
      await AppLocalizations.preload('ar');
      printer = await FakeEscPosPrinter.start();
      if (saved) {
        await store.save(PrintPrefs(printer: PrinterDevice(id: 'net:127.0.0.1:${printer.port}', name: 'Counter', kind: PrinterKind.network, address: '127.0.0.1', port: printer.port)));
      }
    });
    final service = PrintService(store: store, engine: PrintEngine(raster: _raster, confirmTimeout: const Duration(seconds: 2)), discovery: _QuietDiscovery.new);
    final router = GoRouter(navigatorKey: rootNavigatorKey, initialLocation: '/start', routes: [
      GoRoute(
        path: '/start',
        builder: (_, _) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Column(children: [
              TextButton(onPressed: () async => closedWith = await showDialog<String>(context: context, builder: (_) => dialog), child: const Text('issue')),
              TextButton(onPressed: () => IssuedInvoice.printLast(context, ref), child: const Text('key')),
            ]),
          ),
        ),
      ),
      GoRoute(path: RouteNames.dashboard, builder: (_, _) => const Scaffold(body: Text('HOME'))),
      GoRoute(path: RouteNames.returns, builder: (_, _) => const Scaffold(body: Text('RETURNS'))),
    ]);
    addTearDown(router.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        printServiceProvider.overrideWithValue(service),
        businessLocalLedgerScopeProvider.overrideWithValue(null),
        returnsApiProvider.overrideWithValue(_Returns()),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    ));
    await wait(t, () => find.text('issue').evaluate().isNotEmpty);
    await t.tap(find.text('issue'));
    await wait(t, () => find.byKey(const Key('issued-print')).evaluate().isNotEmpty);
    await t.pump(const Duration(milliseconds: 600));
    expect(t.takeException(), isNull);
  }

  Future<void> finish(WidgetTester t) async {
    // let the success mark, the snack bars and the sockets end
    await wait(t, () => false, tries: 8);
    await t.pump(const Duration(seconds: 6));
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 1));
  }

  final button = find.byKey(const Key('issued-print'));
  for (final (name, dialog, fresh) in [
    ('sale', const SaleSuccessDialog(invoice: _invoice), 'بيع جديد'),
    ('purchase', const PurchaseSuccessDialog(invoice: _invoice), 'شراء جديد'),
    ('return', const ReturnSuccessDialog(result: {'return': {'id': 'r1', 'return_number': 'RTN-7', 'kind': 'sale_return'}}, isSale: true), 'مرتجع جديد'),
  ]) {
    testWidgets('$name: prints from the window itself; the window stays; «new» works while it prints', (t) async {
      await start(t, dialog);
      // right under «new», before «more», the full width
      final a = t.getRect(find.ancestor(of: find.text(fresh), matching: find.byWidgetPredicate((w) => w is FilledButton)).first), b = t.getRect(button);
      expect(b.top, greaterThan(a.bottom));
      expect(b.top - a.bottom, lessThan(20));
      expect(b.width, closeTo(a.width, 1));
      await t.tap(button);
      await wait(t, () => _jobs == 1);
      expect(find.byKey(const Key('issued-printing')), findsOneWidget);
      expect(t.widget<AnimatedOpacity>(find.ancestor(of: button, matching: find.byType(AnimatedOpacity)).first).opacity, lessThan(1));
      expect(find.text(fresh), findsOneWidget, reason: 'the window stays');
      expect(find.text('HOME'), findsNothing);
      await t.tap(button, warnIfMissed: false); // pressed again while printing: one job only
      await t.pump();
      await t.tap(find.text(fresh));
      await wait(t, () => button.evaluate().isEmpty);
      expect(button, findsNothing);
      if (name != 'return') expect(closedWith, 'new');
      _gate.complete();
      await wait(t, () => printer.bytes.length > 500);
      expect(printer.bytes.length, greaterThan(500), reason: 'it goes on after the window is closed');
      expect(_jobs, 1);
      expect(t.takeException(), isNull);
      await finish(t);
    });
  }

  testWidgets('it ends: the button is back with a tick; ✕ goes home; no printer yet opens the print centre', (t) async {
    await start(t, const SaleSuccessDialog(invoice: _invoice));
    await t.tap(button);
    _gate.complete();
    await wait(t, () => find.byIcon(Icons.check_circle_rounded).evaluate().isNotEmpty, tries: 160);
    expect(find.descendant(of: button, matching: find.byIcon(Icons.check_circle_rounded)), findsOneWidget);
    await t.tap(find.byIcon(Icons.close_rounded));
    await wait(t, () => find.text('HOME').evaluate().isNotEmpty);
    expect(find.text('HOME'), findsOneWidget);
    await finish(t);

    await start(t, const SaleSuccessDialog(invoice: _invoice), saved: false);
    await t.tap(button);
    await wait(t, () => find.byType(InvoicePrintPage).evaluate().isNotEmpty);
    expect(find.byType(InvoicePrintPage), findsOneWidget);
    await finish(t);
  });

  testWidgets('computer: F9 prints from the window, and the last invoice after it is closed', (t) async {
    DesktopEdition.debugOverride = true;
    try {
      expect(kDesktopDefaultShortcuts.values.toSet().length, DesktopAction.values.length, reason: 'no two actions on one key');
      await start(t, const SaleSuccessDialog(invoice: _invoice), wide: true);
      expect(find.textContaining('F9'), findsOneWidget);
      _gate.complete();
      await t.sendKeyEvent(LogicalKeyboardKey.f9);
      await wait(t, () => _jobs == 1);
      expect(_jobs, 1);
      await wait(t, () => find.byIcon(Icons.check_circle_rounded).evaluate().isNotEmpty, tries: 160);
      await t.tap(find.text('بيع جديد'));
      await wait(t, () => button.evaluate().isEmpty);
      await t.tap(find.text('key'));
      await wait(t, () => _jobs == 2);
      expect(_jobs, 2);
      await wait(t, () => find.textContaining('تمت الطباعة').evaluate().isNotEmpty, tries: 160);
      // Its own line goes first, however slow the computer is.
      for (var i = 0; i < 20 && find.textContaining('تمت الطباعة').evaluate().isNotEmpty; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(find.textContaining('تمت الطباعة'), findsNothing);
      IssuedInvoice.last = null;
      await t.tap(find.text('key'));
      await wait(t, () => find.text('لا توجد فاتورة صدرت الآن لطباعتها.').evaluate().isNotEmpty);
      expect(find.text('لا توجد فاتورة صدرت الآن لطباعتها.'), findsOneWidget);
      expect(_jobs, 2);
      await finish(t);
    } finally {
      DesktopEdition.debugOverride = null;
    }
  });
}
