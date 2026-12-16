import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/local_ledger/business_debt_statement_model.dart';

/// Printable debt statement (owner 16-12), A4 portrait, Arabic RTL or
/// English LTR. One block per currency — summary (total / paid / remaining)
/// then a table:
///   * all customers / all suppliers → one row per person;
///   * one customer / supplier       → one row per debt document.
/// Every row is its own widget, so long statements flow over pages.
class DebtStatementPdf {
  static const _burgundy = PdfColor.fromInt(0xFF7B1E28);
  static const _dark = PdfColor.fromInt(0xFF24252A);
  static const _grey = PdfColor.fromInt(0xFF7C7C84);
  static const _green = PdfColor.fromInt(0xFF1B7A43);
  static const _red = PdfColor.fromInt(0xFFC0392B);
  static const _line = PdfColor.fromInt(0xFFE9E2E4);
  static const _rowAlt = PdfColor.fromInt(0xFFFAF6F7);
  static const _rose = PdfColor.fromInt(0xFFF8E9EC);
  static const _greenBg = PdfColor.fromInt(0xFFE7F4EC);
  static const _redBg = PdfColor.fromInt(0xFFFBE9E7);
  static const _greyBg = PdfColor.fromInt(0xFFF1F1F3);

  static final _arabic = RegExp(r'[\u0600-\u06FF]');

  static pw.Font? _regular;
  static pw.Font? _bold;

  static Future<void> _fonts() async {
    _regular ??= pw.Font.ttf(
      await rootBundle.load('assets/fonts/Cairo-400.ttf'),
    );
    _bold ??= pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-700.ttf'));
  }

