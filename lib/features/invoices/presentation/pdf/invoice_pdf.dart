import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../../core/utils/currency_formatter.dart' as cf;
import '../../data/invoice_design_models.dart';
import '../../data/invoice_doc.dart';
import '../../data/invoice_labels.dart';
import '../../../../core/utils/time_format.dart';

/// Invoice PDF templates (Business).
///
/// `paper`     → A4 professional invoice with real pagination (extra pages
///               when there are many products — nothing is ever lost).
/// `thermal`   → 80mm thermal receipt with an automatic length.
/// `thermal58` → 58mm thermal receipt with an automatic length.
///
/// The SAME normalized [InvoiceDoc] feeds the preview and every export path.
Future<Uint8List> buildInvoicePdf(
  Map<String, dynamic> inv,
  InvoiceDesignPreset d, {
  required String templateId,
  required bool isPurchase,
  Map<String, Uint8List>? images,
  bool onSheet = false,
}) async {
  final doc = InvoiceDoc.from(inv);
  final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-400.ttf'));
  final bold =
      pw.Font.ttf(await rootBundle.load('assets/fonts/Cairo-700.ttf'));
  final file = pw.Document();
  final theme = pw.ThemeData.withFont(base: reg, bold: bold);

  if (templateId.contains('thermal') && onSheet) {
    // A receipt on an office (A4) printer (owner, 02-12: Epson L3250): the
    // receipt at its real width, centred at the top of the sheet. Parts
    // flow to a next sheet when long.
    final widthMm = templateId.contains('thermal58') ? 58.0 : 80.0;
    final width = widthMm * PdfPageFormat.mm - 20;
    file.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: _dir,
      theme: theme,
      margin: const pw.EdgeInsets.fromLTRB(24, 28, 24, 24),
      build: (ctx) => [
        for (final part in _thermalParts(doc, d, narrow: widthMm < 70))
          pw.Center(child: pw.SizedBox(width: width, child: part)),
      ],
    ));
  } else if (templateId.contains('thermal')) {
    final widthMm = templateId.contains('thermal58') ? 58.0 : 80.0;
    final width = widthMm * PdfPageFormat.mm;
    final height = _thermalHeight(doc, d, width, widthMm < 70);
    file.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat(width, height),
      textDirection: _dir,
      theme: theme,
      margin: const pw.EdgeInsets.all(10),
      build: (ctx) => [_thermal(doc, d, narrow: widthMm < 70)],
    ));
  } else {
    file.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: _dir,
      theme: theme,
      margin: const pw.EdgeInsets.fromLTRB(24, 16, 24, 14),
      footer: (ctx) => _paperFooter(ctx, d),
      build: (ctx) => [
        ..._paperHeader(doc, d),
        _paperTable(doc, d, images),
        pw.SizedBox(height: 12),
        _paperTotalsAndSignature(doc, d),
      ],
    ));
  }
  return file.save();
}

// ── Shared helpers ───────────────────────────────────────────────────

String _money(double v) => cf.fmtNum(v);

/// The printed document follows the app language exactly like the on-screen
/// preview: Arabic lays out right-to-left, any other language left-to-right.
bool get _rtl => InvoiceLabels.current().ar;
pw.TextDirection get _dir =>
    _rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr;
pw.TextAlign get _endAlign => _rtl ? pw.TextAlign.left : pw.TextAlign.right;

/// `pw.Table` always places its first column on the left, whatever the page
/// direction is. Reversing the cells in Arabic puts «#» on the right, the same
/// order the preview shows.
List<T> _cols<T>(List<T> cells) => _rtl ? cells.reversed.toList() : cells;

/// Arabic letters are joined and ordered only when the text itself runs
/// right-to-left, so an Arabic name on an English (left-to-right) invoice
/// keeps its own direction while the layout around it stays left-to-right.
final _arabic = RegExp(r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF]');
pw.TextDirection _dirOf(String t) =>
    _arabic.hasMatch(t) ? pw.TextDirection.rtl : _dir;

pw.Widget _tx(String t,
    {pw.TextStyle? style,
    pw.TextAlign? textAlign,
    pw.TextDirection? textDirection}) {
  final dir = textDirection ?? _dirOf(t);
  var align = textAlign;
  if (textDirection == null && dir != _dir) {
    // Keep the place the layout gives it (start = left on an English page).
    if (align == null || align == pw.TextAlign.start) align = pw.TextAlign.left;
    if (align == pw.TextAlign.end) align = pw.TextAlign.right;
  }
  return pw.Text(t, style: style, textAlign: align, textDirection: dir);
}

PdfColor _c(int argb) => PdfColor.fromInt(argb);

