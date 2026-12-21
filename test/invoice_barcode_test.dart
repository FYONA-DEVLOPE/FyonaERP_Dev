// Owner 21-12: the invoice prints a barcode (Code 128, digits only) in place
// of the QR — most scanners read no QR. A scan finds the invoice from the
// camera and from a paired scanner alike; invoices printed earlier with a QR
// are still found.
import 'dart:io';

import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/core/desktop/desk_scan.dart';
import 'package:fyona_flutter/core/utils/document_number.dart';
import 'package:fyona_flutter/features/invoices/data/invoice_design_models.dart';
import 'package:fyona_flutter/features/invoices/presentation/pdf/invoice_pdf.dart';
import 'package:fyona_flutter/features/invoices/presentation/widgets/invoice_preview_card.dart';
import 'package:fyona_flutter/features/invoices/presentation/widgets/invoice_qr_scan.dart';

const full = 'INV-20261203-4DAF502718C45245BA5728D264E50019';
const other = 'INV-20261203-4DAF5027FFC45245BA5728D264E50019'; // same first 8
const transfer = '5243e4c5-5733-4fae-b9f9-4261d37042c4';

Map<String, dynamic> _invoice() => {
      'invoice_number': full,
      'invoice_type': 'sale',
      'customer_name': 'عميل تجريبي',
      'invoice_date': '2026/12/21',
      'branch_name': 'الفرع الرئيسي',
      'currency': 'YER_NEW',
      'subtotal': 1500.0,
      'total': 1500.0,
      'paid_amount': 1500.0,
      'balance': 0,
      'items': [
        {'description': 'حليب', 'quantity': 3, 'unit_name': 'قطعة', 'unit_price': 500.0, 'discount': 0, 'total': 1500.0},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the barcode is fourteen digits and leads back to its invoice', () {
    final code = documentBarcode(full);
    expect(RegExp(r'^1\d{13}$').hasMatch(code), isTrue, reason: code);
    // digits only: Code 128 writes them two to a symbol — short bars, any scanner
    expect(Barcode.code128().make(code, width: 112, height: 30).whereType<BarcodeBar>().isNotEmpty, isTrue);
    expect(documentFromBarcode(code), '4DAF502718');
    expect(full.contains(documentFromBarcode(code)), isTrue, reason: 'every search by «contains» finds it');
    // what a scanner sends is cleaned the same way as a product label
    final scanned = invoiceNumberFromQr(DeskScan.parse('$code\r').code);
    expect(sameInvoiceNumber(full, scanned), isTrue);
    expect(sameInvoiceNumber(other, scanned), isFalse, reason: 'ten characters tell them apart');
    expect(sameInvoiceNumber('INV-20261203-00000000000000000000000000000001', invoiceNumberFromQr(documentBarcode('INV-20261203-00000000000000000000000000000001'))), isTrue);
  });

  test('transfers, server numbers and old QR prints', () {
    final t = documentBarcode(transfer);
    expect(RegExp(r'^2\d{13}$').hasMatch(t), isTrue);
    expect(invoiceNumberFromQr(t), '5243E4C5');
    expect(sameInvoiceNumber(transfer, invoiceNumberFromQr(t)), isTrue);
    // a number that is not a device document prints as it is
    expect(documentBarcode('INV-000123'), 'INV-000123');
    expect(invoiceNumberFromQr('INV-000123'), 'INV-000123');
    // an invoice printed before, with its QR
    expect(invoiceNumberFromQr(' $full '), full);
    expect(sameInvoiceNumber(full, full), isTrue);
    expect(sameInvoiceNumber(full, 'INV-4DAF5027'), isTrue);
    // a product's EAN-13 or a typed number is never taken for an invoice barcode
    expect(invoiceNumberFromQr('6281000123456'), '6281000123456');
    expect(invoiceNumberFromQr('15'), '15');
    expect(sameInvoiceNumber(full, '4DAF50'), isFalse);
  });

  test('every template prints the barcode, none prints a QR', () async {
    final out = Platform.environment['INV_SHOTS'];
    for (final (template, sheet) in [('paper', false), ('thermal', false), ('thermal58', false)]) {
      final design = InvoiceDesignPreset.defaults(template);
      expect(design.showQR, isTrue, reason: template);
      final bytes = await buildInvoicePdf(_invoice(), design, templateId: template, isPurchase: false, onSheet: sheet);
      expect(bytes.length, greaterThan(1000));
      if (out != null) File('$out/invoice-$template.pdf').writeAsBytesSync(bytes);
    }
  });

  testWidgets('the on-screen preview shows the same barcode', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: InvoicePreviewCard(invoice: _invoice(), design: InvoiceDesignPreset.defaults('paper'), isPurchase: false),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('invoice-barcode')), findsOneWidget);
    final painter = tester.widget<CustomPaint>(find.descendant(of: find.byKey(const Key('invoice-barcode')), matching: find.byType(CustomPaint))).painter! as InvoiceBarcodePainter;
    expect(painter.data, documentBarcode(full));
  });
}