  /// "1234567.50" → "1,234,567.50" (exact: works on the decimal text).
  static String amount(BigInt minor) {
    final text = DebtStatement.money(minor);
    final negative = text.startsWith('-');
    final parts = (negative ? text.substring(1) : text).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]},',
    );
    return '${negative ? '-' : ''}$whole.${parts[1]}';
  }

  static Future<Uint8List> build({
    required DebtStatement statement,
    required bool suppliers,
    required bool isAr,
    required String issuedOn,
    String? partyName,
    String? dateFrom,
    String? dateTo,
    String? business,
    String Function(String code)? currencyLabel,
    String Function(String number)? documentNumber,
  }) async {
    await _fonts();
    final regular = _regular!, bold = _bold!;
    final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final single = partyName != null;
    String t(String ar, String en) => isAr ? ar : en;
    final start = isAr ? pw.TextAlign.right : pw.TextAlign.left;

    final title = single
        ? (suppliers
              ? t('كشف ديون مورد', 'Supplier debt statement')
              : t('كشف ديون عميل', 'Customer debt statement'))
        // Two spaces after «تقرير»: the PDF shaper draws the space after a
        // final «ر» too narrow at title size and the two words touch.
        : (suppliers
              ? t('تقرير  ديون الموردين', 'Suppliers debt report')
              : t('تقرير  ديون العملاء', 'Customers debt report'));
    final subject = single
        ? partyName
        : (suppliers
              ? t('جميع الموردين', 'All suppliers')
              : t('جميع العملاء', 'All customers'));
    final period = dateFrom == null && dateTo == null
        ? t('كامل المدة', 'All time')
        : dateFrom == dateTo
        ? '$dateFrom'
        : '${dateFrom ?? '…'}  —  ${dateTo ?? '…'}';
    final periodLtr = dateFrom != null || dateTo != null;
    final peopleWord = suppliers
        ? t('عدد الموردين', 'Suppliers')
        : t('عدد العملاء', 'Customers');

    pw.Widget text(
      String value, {
      bool b = false,
      double size = 9.5,
      PdfColor? color,
      pw.TextAlign? align,
      bool ltr = false,
      bool name = false,
    }) => pw.Text(
      value,
      textAlign: align ?? start,
      // A person's name is shaped by its own script: an Arabic name on the
      // English report must still read right to left.
      textDirection: ltr
          ? pw.TextDirection.ltr
          : name && _arabic.hasMatch(value)
          ? pw.TextDirection.rtl
          : dir,
      softWrap: true,
      style: pw.TextStyle(
        font: b ? bold : regular,
        fontSize: size,
        color: color ?? _dark,
        lineSpacing: 1.4,
      ),
    );

    /// Lays cells out in reading order: first cell on the right in Arabic.
    pw.Widget row(List<pw.Widget> cells) =>
        pw.Row(children: isAr ? cells.reversed.toList() : cells);

    pw.Widget cell(
      String value,
      int flex, {
      bool b = false,
      PdfColor? color,
      bool center = true,
      bool ltr = false,
      bool name = false,
      double size = 9,
    }) => pw.Expanded(
      flex: flex,
      child: pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 3),
        child: text(
          value,
          b: b,
          size: size,
          color: color,
          ltr: ltr,
          name: name,
          align: center ? pw.TextAlign.center : start,
        ),
      ),
    );

    pw.Widget band(List<pw.Widget> cells, {PdfColor? bg, bool top = false}) =>
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: pw.BoxDecoration(
            color: bg ?? PdfColors.white,
            border: top
                ? null
                : const pw.Border(
                    bottom: pw.BorderSide(color: _line, width: .6),
                  ),
            borderRadius: top
                ? const pw.BorderRadius.vertical(top: pw.Radius.circular(7))
                : null,
          ),
          child: row(cells),
        );

    pw.Widget meta(
      String name,
      String value, {
      bool ltr = false,
      int flex = 1,
    }) =>
        pw.Expanded(
          flex: flex,
          child: pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 3),
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: pw.BoxDecoration(
              color: _greyBg,
              borderRadius: pw.BorderRadius.circular(7),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                text(name, size: 7.5, color: _grey),
                pw.SizedBox(height: 1),
                text(value, b: true, size: 9.5, ltr: ltr, align: start),
              ],
            ),
          ),
        );

    pw.Widget figure(String name, BigInt value, PdfColor color, PdfColor bg) =>
        pw.Expanded(
          child: pw.Container(
            margin: const pw.EdgeInsets.symmetric(horizontal: 3),
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: bg,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                text(name, size: 8.5, color: _grey),
                pw.SizedBox(height: 2),
                text(amount(value), b: true, size: 13, color: color, ltr: true),
              ],
            ),
          ),
        );

    String label(String code) => currencyLabel?.call(code) ?? code;
    String number(String raw) => documentNumber?.call(raw) ?? raw;
    String status(DebtStatementLine line) => line.remaining == BigInt.zero
        ? t('مسدد', 'Paid')
        : line.paid == BigInt.zero
        ? t('غير مسدد', 'Unpaid')
        : t('مسدد جزئياً', 'Partial');
    PdfColor statusColor(DebtStatementLine line) =>
        line.remaining == BigInt.zero
        ? _green
        : line.paid == BigInt.zero
        ? _red
        : const PdfColor.fromInt(0xFFB7791F);

    final totalWord = t('الإجمالي', 'Total');
    final paidWord = t('المدفوع', 'Paid');
    final remainingWord = t('المتبقي', 'Remaining');

    List<pw.Widget> block(DebtStatementCurrency currency) {
      final head = single
          ? [
              cell('#', 1, b: true, color: PdfColors.white),
              cell(t('رقم المستند', 'Document'), 4, b: true,
                  color: PdfColors.white),
              cell(t('التاريخ', 'Date'), 3, b: true, color: PdfColors.white),
              cell(totalWord, 3, b: true, color: PdfColors.white),
              cell(paidWord, 3, b: true, color: PdfColors.white),
              cell(remainingWord, 3, b: true, color: PdfColors.white),
              cell(t('الحالة', 'Status'), 3, b: true, color: PdfColors.white),
            ]
          : [
              cell('#', 1, b: true, color: PdfColors.white),
              cell(t('الاسم', 'Name'), 6, b: true, color: PdfColors.white,
                  center: false),
              cell(t('العدد', 'Docs'), 2, b: true, color: PdfColors.white),
              cell(t('أول تاريخ', 'First date'), 3, b: true,
                  color: PdfColors.white),
              cell(t('آخر تاريخ', 'Last date'), 3, b: true,
                  color: PdfColors.white),
              cell(totalWord, 4, b: true, color: PdfColors.white),
              cell(paidWord, 4, b: true, color: PdfColors.white),
              cell(remainingWord, 4, b: true, color: PdfColors.white),
            ];
      final rows = <pw.Widget>[];
      if (single) {
        final lines = currency.parties.expand((p) => p.lines).toList();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          rows.add(
            band([
              cell('${i + 1}', 1, color: _grey, ltr: true),
              cell(number(line.number), 4, b: true, ltr: true),
              cell(line.date, 3, ltr: true),
              cell(amount(line.total), 3, b: true, ltr: true),
              cell(amount(line.paid), 3, b: true, color: _green, ltr: true),
              cell(amount(line.remaining), 3, b: true, color: _red, ltr: true),
              cell(status(line), 3, b: true, color: statusColor(line),
                  size: 8.5),
            ], bg: i.isOdd ? _rowAlt : null),
          );
        }
      } else {
        for (var i = 0; i < currency.parties.length; i++) {
          final party = currency.parties[i];
          rows.add(
            band([
              cell('${i + 1}', 1, color: _grey, ltr: true),
              cell(party.name, 6, b: true, center: false, name: true),
              cell('${party.lines.length}', 2, ltr: true),
              cell(party.firstDate, 3, ltr: true, size: 8.5),
              cell(party.lastDate, 3, ltr: true, size: 8.5),
              cell(amount(party.total), 4, b: true, ltr: true),
              cell(amount(party.paid), 4, b: true, color: _green, ltr: true),
              cell(amount(party.remaining), 4, b: true, color: _red,
                  ltr: true),
            ], bg: i.isOdd ? _rowAlt : null),
          );
        }
      }
      final lead = single ? 8 : 15; // flex before the three amounts
      return [
        pw.SizedBox(height: 16),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: pw.BoxDecoration(
            color: _rose,
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: row([
            pw.Expanded(
              child: text(label(currency.code), b: true, size: 12.5,
                  color: _burgundy),
            ),
            text(
              single
                  ? '${t('المستندات', 'Documents')}: ${currency.documents}'
                  : '${suppliers ? t('الموردون', 'Suppliers') : t('العملاء', 'Customers')}: ${currency.parties.length}  ·  ${t('المستندات', 'Documents')}: ${currency.documents}',
              size: 9,
              color: _grey,
            ),
          ]),
        ),
        pw.SizedBox(height: 8),
        row([
          figure(totalWord, currency.total, _dark, _greyBg),
          figure(paidWord, currency.paid, _green, _greenBg),
          figure(remainingWord, currency.remaining, _red, _redBg),
        ]),
        pw.SizedBox(height: 10),
        band(head, bg: _burgundy, top: true),
        ...rows,
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: const pw.BoxDecoration(
            color: _rose,
            borderRadius: pw.BorderRadius.vertical(
              bottom: pw.Radius.circular(7),
            ),
          ),
          child: row([
            cell('$totalWord — ${label(currency.code)}', lead, b: true,
                color: _burgundy, center: false),
            cell(amount(currency.total), single ? 3 : 4, b: true, ltr: true),
            cell(amount(currency.paid), single ? 3 : 4, b: true,
                color: _green, ltr: true),
            cell(amount(currency.remaining), single ? 3 : 4, b: true,
                color: _red, ltr: true),
            if (single) cell('', 3),
          ]),
        ),
      ];
    }

    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      title: title,
      author: 'FYONA ERP',
    );
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 0, 30, 18),
        maxPages: 500,
        header: (context) => pw.Column(
          children: [
            pw.Container(height: 6, color: _burgundy),
            pw.SizedBox(height: context.pageNumber == 1 ? 16 : 10),
            if (context.pageNumber > 1) ...[
              row([
                pw.Expanded(child: text('$title — $subject', size: 8.5,
                    color: _grey)),
                text('FYONA ERP', b: true, size: 9, color: _burgundy,
                    ltr: true),
              ]),
              pw.SizedBox(height: 8),
            ],
          ],
        ),
        footer: (context) => pw.Column(
          children: [
            pw.Divider(color: _line, thickness: .8),
            row([
              pw.Expanded(
                child: text(
                  '${context.pageNumber} / ${context.pagesCount}',
                  size: 8,
                  color: _grey,
                  ltr: true,
                  align: start,
                ),
              ),
              text('FYONA ERP', b: true, size: 9, color: _burgundy, ltr: true),
            ]),
          ],
        ),
        build: (context) => [
          row([
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  text(title, b: true, size: 19),
                  pw.SizedBox(height: 2),
                  text(subject, b: true, size: 12, color: _burgundy, name: true),
                  if ((business ?? '').isNotEmpty)
                    text(business!, size: 9, color: _grey, name: true),
                ],
              ),
            ),
            text('FYONA ERP', b: true, size: 14, color: _burgundy, ltr: true),
          ]),
          pw.SizedBox(height: 12),
          row([
            meta(t('الفترة', 'Period'), period, ltr: periodLtr, flex: 2),
            meta(t('تاريخ الإصدار', 'Issued on'), issuedOn, ltr: true),
            if (!single) meta(peopleWord, '${statement.partyCount}', ltr: true),
            meta(t('عدد المستندات', 'Documents'),
                '${statement.documentCount}', ltr: true),
          ]),
          if (statement.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 40),
              child: text(
                t('لا توجد ديون في هذه الفترة', 'No debts in this period'),
                b: true,
                size: 12,
                color: _grey,
                align: pw.TextAlign.center,
              ),
            ),
          for (final currency in statement.currencies) ...block(currency),
          pw.SizedBox(height: 14),
          text(
            t(
              'المبالغ بعملة كل دين كما سُجّلت، دون تحويل بين العملات. الفترة حسب تاريخ المستند.',
              'Amounts are in each debt\'s own currency as recorded, with no conversion. The period follows the document date.',
            ),
            size: 7.5,
            color: _grey,
          ),
        ],
      ),
    );
    return doc.save();
  }
}