/// Shrinks [child] to the space it has, on one line. The fit cuts at the
/// measured edge of the writing, and the last figure can reach a little past
/// it (owner 14-12: «1,590» printed as «1,59C») — so the writing carries a
/// small margin of its own inside the fit.
pw.Widget _fitted(pw.Widget child, {pw.Alignment alignment = pw.Alignment.center}) =>
    pw.FittedBox(
      fit: pw.BoxFit.scaleDown,
      alignment: alignment,
      child: pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5),
        child: child,
      ),
    );

/// A light shade of [c] as a real, solid colour. (A transparent colour
/// prints as the full colour on many printers — the invoice number used to
/// come out as a dark empty box.)
PdfColor _tint(PdfColor c, double a) => PdfColor(
    1 - (1 - c.red) * a, 1 - (1 - c.green) * a, 1 - (1 - c.blue) * a);

String _date(DateTime? dt, String raw) {
  if (dt == null) return raw;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${dt.year}/${two(dt.month)}/${two(dt.day)}';
}

String _time(DateTime? dt) {
  if (dt == null) return '';
  return formatClock(dt);
}

pw.Widget _logoOrBrand(InvoiceDesignPreset d, double size) {
  if (d.showLogo && d.logoBytes != null) {
    return pw.Image(pw.MemoryImage(d.logoBytes!), width: size, height: size);
  }
  return pw.Container(
    width: size,
    height: size,
    decoration: pw.BoxDecoration(
        color: _c(d.primaryColor),
        borderRadius: pw.BorderRadius.circular(size / 2)),
    alignment: pw.Alignment.center,
    child: _tx(
      d.brandName.isNotEmpty ? d.brandName.substring(0, 1) : 'F',
      style:
          pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: size * 0.5),
    ),
  );
}

/// The invoice's barcode (owner 21-12): Code 128, black on white with its
/// quiet zone, and the number people read under it.
pw.Widget _code(InvoiceDoc doc, double width, double height) => pw.Container(
      color: PdfColors.white,
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.BarcodeWidget(
            barcode: pw.Barcode.code128(),
            data: doc.barcodeData,
            width: width,
            height: height,
            drawText: false,
            color: PdfColors.black,
          ),
          if (doc.number.isNotEmpty) ...[
            pw.SizedBox(height: 1.5),
            pw.Directionality(
              textDirection: pw.TextDirection.ltr,
              child: _tx(doc.number,
                  style: const pw.TextStyle(color: PdfColors.black, fontSize: 7)),
            ),
          ],
        ],
      ),
    );

// ── Paper (A4) — header is plain widgets, the table paginates ─────────

