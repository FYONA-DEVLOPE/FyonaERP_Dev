import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'format.dart';
import 'l10n.dart';

/// Owner 16-12b: a professional, colourful, clear PDF of the marketer's
/// customers — approved, rejected, under review or all — for one day, one
/// month or between two dates. Arabic (right to left) or English.
const _bordeaux = PdfColor.fromInt(0xFF8E1B32);
const _bordeauxDark = PdfColor.fromInt(0xFF5C0F20);
const _ink = PdfColor.fromInt(0xFF1F2328);
const _muted = PdfColor.fromInt(0xFF6B7280);
const _line = PdfColor.fromInt(0xFFE5E7EB);
const _zebra = PdfColor.fromInt(0xFFFAF6F7);

const kStatusColor = {
  'approved': PdfColor.fromInt(0xFF16A34A),
  'pending_review': PdfColor.fromInt(0xFFD97706),
  'rejected': PdfColor.fromInt(0xFFDC2626),
  'refunded': PdfColor.fromInt(0xFF6B7280),
};

Future<Uint8List> buildReportPdf({
  required String lang,
  required Map<String, dynamic> report,
  required String periodText,
  required String statusKey,
}) async {
  final ar = lang != 'en';
  String t(String k, [Map<String, String>? p]) => trIn(lang, k, p);
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-500.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-800.ttf'));
  final logo = pw.MemoryImage((await rootBundle.load('assets/images/partners_logo.png')).buffer.asUint8List());
  final dir = ar ? pw.TextDirection.rtl : pw.TextDirection.ltr;

  final partner = map(report['partner']);
  final totals = map(report['totals']);
  final items = maps(report['items']);
  final generated = DateFormat('d/M/y  h:mm a', 'en').format(DateTime.now());
  final statuses = ['approved', 'pending_review', 'rejected', 'refunded'];
  final maxCount = statuses.fold<int>(1, (m, s) => (num0(map(totals[s])['count']).toInt()).clamp(m, 1 << 30));

  List<T> side<T>(List<T> row) => ar ? row.reversed.toList() : row;
  // Arabic words inside the English report (names) still read right to left.
  final arabic = RegExp('[\u0600-\u06FF]');
  pw.TextDirection dirOf(String v) => arabic.hasMatch(v) ? pw.TextDirection.rtl : pw.TextDirection.ltr;

  pw.TextStyle st(double size, {bool b = false, PdfColor color = _ink}) =>
      pw.TextStyle(font: b ? bold : regular, fontBold: bold, fontSize: size, color: color);

  pw.Widget pill(String status) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: pw.BoxDecoration(color: kStatusColor[status] ?? _muted, borderRadius: pw.BorderRadius.circular(8)),
        child: pw.Text(t('st_$status'), style: st(7.5, b: true, color: PdfColors.white)),
      );

  final doc = pw.Document(title: t('pdfTitle'), author: 'FYONA Partners');
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(26, 24, 26, 26),
      textDirection: dir,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    ),
    header: (c) => c.pageNumber == 1
        ? pw.SizedBox()
        : pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Row(children: [
              pw.Text('FYONA Partners — ${t('pdfTitle')}', style: st(8.5, b: true, color: _bordeaux)),
              pw.Spacer(),
              pw.Text(periodText, style: st(8, color: _muted)),
            ]),
          ),
    footer: (c) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _line, width: .6))),
      child: pw.Row(children: [
        pw.Text('${t('pdfGenerated')} $generated', style: st(7.5, color: _muted)),
        pw.Spacer(),
        pw.Text('${c.pageNumber} / ${c.pagesCount}', style: st(7.5, b: true, color: _muted)),
      ]),
    ),
    build: (c) => [
      // ── title band ──
      pw.Container(
        padding: const pw.EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: pw.BoxDecoration(
          gradient: const pw.LinearGradient(colors: [_bordeaux, _bordeauxDark]),
          borderRadius: pw.BorderRadius.circular(14),
        ),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Container(width: 54, height: 54, child: pw.Image(logo)),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(t('pdfTitle'), style: st(17, b: true, color: PdfColors.white)),
              pw.SizedBox(height: 2),
              pw.Row(children: [
                pw.Text(str(partner['name']), textDirection: dirOf(str(partner['name'])), style: st(9.5, color: PdfColor.fromInt(0xFFF3D9DF))),
                pw.Text('  ·  ${t('yourCode')}: ${str(partner['code'])}', style: st(9.5, color: PdfColor.fromInt(0xFFF3D9DF))),
              ]),
            ]),
          ),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text(periodText, style: st(9.5, b: true, color: PdfColors.white)),
            pw.SizedBox(height: 3),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: pw.BoxDecoration(color: PdfColors.white, borderRadius: pw.BorderRadius.circular(8)),
              child: pw.Text(statusKey == 'all' ? t('all') : t('st_$statusKey'), style: st(8.5, b: true, color: _bordeaux)),
            ),
          ]),
        ]),
      ),
      pw.SizedBox(height: 14),
      // ── summary: one coloured card per status ──
      pw.Row(children: [
        for (final s in statuses) ...[
          if (s != statuses.first) pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(9),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(10),
                border: pw.Border.all(color: _line, width: .8),
              ),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Row(children: [
                  pw.Container(width: 7, height: 7, decoration: pw.BoxDecoration(color: kStatusColor[s], shape: pw.BoxShape.circle)),
                  pw.SizedBox(width: 4),
                  pw.Expanded(child: pw.Text(t('st_$s'), style: st(8.5, b: true))),
                  pw.Text('${num0(map(totals[s])['count']).toInt()}', style: st(13, b: true, color: kStatusColor[s]!)),
                ]),
                pw.SizedBox(height: 5),
                // bar: share of all operations
                pw.Stack(children: [
                  pw.Container(height: 5, decoration: pw.BoxDecoration(color: _line, borderRadius: pw.BorderRadius.circular(3))),
                  pw.Container(
                    height: 5,
                    width: 110 * num0(map(totals[s])['count']) / maxCount,
                    decoration: pw.BoxDecoration(color: kStatusColor[s], borderRadius: pw.BorderRadius.circular(3)),
                  ),
                ]),
                pw.SizedBox(height: 5),
                pw.Text(t('pdfCommission'), style: st(7, color: _muted)),
                for (final a in maps(map(totals[s])['by_currency']))
                  pw.Text(fmtMoney(num0(a['amount']), str(a['currency'])), style: st(8.5, b: true), textDirection: pw.TextDirection.ltr),
                if (maps(map(totals[s])['by_currency']).isEmpty) pw.Text('—', style: st(8.5, color: _muted)),
              ]),
            ),
          ),
        ],
      ]),
      pw.SizedBox(height: 14),
      pw.Text('${t('pdfCustomers')} (${items.length})', style: st(12, b: true, color: _bordeaux)),
      pw.SizedBox(height: 6),
      if (items.isEmpty)
        pw.Container(
          padding: const pw.EdgeInsets.all(18),
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(color: _zebra, borderRadius: pw.BorderRadius.circular(10)),
          child: pw.Text(t('noData'), style: st(10, color: _muted)),
        )
      else
        pw.TableHelper.fromTextArray(
          border: null,
          headerDecoration: const pw.BoxDecoration(color: _bordeaux),
          headerStyle: st(8, b: true, color: PdfColors.white),
          cellStyle: st(8),
          headerAlignment: ar ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
          cellAlignment: ar ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          oddRowDecoration: const pw.BoxDecoration(color: _zebra),
          rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: .4))),
          // pw.Table always lays columns out left to right: in Arabic the
          // row is mirrored so the table starts from the right (owner 17-12).
          columnWidths: {
            for (final (i, w) in const <pw.TableColumnWidth>[
              pw.FixedColumnWidth(18),
              pw.FlexColumnWidth(1.3),
              pw.FlexColumnWidth(2.0),
              pw.FlexColumnWidth(1.6),
              pw.FlexColumnWidth(1.4),
              pw.FlexColumnWidth(1.4),
              pw.FlexColumnWidth(1.4),
              pw.FlexColumnWidth(1.3),
              pw.FlexColumnWidth(1.2),
            ].indexed)
              (ar ? 8 - i : i): w,
          },
          headers: side([
            '#',
            t('pdfRef'),
            t('pdfCustomer'),
            t('phone'),
            t('pdfProduct'),
            t('pdfAmount'),
            t('pdfCommission'),
            t('pdfStatus'),
            t('pdfDate'),
          ]),
          data: [
            for (var i = 0; i < items.length; i++)
              side([
                '${i + 1}',
                str(items[i]['ref_no']),
                str(items[i]['customer_name'], '—') +
                    (str(items[i]['reject_reason']).isEmpty ? '' : '\n${t('reason')}: ${str(items[i]['reject_reason'])}'),
                str(items[i]['customer_phone'], '—'),
                t(str(items[i]['product']) == 'desktop' ? 'desktop' : 'mobile'),
                items[i]['amount'] == null ? '—' : fmtMoney(num0(items[i]['amount']), str(items[i]['currency'])),
                fmtMoney(num0(items[i]['commission']), str(items[i]['currency'])),
                t('st_${str(items[i]['status'])}'),
                DateFormat('d/M/y', 'en').format(date(items[i]['created_at']) ?? DateTime.now()),
              ]),
          ],
          tableDirection: dir,
          headerDirection: dir,
          // the status as a coloured pill
          cellBuilder: (col, data, row) {
            if (row == 0) return null;
            if (col == (ar ? 1 : 7)) return pill(str(items[row - 1]['status']));
            if (!ar && col == 2) return pw.Text('$data', textDirection: dirOf('$data'), style: st(8));
            return null;
          },
        ),
    ],
  ));
  return doc.save();
}
