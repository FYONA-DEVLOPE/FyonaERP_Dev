import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/localization/app_localizations.dart';
import 'package:fyona_flutter/core/router/shell_keys.dart';
import 'package:fyona_flutter/features/printing/data/print_engine.dart';
import 'package:fyona_flutter/features/printing/data/print_service.dart';
import 'package:fyona_flutter/features/printing/data/printer_discovery.dart';
import 'package:fyona_flutter/features/printing/data/printer_store.dart';
import 'package:fyona_flutter/features/printing/domain/printer_models.dart';
import 'package:fyona_flutter/features/printing/presentation/direct_print.dart';
import 'package:fyona_flutter/features/printing/presentation/pages/print_page.dart';
import 'package:fyona_flutter/features/printing/presentation/providers/printing_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_printers.dart';

// Owner 24-12-2026: «الإعدادات الافتراضية» in the print centre; the print
// button of the «invoice issued» window prints at once with them.

Future<List<RasterPage>> _raster(Uint8List pdf, double dpi) async {
  const w = 576, h = 120;
  final rgba = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
  return [(rgba: rgba, width: w, height: h)];
}

class _QuietDiscovery extends PrinterDiscovery {
  _QuietDiscovery() : super(sweep: false);
  @override
  Stream<PrinterDevice> discover() => const Stream.empty();
}

const _invoice = <String, dynamic>{
  'id': 'inv-1', 'invoice_number': 'S-0001', 'invoice_type': 'sale', 'customer_name': 'عميل', 'currency': 'SAR', 'total': 10,
  'items': [{'description': 'منتج', 'quantity': 1, 'unit_price': 10, 'total': 10}],
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const a = PrinterDevice(id: 'net:10.0.0.5:9100', name: 'Counter', kind: PrinterKind.network, address: '10.0.0.5', port: 9100);
  const b = PrinterDevice(id: 'net:10.0.0.6:9100', name: 'Office', kind: PrinterKind.network, address: '10.0.0.6', port: 9100);

  test('never set: the defaults are the last print and follow it; direct printing is on', () async {
    final store = PrinterStore(scope: () => 'org/b1');
    var d = await store.defaults();
    expect(d.direct, isTrue);
    expect(d.byUser, isFalse);
    expect(d.ready, isFalse, reason: 'no printer was ever chosen: the centre opens');
    await store.save(const PrintPrefs(printer: a, paper: PrintPaper.thermal58, copies: 2));
    d = await store.defaults();
    expect((d.prefs.printer?.id, d.prefs.paper, d.prefs.copies, d.ready), (a.id, PrintPaper.thermal58, 2, true));
    await store.save(const PrintPrefs(printer: b, paper: PrintPaper.a4, color: false));
    d = await store.defaults();
    expect((d.prefs.printer?.id, d.prefs.paper, d.prefs.color), (b.id, PrintPaper.a4, false));
  });

  test('set by the user: they stay whatever is printed later, until he changes them', () async {
    final store = PrinterStore(scope: () => 'org/b1');
    await store.saveDefaults(const PrintDefaults(byUser: true, prefs: PrintPrefs(printer: a, paper: PrintPaper.thermal80, copies: 3)));
    await store.save(const PrintPrefs(printer: b, paper: PrintPaper.a4));
    var d = await store.defaults();
    expect((d.byUser, d.prefs.printer?.id, d.prefs.paper, d.prefs.copies), (true, a.id, PrintPaper.thermal80, 3));
    // turned off by himself: the centre opens every time, the settings stay
    await store.saveDefaults(PrintDefaults(prefs: d.prefs, direct: false, byUser: true));
    d = await store.defaults();
    expect((d.direct, d.ready, d.prefs.printer?.id), (false, false, a.id));
    // back to following the last print, the switch kept
    await store.saveDefaults(const PrintDefaults(direct: false));
    d = await store.defaults();
    expect((d.byUser, d.direct, d.prefs.printer?.id), (false, false, b.id));
    // another branch has its own
    expect((await PrinterStore(scope: () => 'org/b2').defaults()).direct, isTrue);
  });

  testWidgets('the «invoice issued» print button prints at once on the default printer, without the print centre', (tester) async {
    late FakeEscPosPrinter printer;
    await tester.runAsync(() async {
      await AppLocalizations.preload('ar');
      printer = await FakeEscPosPrinter.start();
    });
    final device = PrinterDevice(id: 'net:127.0.0.1:${printer.port}', name: 'Counter printer', kind: PrinterKind.network, address: '127.0.0.1', port: printer.port);
    final store = PrinterStore(scope: () => 'org/b1');
    await tester.runAsync(() => store.save(PrintPrefs(printer: device)));
    final service = PrintService(store: store, engine: PrintEngine(raster: _raster, confirmTimeout: const Duration(seconds: 2)), discovery: _QuietDiscovery.new);
    var opened = false;
    await tester.pumpWidget(ProviderScope(
      overrides: [printServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        navigatorKey: rootNavigatorKey,
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () async {
                final d = await DirectPrint.ready(ref);
                if (d == null) {
                  opened = true;
                  return;
                }
                if (context.mounted) DirectPrint.start(context, d, invoice: _invoice, isPurchase: false, localPresets: const {});
              },
              child: const Text('print'),
            ),
          ),
        ),
      ),
    ));
    for (var i = 0; i < 20 && find.text('print').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.text('print'));
    for (var i = 0; i < 60 && find.textContaining('تمت الطباعة').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(opened, isFalse);
    expect(printer.bytes.length, greaterThan(500), reason: 'the receipt reached the printer');
    expect(find.textContaining('تمت الطباعة'), findsOneWidget);
    expect(find.byType(InvoicePrintPage), findsNothing);

    // direct printing turned off by the user: nothing is printed, the centre is to open
    await tester.runAsync(() async => store.saveDefaults(PrintDefaults(prefs: (await store.defaults()).prefs, direct: false)));
    final before = printer.bytes.length;
    await tester.tap(find.text('print'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(opened, isTrue);
    expect(printer.bytes.length, before);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the print centre has «الإعدادات الافتراضية»: save the current settings, switch direct printing', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => AppLocalizations.preload('ar'));
    final store = PrinterStore(scope: () => 'org/b1');
    await tester.runAsync(() => store.save(const PrintPrefs(printer: a, paper: PrintPaper.thermal58, copies: 2)));
    final service = PrintService(store: store, engine: PrintEngine(raster: _raster), discovery: _QuietDiscovery.new);
    await tester.pumpWidget(ProviderScope(
      overrides: [printServiceProvider.overrideWithValue(service)],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const InvoicePrintPage(invoice: _invoice, isPurchase: false, localPresets: {}),
      ),
    ));
    for (var i = 0; i < 20 && find.byKey(const Key('print_now')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(find.byKey(const Key('print_defaults')));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('إعدادات آخر طباعة'), findsOneWidget);
    expect(find.text('حراري 58مم'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('print_defaults_save')));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    var d = (await tester.runAsync(store.defaults))!;
    expect((d.byUser, d.prefs.printer?.id, d.prefs.paper, d.prefs.copies, d.direct), (true, a.id, PrintPaper.thermal58, 2, true));
    expect(find.textContaining('إعداداتك التي حفظتها'), findsOneWidget);
    await tester.tap(find.byKey(const Key('print_direct')));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    d = (await tester.runAsync(store.defaults))!;
    expect((d.direct, d.byUser), (false, true));
  });
}