List<pw.Widget> _paperHeader(InvoiceDoc doc, InvoiceDesignPreset d) {
  final L = InvoiceLabels.current();
  final primary = _c(d.primaryColor);
  final text = _c(d.textColor);
  final secondary = _c(d.secondaryTextColor);
  final panel = _c(d.panelColor);
  final title = doc.titleFor(d);

  pw.Widget box(String label, List<pw.Widget> lines) => pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: panel,
            border: pw.Border.all(color: _c(d.colorOf(InvoiceColorPart.borders)), width: 0.6),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _tx(label,
                  style: pw.TextStyle(
                      color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 10.5)),
              pw.SizedBox(height: 5),
              ...lines,
            ],
          ),
      );

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 3),
        child: _tx('$k: $v',
            style: pw.TextStyle(color: text, fontSize: 9)),
      );

  return [
    pw.Container(height: 6, color: primary),
    pw.SizedBox(height: 14),
    pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          child: pw.Row(children: [
            _logoOrBrand(d, 34),
            pw.SizedBox(width: 10),
            pw.Flexible(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _tx(d.brandName,
                      style: pw.TextStyle(
                          color: text, fontWeight: pw.FontWeight.bold, fontSize: 22)),
                  if (d.showCompanyInfo)
                    _tx('${d.companyName} - ${d.companyAddress}',
                        style:
                            pw.TextStyle(color: secondary, fontSize: 8.5)),
                ],
              ),
            ),
          ]),
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            _tx(title,
                style: pw.TextStyle(
                    color: text, fontWeight: pw.FontWeight.bold, fontSize: 22)),
            pw.SizedBox(height: 4),
            if (doc.number.isNotEmpty)
              pw.Container(
                padding:
                    const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: pw.BoxDecoration(
                    color: _tint(_c(d.colorOf(InvoiceColorPart.titles)), .10),
                    border: pw.Border.all(color: _tint(_c(d.colorOf(InvoiceColorPart.titles)), .45), width: 0.6),
                    borderRadius: pw.BorderRadius.circular(5)),
                child: _tx(doc.number,
                    textDirection: pw.TextDirection.ltr,
                    style: pw.TextStyle(
                        color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 11)),
              ),
          ],
        ),
      ],
    ),
    pw.SizedBox(height: 10),
    pw.Container(height: 1.2, color: primary),
    pw.SizedBox(height: 12),
    // One row of boxes of the SAME width and height (owner 14-12), whatever
    // each one holds.
    () {
      final boxes = <pw.Widget>[
        if (d.showCustomer)
          box(doc.isPurchase ? L.supplierInfo : L.customerInfo, [
            _tx(doc.partyName.isEmpty ? '-' : doc.partyName,
                style: pw.TextStyle(
                    color: text, fontWeight: pw.FontWeight.bold, fontSize: 10)),
            if (doc.partyPhone.isNotEmpty)
              _tx(doc.partyPhone,
                  textDirection: pw.TextDirection.ltr,
                  textAlign: _rtl ? pw.TextAlign.right : pw.TextAlign.left,
                  style: pw.TextStyle(color: secondary, fontSize: 9)),
          ]),
        box(L.invoiceInfo, [
          kv(L.date, _date(doc.date, doc.dateRaw)),
          if (_time(doc.date).isNotEmpty) kv(L.time, _time(doc.date)),
          if (doc.branch.isNotEmpty) kv(L.branch, doc.branch),
          if (doc.cashier.isNotEmpty) kv(L.cashierFor(doc.cashierRole), doc.cashier),
          if (doc.isReturn && doc.originalInvoice.isNotEmpty)
            kv(L.originalInvoice, doc.originalInvoice),
        ]),
        if (d.showCompanyInfo)
          box(L.storeInfo, [
            _tx(d.companyName,
                style: pw.TextStyle(
                    color: text, fontWeight: pw.FontWeight.bold, fontSize: 10)),
            _tx(d.companyAddress,
                style: pw.TextStyle(color: secondary, fontSize: 9)),
            if (d.companyPhone.isNotEmpty)
              _tx(d.companyPhone,
                  textDirection: pw.TextDirection.ltr,
                  textAlign: _rtl ? pw.TextAlign.right : pw.TextAlign.left,
                  style: pw.TextStyle(color: secondary, fontSize: 9)),
          ]),
      ];
      final cells = <pw.Widget>[];
      final widths = <int, pw.TableColumnWidth>{};
      for (final b in _cols(boxes)) {
        if (cells.isNotEmpty) {
          widths[cells.length] = const pw.FixedColumnWidth(10);
          cells.add(pw.SizedBox(width: 10));
        }
        widths[cells.length] = const pw.FlexColumnWidth(1);
        cells.add(b);
      }
      return pw.Table(
        columnWidths: widths,
        defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
        children: [pw.TableRow(children: cells)],
      );
    }(),
    pw.SizedBox(height: 12),
  ];
}

pw.Widget _paperTable(
    InvoiceDoc doc, InvoiceDesignPreset d, Map<String, Uint8List>? images) {
  final L = InvoiceLabels.current();
  return pw.Table(
    border: pw.TableBorder.all(color: _c(d.colorOf(InvoiceColorPart.borders)), width: 0.6),
    columnWidths: {
      for (final e in _cols(const [0.5, 3.4, 1.0, 1.4, 1.0, 1.5]).asMap().entries)
        e.key: pw.FlexColumnWidth(e.value),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: pw.BoxDecoration(color: _c(d.colorOf(InvoiceColorPart.tableHead))),
        children: _cols([
          _cell('#', head: true, headText: _c(d.colorOf(InvoiceColorPart.tableHeadText))),
          _cell(L.colProduct, head: true, headText: _c(d.colorOf(InvoiceColorPart.tableHeadText))),
          _cell(L.colQty, head: true, headText: _c(d.colorOf(InvoiceColorPart.tableHeadText))),
          _cell(L.colUnitPrice, head: true, headText: _c(d.colorOf(InvoiceColorPart.tableHeadText))),
          _cell(L.colDiscount, head: true, headText: _c(d.colorOf(InvoiceColorPart.tableHeadText))),
          _cell(L.colTotal, head: true, headText: _c(d.colorOf(InvoiceColorPart.tableHeadText))),
        ]),
      ),
      for (var i = 0; i < doc.items.length; i++)
        pw.TableRow(children: _cols([
          _cell('${i + 1}'),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            child: pw.Row(children: [
              if (images != null &&
                  doc.items[i].productId.isNotEmpty &&
                  images[doc.items[i].productId] != null) ...[
                pw.Image(pw.MemoryImage(images[doc.items[i].productId]!),
                    width: 18, height: 18),
                pw.SizedBox(width: 5),
              ],
              pw.Expanded(
                child: _tx(doc.items[i].description,
                    style: const pw.TextStyle(fontSize: 9.5)),
              ),
            ]),
          ),
          _cell(doc.items[i].quantityText),
          _cell(_money(doc.items[i].unitPrice)),
          _cell(doc.items[i].discount > 0 ? _money(doc.items[i].discount) : '-'),
          _cell(_money(doc.items[i].total)),
        ])),
    ],
  );
}

