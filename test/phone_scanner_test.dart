// Owner 21-12: a barcode scanner paired with a phone (Bluetooth or cable)
// is read at once on every screen that takes scans, with nothing to press —
// the same engine as the computer. The camera button stays.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_barcode.dart';

int _t = 0;

/// The next key comes [ms] after the one before.
void _after(int ms) => _t += ms;

Future<void> _type(WidgetTester tester, String text, {int every = 12, bool enter = true}) async {
  for (final ch in text.split('')) {
    _after(every);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA, character: ch);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
  }
  if (enter) {
    _after(every);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  }
}

void main() {
  final scans = <String>[];
  final field = TextEditingController();
  var submitted = 0;

  Widget screen({bool withField = false}) => MaterialApp(
        home: DeskScanTarget(
          onScan: scans.add,
          child: Scaffold(
            body: withField
                ? TextField(key: const Key('search'), controller: field, autofocus: true, onSubmitted: (_) => submitted++)
                : const Text('inventory'),
          ),
        ),
      );

  setUp(() {
    scans.clear();
    field.clear();
    submitted = 0;
    _t = 1000;
    DeskBarcode.resetAll();
    DeskBarcode.debugPhone = true;
    DeskBarcode.keyMs = () => _t;
    addTearDown(() {
      DeskBarcode.debugPhone = null;
      DeskBarcode.keyMs = DeskBarcode.realMs;
      DeskBarcode.resetAll();
    });
  });

  test('scanners are read on phones and on the computer', () {
    expect(DeskBarcode.enabled, isTrue);
    expect(DeskBarcode.onPhone, isTrue);
    // the camera button is hidden on the computer only
    expect(deskHidesCameraScan, isFalse);
  });

  testWidgets('a label from a paired scanner reaches the screen at once, no button', (tester) async {
    await tester.pumpWidget(screen());
    await _type(tester, '6281000123456');
    await tester.pump(const Duration(milliseconds: 100));
    expect(scans, ['6281000123456']);
  });

  testWidgets('Bluetooth packets up to 100 ms apart are still one label', (tester) async {
    await tester.pumpWidget(screen());
    await _type(tester, 'INV-2026-000123', every: 95);
    await tester.pump(const Duration(milliseconds: 100));
    expect(scans, ['INV-2026-000123']);
  });

  testWidgets('with a search field open the label is a scan, not typed text, and Enter is not the field\'s', (tester) async {
    await tester.pumpWidget(screen(withField: true));
    await tester.pump(const Duration(milliseconds: 100));
    field.text = 'حليب';
    // what the key events also typed into the field
    field.text = 'حليب6281000123456';
    await _type(tester, '6281000123456');
    await tester.pump(const Duration(milliseconds: 100));
    expect(scans, ['6281000123456']);
    expect(field.text, 'حليب');
    expect(submitted, 0);
  });

  testWidgets('a person typing on a keyboard is never taken for a scanner', (tester) async {
    await tester.pumpWidget(screen(withField: true));
    await tester.pump(const Duration(milliseconds: 100));
    await _type(tester, '12345678', every: 180);
    await tester.pump(const Duration(seconds: 1));
    expect(scans, isEmpty);
  });

  testWidgets('a scanner that sends no Enter: the pause ends its label', (tester) async {
    await tester.pumpWidget(screen());
    await _type(tester, '6281000123456', enter: false);
    expect(scans, isEmpty);
    await tester.pump(const Duration(milliseconds: 400));
    expect(scans, ['6281000123456']);
    // …but a short or slower run without Enter is left alone
    _after(3000);
    await _type(tester, '12345', enter: false);
    await tester.pump(const Duration(milliseconds: 400));
    _after(3000);
    await _type(tester, '1234567890', every: 80, enter: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(scans, ['6281000123456']);
  });

  testWidgets('a fast series of scans: every one counts, in order', (tester) async {
    await tester.pumpWidget(screen());
    for (var i = 0; i < 25; i++) {
      _after(300);
      await _type(tester, i.isEven ? '6281000123456' : '96385074');
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(scans.length, 25);
    expect(scans.where((s) => s == '96385074').length, 12);
  });

  testWidgets('GS1 label: the item number is looked up, batch and expiry kept', (tester) async {
    DeskScan? got;
    await tester.pumpWidget(MaterialApp(home: DeskScanTarget(onLabel: (s) => got = s, child: const Scaffold())));
    await _type(tester, '(01)06281000123454(17)271231(10)AB1');
    await tester.pump(const Duration(milliseconds: 100));
    expect(got!.code, '6281000123454');
    expect(got!.gs1!.lot, 'AB1');
    expect(got!.gs1!.expiry, DateTime(2027, 12, 31));
  });

  testWidgets('only the screen on top takes the scan', (tester) async {
    final below = <String>[], above = <String>[];
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: DeskScanTarget(onScan: below.add, child: const Scaffold())));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => DeskScanTarget(onScan: above.add, child: const Scaffold())));
    await tester.pumpAndSettle();
    await _type(tester, '6281000123456');
    await tester.pump(const Duration(milliseconds: 100));
    expect(below, isEmpty);
    expect(above, ['6281000123456']);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    _after(500);
    await _type(tester, '96385074');
    await tester.pump(const Duration(milliseconds: 100));
    expect(below, ['96385074']);
  });
}
