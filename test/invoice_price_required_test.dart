// Owner 23-12: an invoice line with an EMPTY price stops the invoice with
// «يجب إدخال سعر المنتجات» and the empty field comes to the middle of the
// screen with the cursor in it; a typed 0 is a real price and is saved.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/core_business/presentation/widgets/invoice_line_widgets.dart';
import 'package:fyona_flutter/features/purchases/presentation/providers/purchase_providers.dart';
import 'package:fyona_flutter/features/sales/presentation/providers/sale_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty price is refused, a zero price is not', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    for (final draft in [c.read(saleDraftProvider.notifier), c.read(purchaseDraftProvider.notifier)]) {
      final dynamic n = draft;
      n.addItem(const SaleItem(description: 'هدية', unitPrice: 0));
      expect(n.validateForIssue(), isNot('invoiceErrNeedPrice'));
      n.updateItem(0, const SaleItem(description: 'هدية', unitPrice: 0, priceBlank: true));
      expect(n.validateForIssue(), 'invoiceErrNeedPrice');
      // Typing any number — 0 included — clears the mark.
      n.updateItem(0, const SaleItem(description: 'هدية', priceBlank: true).copyWith(unitPrice: 0));
      expect(n.validateForIssue(), isNot('invoiceErrNeedPrice'));
    }
  });

  test('the warning is worded as the owner asked', () {
    final ar = jsonDecode(File('assets/l10n/app_ar.arb').readAsStringSync()) as Map;
    final en = jsonDecode(File('assets/l10n/app_en.arb').readAsStringSync()) as Map;
    expect(ar['invoiceErrNeedPrice'], 'يجب إدخال سعر المنتجات');
    expect('${en['invoiceErrNeedPrice']}', isNotEmpty);
  });

  testWidgets('the empty price field comes to the middle, framed, with the cursor', (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var blank = 0;
    double? typed;
    late WidgetRef ref;
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(builder: (context, r, _) {
            ref = r;
            return SingleChildScrollView(
              child: Column(children: [
                const SizedBox(height: 1500),
                PriceAttention(
                  index: 3,
                  child: SizedBox(
                    width: 200,
                    child: AutoNumField(label: 'السعر', value: 0, blank: true, onBlank: () => blank++, onChanged: (v) => typed = v),
                  ),
                ),
                const SizedBox(height: 1500),
              ]),
            );
          }),
        ),
      ),
    ));
    final field = find.byType(TextFormField);
    expect(t.widget<TextFormField>(field).controller!.text, '');
    expect(t.getRect(field).top, greaterThan(800));        // far below the screen
    askForInvoicePrice(ref, 1);                              // another line: nothing moves
    await t.pumpAndSettle(const Duration(milliseconds: 50), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    expect(t.getRect(field).top, greaterThan(800));
    askForInvoicePrice(ref, 3);
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    final r = t.getRect(field);
    expect((r.center.dy - 400).abs(), lessThan(40));        // the middle of the screen
    expect(t.testTextInput.hasAnyClients, isTrue);          // the cursor is in it
    final frame = t.widget<AnimatedContainer>(find.byKey(const ValueKey('price-attention-3')));
    expect((frame.decoration as BoxDecoration).border, isNotNull);
    await t.enterText(field, '0');
    expect(typed, 0);
    await t.enterText(field, '');
    expect(blank, 1);
    await t.pump(const Duration(seconds: 5));               // the frame goes by itself
    expect((t.widget<AnimatedContainer>(find.byKey(const ValueKey('price-attention-3'))).decoration as BoxDecoration).border, isNull);
  });
}