pw.Widget _cell(String t, {bool head = false, bool left = false, PdfColor? headText}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 3),
      child: _tx(t,
          textAlign: left ? pw.TextAlign.left : pw.TextAlign.center,
          style: pw.TextStyle(
            color: head ? (headText ?? PdfColors.white) : PdfColors.black,
            fontWeight: head ? pw.FontWeight.bold : pw.FontWeight.normal,
            fontSize: 9.5,
          )),
    );

pw.Widget _paperTotalsAndSignature(InvoiceDoc doc, InvoiceDesignPreset d) {
  final L = InvoiceLabels.current();
  final text = _c(d.textColor);
  final secondary = _c(d.secondaryTextColor);
  final panel = _c(d.panelColor);

  pw.Widget totRow(String label, String value,
      {bool strong = false, bool highlight = false, String currency = ''}) {
    final size = strong || highlight ? 11.0 : 9.5;
    final color = highlight ? _c(d.colorOf(InvoiceColorPart.totalText)) : text;
    final weight =
        (strong || highlight) ? pw.FontWeight.bold : pw.FontWeight.normal;
    return pw.Container(
      color: highlight ? _c(d.colorOf(InvoiceColorPart.total)) : null,
      padding: const pw.EdgeInsets.symmetric(vertical: 7, horizontal: 10),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _tx(label,
              style: pw.TextStyle(
                  color: color, fontWeight: weight, fontSize: size)),
          pw.Flexible(
            child: pw.RichText(
              textAlign: _endAlign,
              textDirection: _dirOf('$value$currency'),
              text: pw.TextSpan(
                text: value,
                style: pw.TextStyle(
                    color: color, fontWeight: weight, fontSize: size),
                children: [
                  if (currency.isNotEmpty)
                    pw.TextSpan(
                        text: ' $currency',
                        style: pw.TextStyle(
                            color: color,
                            fontWeight: pw.FontWeight.normal,
                            fontSize: size - 2)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(
        flex: 4,
        child: pw.Column(children: [
          pw.Container(
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _c(d.colorOf(InvoiceColorPart.borders)), width: 0.6),
                borderRadius: pw.BorderRadius.circular(6)),
            child: pw.Column(children: [
              if (!doc.isReturn) ...[
                if (doc.discount.abs() > 0.0001 ||
                    doc.tax.abs() > 0.0001) ...[
                  totRow(L.sumBefore, _money(doc.subtotal),
                      currency: doc.currencyName),
                  if (doc.discount.abs() > 0.0001)
                    totRow(L.discount, _money(doc.discount),
                        currency: doc.currencyName),
                  if (doc.tax.abs() > 0.0001)
                    totRow(L.tax, _money(doc.tax),
                        currency: doc.currencyName),
                ],
                totRow(L.grandTotal, _money(doc.total),
                    currency: doc.currencyName, highlight: true),
              ] else
                totRow(L.returnValue, _money(doc.total),
                    currency: doc.currencyName, highlight: true),
            ]),
          ),
          pw.SizedBox(height: 8),
          pw.Container(
            decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _c(d.colorOf(InvoiceColorPart.borders)), width: 0.6),
                borderRadius: pw.BorderRadius.circular(6)),
            child: pw.Column(children: [
              pw.Container(
                width: double.infinity,
                color: panel,
                padding:
                    const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                child: _tx(doc.isReturn ? L.returnDetails : L.paymentMethod,
                    style: pw.TextStyle(
                        color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 10)),
              ),
              if (!doc.isReturn) ...[
                totRow(L.paid, _money(doc.paid),
                    currency: doc.currencyName),
                totRow(L.remaining, _money(doc.balance),
                    currency: doc.currencyName, strong: doc.balance > 0),
              ] else ...[
                totRow(L.originalInvoice,
                    doc.originalInvoice.isEmpty ? '-' : doc.originalInvoice),
                if (doc.notes.isNotEmpty) totRow(L.reason, doc.notes),
              ],
              for (final p in doc.payments)
                totRow(
                    p.accountName.isNotEmpty ? p.accountName : L.payment,
                    _money(p.amount),
                    currency: p.currency.isEmpty
                    ? doc.currencyName
                    : p.currencyText(cf.currencyName, _money)),
            ]),
          ),
        ]),
      ),
      pw.SizedBox(width: 12),
      pw.Expanded(
        flex: 5,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (d.showQR)
              pw.Container(
                height: _sideBoxHeight,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: _c(d.colorOf(InvoiceColorPart.borders)), width: 0.6),
                    borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Row(children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      mainAxisAlignment: pw.MainAxisAlignment.center,
                      children: [
                        _tx(L.viewInvoice,
                            style: pw.TextStyle(
                                color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 10)),
                        pw.SizedBox(height: 4),
                        _tx(L.scanHint,
                            style:
                                pw.TextStyle(color: secondary, fontSize: 8.5)),
                      ],
                    ),
                  ),
                  pw.SizedBox(width: 6),
                  _code(doc, 112, 38),
                ]),
              ),
            // Notes: right under the QR box, the same size (owner 14-12).
            if (d.showNotes) ...[
              if (d.showQR) pw.SizedBox(height: 8),
              pw.Container(
                width: double.infinity,
                constraints: const pw.BoxConstraints(minHeight: _sideBoxHeight),
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: _c(d.colorOf(InvoiceColorPart.borders)), width: 0.6),
                    borderRadius: pw.BorderRadius.circular(6)),
                child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _tx(L.notes,
                          style: pw.TextStyle(
                              color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 10)),
                      pw.SizedBox(height: 4),
                      _tx(doc.notes.isNotEmpty ? doc.notes : d.notesText,
                          style:
                              pw.TextStyle(color: secondary, fontSize: 8.5)),
                    ]),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

