// Owner 19-12: on the small (thermal) invoices — sale, purchase and returns —
// the note written in the design never appeared, and the merchant's number
// had no place.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fyona_flutter/features/invoices/data/invoice_design_models.dart';
import 'package:fyona_flutter/features/invoices/presentation/pdf/invoice_pdf.dart';
import 'package:fyona_flutter/features/invoices/presentation/widgets/invoice_preview_card.dart';

const _note = 'الاستبدال خلال ٣ أيام بالفاتورة. البضاعة المباعة لا ترد بعد فتح الكرتون. شكراً لزيارتكم ونتشرف بخدمتكم دائماً.';
const _phone = '+967 777 123 456';

Map<String, dynamic> _invoice({String type = 'sale', String notes = ''}) => {
      'invoice_number': 'INV-2026-7',
      'invoice_type': type,
      'customer_name': 'عميل تجريبي',
      'invoice_date': '2026/12/19',
      'branch_name': 'الفرع الرئيسي',
      'currency': 'YER_NEW',
      'subtotal': 4500.0,
      'discount_amount': 0,
      'tax_amount': 0,
      'total': 4500.0,
      'paid_amount': 4500.0,
      'balance': 0,
      'notes': notes,
      'items': [
        {'description': 'سكر 10 كجم', 'quantity': 3, 'unit_name': 'كيس', 'unit_price': 1500.0, 'discount': 0, 'total': 4500.0},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the rule: the invoice note, else the written design note, never the sample', () {
    final d = InvoiceDesignPreset.defaults('thermal');
    expect(d.receiptNote(''), '', reason: 'the sample text is not printed');
    expect(d.receiptPhone, '', reason: 'the sample number is not printed');
    final mine = d.copyWith(notesText: _note, companyPhone: _phone);
    expect(mine.receiptNote(''), _note);
    expect(mine.receiptNote('سلّم للمندوب'), 'سلّم للمندوب');
    expect(mine.receiptNote('سبب الإرجاع', isReturn: true), _note,
        reason: 'a return prints its reason in its own row');
    expect(mine.receiptPhone, _phone);
    expect(mine.copyWith(showNotes: false).receiptNote('x'), '');
    expect(mine.copyWith(showCompanyInfo: false).receiptPhone, '');
  });

  testWidgets('the preview of every small invoice shows the note and the number', (t) async {
    for (final id in ['thermal', 'thermal58', 'return_thermal', 'return_thermal58']) {
      final narrow = id.endsWith('58');
      await t.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Center(
                child: SizedBox(
                  width: narrow ? 220 : 300,
                  child: InvoicePreviewCard(
                    key: ValueKey(id),
                    invoice: _invoice(),
                    design: InvoiceDesignPreset.defaults(id).copyWith(notesText: _note, companyPhone: _phone),
                    isPurchase: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
      await t.pump();
      expect(find.byKey(const Key('receipt-notes')), findsOneWidget, reason: id);
      expect(find.text(_note), findsOneWidget, reason: id);
      expect(find.byKey(const Key('receipt-phone')), findsOneWidget, reason: id);
      expect(t.takeException(), isNull, reason: id);
      // Inside the paper, below the payment box.
      final card = t.getRect(find.byType(InvoicePreviewCard));
      final box = t.getRect(find.byKey(const Key('receipt-notes')));
      expect(box.left, greaterThanOrEqualTo(card.left));
      expect(box.right, lessThanOrEqualTo(card.right));
    }
  });

  test('printed: sale, purchase and return receipts, 80 and 58 mm, one page each', () async {
    final out = Platform.environment['FYONA_RECEIPT_OUT'];
    for (final id in ['thermal', 'thermal58', 'return_thermal', 'return_thermal58']) {
      for (final purchase in [false, true]) {
        final design = InvoiceDesignPreset.defaults(id).copyWith(notesText: '$_note\n$_note', companyPhone: _phone);
        final plain = InvoiceDesignPreset.defaults(id);
        final bytes = await buildInvoicePdf(_invoice(type: purchase ? 'purchase' : 'sale'), design,
            templateId: id, isPurchase: purchase);
        final without = await buildInvoicePdf(_invoice(type: purchase ? 'purchase' : 'sale'), plain,
            templateId: id, isPurchase: purchase);
        expect(bytes.length, greaterThan(without.length), reason: id);
        expect(RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(bytes)).length, 1,
            reason: '$id: the longer receipt still fits one roll page');
        if (out != null) File('$out/${id}_${purchase ? 'purchase' : 'sale'}.pdf').writeAsBytesSync(bytes);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