/// Height shared by the QR box and the notes box under it.
const double _sideBoxHeight = 82;

/// Bottom of the sheet, like a real voucher: the footer line and, under it
/// on the last page, the signature box and the stamp box — each its own
/// box (owner 14-12). The space is kept on every page so the table breaks
/// at the same place on all of them.
pw.Widget _paperFooter(pw.Context ctx, InvoiceDesignPreset d) {
  final boxes = d.showSignature || d.showStamp;
  if (!d.showFooter && !boxes) return pw.SizedBox();
  final L = InvoiceLabels.current();
  final primary = _c(d.primaryColor);
  final secondary = _c(d.secondaryTextColor);
  final panel = _c(d.panelColor);
  final line = _c(d.colorOf(InvoiceColorPart.borders));
  final last = ctx.pageNumber == ctx.pagesCount;
  const gap = 12.0;
  const bodyH = 58.0; // the boxes keep their size (owner 21-12)
  final boxW = (PdfPageFormat.a4.width - 48 - gap) / 2;

  pw.Widget voucher(String label, Uint8List? bytes, double rx, double ry,
      double rw,
      {bool signLine = false}) {
    final r = invoiceSignatureRect(boxW, bodyH, rx, ry, rw);
    final imgW = r.width, left = r.left, top = r.top;
    return pw.Container(
      width: boxW,
      decoration: pw.BoxDecoration(
          border: pw.Border.all(color: line, width: 0.6),
          borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            margin: const pw.EdgeInsets.all(0.6),
            decoration: pw.BoxDecoration(
                color: panel,
                borderRadius: const pw.BorderRadius.vertical(
                    top: pw.Radius.circular(5.4))),
            padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 10),
            child: _tx(label,
                style: pw.TextStyle(
                    color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 9.5)),
          ),
          pw.SizedBox(
            height: bodyH,
            child: pw.Stack(children: [
              if (signLine)
                pw.Positioned(
                  left: 22,
                  right: 22,
                  bottom: 11,
                  child: pw.Container(height: 0.6, color: _c(0xFFB9AEB2)),
                ),
              if (bytes != null)
                pw.Positioned(
                  left: left,
                  top: top,
                  child: pw.Image(pw.MemoryImage(bytes),
                      width: imgW,
                      height: r.height,
                      fit: pw.BoxFit.contain,
                      alignment: pw.Alignment.topLeft),
                ),
            ]),
          ),
        ],
      ),
    );
  }

  final height = (d.showFooter ? 28.0 : 0.0) + (boxes ? bodyH + 30 : 0.0) + 4;
  return pw.SizedBox(
    height: height,
    child: pw.Column(
      mainAxisAlignment: pw.MainAxisAlignment.end,
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (d.showFooter) ...[
          pw.Container(height: 1.2, color: primary),
          pw.SizedBox(height: 4),
          pw.SizedBox(
            height: 14,
            child: pw.Center(
              child: d.footerText.trim().isEmpty
                  ? pw.SizedBox()
                  : _fitted(_tx(d.footerText,
                          style: pw.TextStyle(color: secondary, fontSize: 8.5)),
                    ),
            ),
          ),
        ],
        if (boxes && last) ...[
          pw.SizedBox(height: 6),
          pw.Row(
            mainAxisAlignment: d.showSignature && d.showStamp
                ? pw.MainAxisAlignment.spaceBetween
                : pw.MainAxisAlignment.end,
            children: [
              if (d.showSignature)
                voucher(L.signature, d.signatureBytes, d.sigX, d.sigY, d.sigW,
                    signLine: true),
              if (d.showStamp)
                voucher(L.stamp, d.stampBytes, d.stampX, d.stampY, d.stampW),
            ],
          ),
        ] else if (boxes)
          pw.SizedBox(height: bodyH + 26),
      ],
    ),
  );
}

// ── Thermal (80 / 58) — auto length ──────────────────────────────────

double _thermalHeight(
    InvoiceDoc doc, InvoiceDesignPreset d, double width, bool narrow) {
  final fs = d.fontSizeScale;
  final usable = width - 20;
  final baseFont = narrow ? 8.0 : 8.5;
  double lines(String s) {
    if (s.isEmpty) return 1;
    final perLine = (usable / (baseFont * 0.58)).floor().clamp(6, 200);
    return (s.length / perLine).ceilToDouble().clamp(1, 6);
  }

  var h = 6.0; // top bar
  h += 42 * fs; // header logo + brand
  h += 22 * fs; // number/title
  h += 12;
  var infoRows = 2 +
      (doc.branch.isNotEmpty ? 1 : 0) +
      (doc.cashier.isNotEmpty ? 1 : 0) +
      (doc.partyName.isNotEmpty && d.showCustomer ? 1 : 0);
  h += infoRows * 15;
  h += 14; // divider
  h += 18; // items header
  for (final it in doc.items) {
    h += 18 + (lines(it.description) - 1) * 12; // one table row
  }
  h += 12;
  h += 150 + doc.payments.length * 15; // totals + payment boxes
  if (d.showQR) h += 80;
  final note = d.receiptNote(doc.notes, isReturn: doc.isReturn);
  if (note.isNotEmpty) {
    final perLine = (usable / (baseFont * 0.5)).floor().clamp(6, 200);
    final noteLines = note.split('\n').fold<int>(
        0, (n, part) => n + (part.length / perLine).ceil().clamp(1, 60));
    h += 32 + noteLines * 12;
  }
  if (d.receiptPhone.isNotEmpty) h += 11 * fs;
  h += 14; // bottom bar
  h += 40; // safety
  // Generous margin so nothing is ever clipped; MultiPage still paginates as a
  // final guarantee (never loses a product).
  return h * 1.25 + 60;
}

pw.Widget _thermal(InvoiceDoc doc, InvoiceDesignPreset d,
        {required bool narrow}) =>
    pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: _thermalParts(doc, d, narrow: narrow),
    );

List<pw.Widget> _thermalParts(InvoiceDoc doc, InvoiceDesignPreset d,
    {required bool narrow}) {
  final primary = _c(d.primaryColor);
  final text = _c(d.textColor);
  final secondary = _c(d.secondaryTextColor);
  final title = doc.titleFor(d);
  final baseFont = narrow ? 8.0 : 8.5;
  final L = InvoiceLabels.current();
  final line = _c(d.colorOf(InvoiceColorPart.borders));

  // ── Items: a real table — المنتج · الكمية · السعر · الإجمالي — in the
  // direction of the language. Every value stays on ONE line inside its
  // cell: when it is too wide the writing gets smaller until it fits
  // (owner 14-12). Only a very long product name, which would become too
  // small to read, goes to a second line at the smallest readable size.
  final flex = narrow ? const [4.3, 1.7, 2.6, 2.8] : const [4.7, 1.7, 2.7, 3.0];
  final nameLimit = narrow ? 22 : 30;
  final startAlign = _rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft;

  pw.Widget fit(String t,
          {bool head = false,
          bool bold = false,
          pw.Alignment align = pw.Alignment.center,
          pw.TextDirection? dir}) =>
      pw.Container(
        alignment: align,
        padding: pw.EdgeInsets.symmetric(vertical: head ? 4 : 3.5, horizontal: 2.5),
        child: _fitted(_tx(t.trim().isEmpty ? '-' : t,
              textDirection: dir,
              style: pw.TextStyle(
                  color: head ? _c(d.colorOf(InvoiceColorPart.tableHeadText)) : text,
                  fontWeight:
                      head || bold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  fontSize: baseFont)),
        ),
      );

  pw.Widget name(String t) => t.length <= nameLimit
      ? fit(t, bold: true, align: startAlign)
      : pw.Container(
          alignment: startAlign,
          padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 2.5),
          child: _tx(t,
              style: pw.TextStyle(
                  color: text,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: baseFont * .72)),
        );

  final itemsTable = pw.Table(
    border: pw.TableBorder.all(color: line, width: 0.5),
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    columnWidths: {
      for (final e in _cols(flex).asMap().entries)
        e.key: pw.FlexColumnWidth(e.value),
    },
    children: [
      pw.TableRow(
        decoration: pw.BoxDecoration(color: _c(d.colorOf(InvoiceColorPart.tableHead))),
        children: _cols([
          fit(L.colProduct, head: true),
          fit(L.colQty, head: true),
          fit(L.colPrice, head: true),
          fit(L.colTotal, head: true),
        ]),
      ),
      for (final it in doc.items)
        pw.TableRow(
          children: _cols([
            name(it.description),
            fit(it.quantityText, dir: pw.TextDirection.ltr),
            fit(_money(it.unitPrice), dir: pw.TextDirection.ltr),
            fit(_money(it.total), bold: true, dir: pw.TextDirection.ltr),
          ]),
        ),
    ],
  );

  pw.Widget hair() => pw.Container(height: 0.5, color: line);
  final hasAdjust = doc.discount.abs() > 0.0001 || doc.tax.abs() > 0.0001;

  pw.Widget row(String label, String value,
      {bool strong = false,
      int color = 0,
      String currency = '',
      double pad = 0,
      bool wrap = false}) {
    final size = strong ? baseFont + 1.5 : baseFont;
    final col = color == 0 ? text : PdfColor.fromInt(color);
    final weight = strong ? pw.FontWeight.bold : pw.FontWeight.normal;
    final shown = pw.RichText(
      textAlign: _endAlign,
      textDirection: _dirOf('$value$currency'),
      text: pw.TextSpan(
        text: value,
        style: pw.TextStyle(color: col, fontWeight: weight, fontSize: size),
        children: [
          if (currency.isNotEmpty)
            pw.TextSpan(
                text: ' $currency',
                style: pw.TextStyle(
                    color: col,
                    fontWeight: pw.FontWeight.normal,
                    fontSize: size - 2)),
        ],
      ),
    );
    return pw.Padding(
      padding: pw.EdgeInsets.symmetric(vertical: 3, horizontal: pad),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          _tx(label,
              style: pw.TextStyle(color: secondary, fontSize: baseFont)),
          pw.SizedBox(width: 6),
          // One line: an amount too wide for the paper gets smaller, it
          // never drops to a second line. Free writing (a reason) wraps.
          pw.Flexible(
            // (Nothing to fit when there is nothing written.)
            child: wrap || '$value$currency'.trim().isEmpty
                ? shown
                : _fitted(shown),
          ),
        ],
      ),
    );
  }

  pw.Widget divider() => pw.Container(
      height: 0.6,
      color: _c(d.colorOf(InvoiceColorPart.borders)),
      margin: const pw.EdgeInsets.symmetric(vertical: 4));

  return [
      pw.Container(height: 4, color: primary),
      pw.SizedBox(height: 8),
      pw.Row(children: [
        _logoOrBrand(d, 26),
        pw.SizedBox(width: 8),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              _tx(d.brandName,
                  style: pw.TextStyle(
                      color: text, fontWeight: pw.FontWeight.bold, fontSize: 15)),
              if (d.showCompanyInfo)
                _tx(d.companyName,
                    style: pw.TextStyle(color: secondary, fontSize: 7.5)),
              if (d.receiptPhone.isNotEmpty)
                _tx(d.receiptPhone,
                    textDirection: pw.TextDirection.ltr,
                    style: pw.TextStyle(
                        color: secondary, fontWeight: pw.FontWeight.bold, fontSize: 8)),
            ],
          ),
        ),
      ]),
      pw.SizedBox(height: 6),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Flexible(
              child: _tx(doc.number,
                  style: pw.TextStyle(color: secondary, fontSize: 8))),
          _tx(title,
              style: pw.TextStyle(
                  color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: 13)),
        ],
      ),
      divider(),
      row(L.date, _date(doc.date, doc.dateRaw)),
      if (_time(doc.date).isNotEmpty) row(L.time, _time(doc.date)),
      if (doc.branch.isNotEmpty) row(L.branch, doc.branch),
      if (doc.cashier.isNotEmpty)
        row(L.cashierFor(doc.cashierRole), doc.cashier),
      if (d.showCustomer && doc.partyName.isNotEmpty)
        row(doc.isPurchase ? L.supplier : L.customer, doc.partyName, wrap: true),
      if (doc.isReturn && doc.originalInvoice.isNotEmpty)
        row(L.originalInvoice, doc.originalInvoice),
      divider(),
      itemsTable,
      pw.SizedBox(height: 6),
      // Totals: what was added up, then the amount to pay in one band.
      pw.Container(
        decoration: pw.BoxDecoration(
            border: pw.Border.all(color: line, width: 0.6)),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (!doc.isReturn && hasAdjust) ...[
              row(L.subtotal, _money(doc.subtotal),
                  currency: doc.currencyName, pad: 7),
              if (doc.discount.abs() > 0.0001) ...[
                hair(),
                row(L.discountShort, _money(doc.discount),
                    currency: doc.currencyName, pad: 7),
              ],
              if (doc.tax.abs() > 0.0001) ...[
                hair(),
                row(L.tax, _money(doc.tax),
                    currency: doc.currencyName, pad: 7),
              ],
            ],
            pw.Container(
              color: _c(d.colorOf(InvoiceColorPart.total)),
              padding:
                  const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 7),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  _tx(doc.isReturn ? L.returnValue : L.grandTotal,
                      style: pw.TextStyle(
                          color: _c(d.colorOf(InvoiceColorPart.totalText)),
                          fontWeight: pw.FontWeight.bold,
                          fontSize: baseFont + 2)),
                  pw.SizedBox(width: 6),
                  pw.Flexible(
                    child: _fitted(pw.RichText(
                        textDirection: _dirOf(doc.currencyName),
                        text: pw.TextSpan(
                          text: _money(doc.total),
                          style: pw.TextStyle(
                              color: _c(d.colorOf(InvoiceColorPart.totalText)),
                              fontWeight: pw.FontWeight.bold,
                              fontSize: baseFont + 3.5),
                          children: [
                            if (doc.currencyName.isNotEmpty)
                              pw.TextSpan(
                                  text: ' ${doc.currencyName}',
                                  style: pw.TextStyle(
                                      color: _c(d.colorOf(InvoiceColorPart.totalText)),
                                      fontWeight: pw.FontWeight.normal,
                                      fontSize: baseFont)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      pw.SizedBox(height: 5),
      // Payment: its own box with a title line, one line per fact.
      pw.Container(
        decoration: pw.BoxDecoration(
            border: pw.Border.all(color: line, width: 0.6)),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              decoration: pw.BoxDecoration(
                  border: pw.Border(
                      bottom: pw.BorderSide(color: _c(d.colorOf(InvoiceColorPart.titles)), width: 1))),
              padding:
                  const pw.EdgeInsets.symmetric(vertical: 3.5, horizontal: 7),
              child: pw.Center(
                child: _tx(doc.isReturn ? L.returnDetails : L.paymentMethod,
                    style: pw.TextStyle(
                        color: _c(d.colorOf(InvoiceColorPart.titles)),
                        fontWeight: pw.FontWeight.bold,
                        fontSize: baseFont + .5)),
              ),
            ),
            if (!doc.isReturn) ...[
              row(L.paidShort, _money(doc.paid),
                  currency: doc.currencyName, pad: 7),
              hair(),
              row(L.remaining, _money(doc.balance),
                  currency: doc.currencyName,
                  strong: doc.balance > 0,
                  color: d.colorOf(InvoiceColorPart.titles),
                  pad: 7),
            ] else ...[
              if (doc.originalInvoice.isNotEmpty)
                row(L.originalInvoice, doc.originalInvoice, pad: 7),
              if (doc.notes.isNotEmpty) ...[
                if (doc.originalInvoice.isNotEmpty) hair(),
                row(L.reason, doc.notes, pad: 7, wrap: true),
              ],
            ],
            for (final p in doc.payments) ...[
              hair(),
              row(p.accountName.isNotEmpty ? p.accountName : L.payment,
                  _money(p.amount),
                  currency: p.currency.isEmpty
                    ? doc.currencyName
                    : p.currencyText(cf.currencyName, _money),
                  pad: 7),
            ],
          ],
        ),
      ),
      if (d.receiptNote(doc.notes, isReturn: doc.isReturn).isNotEmpty) ...[
        pw.SizedBox(height: 5),
        pw.Container(
          decoration: pw.BoxDecoration(border: pw.Border.all(color: line, width: .6)),
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 7),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _tx(L.notes,
                  style: pw.TextStyle(
                      color: _c(d.colorOf(InvoiceColorPart.titles)), fontWeight: pw.FontWeight.bold, fontSize: baseFont + .5)),
              pw.SizedBox(height: 2),
              _tx(d.receiptNote(doc.notes, isReturn: doc.isReturn),
                  style: pw.TextStyle(color: text, fontSize: baseFont - .5)),
            ],
          ),
        ),
      ],
      if (d.showQR) ...[
        pw.SizedBox(height: 8),
        pw.Center(child: _code(doc, narrow ? 112 : 140, narrow ? 30 : 34)),
        pw.SizedBox(height: 2),
        pw.Center(
          child: _tx(L.scanHint,
              style: pw.TextStyle(color: secondary, fontSize: 7.5)),
        ),
      ],
      pw.SizedBox(height: 6),
      pw.Container(height: 4, color: primary),
  ];
}
