import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:barcode/barcode.dart';
import '../../../../shared/widgets/invoice_amount.dart';

import '../../../../core/utils/currency_formatter.dart' as cf;
import '../../data/invoice_design_models.dart';
import '../../data/invoice_doc.dart';
import '../../data/invoice_labels.dart';
import '../../../../core/utils/time_format.dart';
import '../../../../core/utils/document_number.dart';

/// Live preview of an invoice in the Business design language, matching the
/// PDF templates. Consumes the SAME [InvoiceDoc] as the PDF builders so the
/// preview and every export path are identical.
///
/// The signature/stamp can be dragged AND pinched to resize when
/// [onSignatureChange]/[onStampChange] are supplied (editor live positioning).
class InvoicePreviewCard extends StatelessWidget {
  final Map<String, dynamic> invoice;
  final InvoiceDesignPreset design;
  final bool isPurchase;
  final bool interactive;
  final void Function(double x, double y, double w)? onSignatureChange;
  final void Function(double x, double y, double w)? onStampChange;

  /// Design editor: a part of the invoice was tapped on the preview.
  final void Function(InvoiceColorPart part)? onColorPart;

  const InvoicePreviewCard({
    super.key,
    required this.invoice,
    required this.design,
    required this.isPurchase,
    this.interactive = false,
    this.onSignatureChange,
    this.onStampChange,
    this.onColorPart,
  });

  Color get _primary => Color(design.primaryColor);
  Color get _panel => Color(design.panelColor);
  Color get _text => Color(design.textColor);
  Color get _secondary => Color(design.secondaryTextColor);
  Color get _title => Color(design.colorOf(InvoiceColorPart.titles));
  Color get _tableHead => Color(design.colorOf(InvoiceColorPart.tableHead));
  Color get _tableHeadText => Color(design.colorOf(InvoiceColorPart.tableHeadText));
  Color get _total => Color(design.colorOf(InvoiceColorPart.total));
  Color get _totalText => Color(design.colorOf(InvoiceColorPart.totalText));
  Color get _border => Color(design.colorOf(InvoiceColorPart.borders));

  /// In the design editor: [child] is the [part] of the invoice the
  /// merchant colours by tapping it on the live preview (owner 21-12).
  Widget _mark(InvoiceColorPart part, Widget child) => onColorPart == null
      ? child
      : MetaData(metaData: part, behavior: HitTestBehavior.opaque, child: child);

  Widget _markIf(bool yes, InvoiceColorPart part, Widget child) => yes ? _mark(part, child) : child;

  /// A bar or a line of the design's main colour.
  Widget _bar(double height) => _mark(InvoiceColorPart.bars, Container(height: height, color: _primary));

  bool get _isThermal => design.templateId.contains('thermal');
  bool get _narrow => design.templateId.endsWith('thermal58');

  @override
  Widget build(BuildContext context) {
    final doc = InvoiceDoc.from(invoice);
    final sheet = Container(
      color: Colors.white,
      padding: EdgeInsets.all(_isThermal ? 8 : 16),
      child: _isThermal ? _thermal(doc) : _paper(doc),
    );
    if (onColorPart == null) return sheet;
    return Builder(
      builder: (context) => GestureDetector(
        key: const Key('invoice-color-tap'),
        behavior: HitTestBehavior.translucent,
        onTapUp: (d) {
          final box = context.findRenderObject();
          if (box is! RenderBox) return;
          final part = invoiceColorPartAt(box, d.localPosition);
          if (part != null) onColorPart!(part);
        },
        child: sheet,
      ),
    );
  }

  /// The coloured part of the invoice under [at]. A thin bar is hard to
  /// hit: a tap in the empty space right beside one takes it.
  static InvoiceColorPart? invoiceColorPartAt(RenderBox sheet, Offset at) {
    InvoiceColorPart? under(Offset p) {
      final result = BoxHitTestResult();
      sheet.hitTest(result, position: p);
      for (final e in result.path) {
        final t = e.target;
        if (t is RenderMetaData && t.metaData is InvoiceColorPart) return t.metaData as InvoiceColorPart;
      }
      return null;
    }

    final exact = under(at);
    if (exact != null) return exact;
    for (final dy in const [-4.0, 4.0, -8.0, 8.0]) {
      if (under(at + Offset(0, dy)) == InvoiceColorPart.bars) return InvoiceColorPart.bars;
    }
    return null;
  }

  TextStyle _t(double size,
          {Color? color, FontWeight weight = FontWeight.w500}) =>
      TextStyle(
          fontFamily: 'Cairo',
          fontSize: size * design.fontSizeScale,
          color: color ?? _text,
          height: 1.25,
          fontWeight: weight);

  String _money(double v) => cf.fmtNum(v);

  Widget _logo(double size) {
    if (design.showLogo && design.logoBytes != null) {
      return Image.memory(design.logoBytes!,
          width: size, height: size, fit: BoxFit.contain);
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: _primary, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: Text(
        design.brandName.isNotEmpty ? design.brandName[0] : 'F',
        style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: size * 0.5,
            fontFamily: 'Cairo'),
      ),
    );
  }

  /// The invoice's barcode, as it prints (owner 21-12).
  Widget _code(double width, double height) {
    final full = invoice['invoice_number'] ?? invoice['return_number'];
    final data = documentBarcode(full);
    final number = shortDocumentNumber(full);
    return Container(
      key: const Key('invoice-barcode'),
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        CustomPaint(
          size: Size(width, height),
          painter: InvoiceBarcodePainter(data.isEmpty ? 'FYONA' : data),
        ),
        if (number.isNotEmpty)
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(number,
                style: const TextStyle(
                    fontSize: 7.5, color: Colors.black, height: 1.3)),
          ),
      ]),
    );
  }

  String _date(InvoiceDoc doc) {
    final dt = doc.date;
    if (dt == null) return doc.dateRaw;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}/${two(dt.month)}/${two(dt.day)}';
  }

  // ── Paper (A4) ─────────────────────────────────────────────────────

  Widget _paper(InvoiceDoc doc) {
    final title = doc.titleFor(design);
    final L = InvoiceLabels.current();

    Widget infoBox(String label, List<Widget> lines) => Expanded(
          child: _mark(InvoiceColorPart.boxes, Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _panel,
              border: Border.all(color: _border),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style:
                        _t(11, color: _title, weight: FontWeight.w800)),
                const SizedBox(height: 5),
                ...lines,
              ],
            ),
          )),
        );

    Widget totRow(String l, String v,
            {bool strong = false, bool highlight = false, String currency = ''}) =>
        _markIf(highlight, InvoiceColorPart.total, Container(
          color: highlight ? _total : Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
          child: Row(children: [
            Expanded(
              child: Text(l,
                  style: _t(strong || highlight ? 11.5 : 10,
                      color: highlight ? _totalText : _text,
                      weight: strong || highlight
                          ? FontWeight.w800
                          : FontWeight.w500)),
            ),
            Expanded(
              child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.center, child: Text.rich(
                TextSpan(
                  text: v,
                  children: [
                    if (currency.isNotEmpty)
                      TextSpan(
                          text: ' $currency',
                          style: _t((strong || highlight ? 11.5 : 10) - 2.5,
                              color: (highlight ? _totalText : _text)
                                  .withAlpha(200),
                              weight: FontWeight.w600)),
                  ],
                ),
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                style: _t(strong || highlight ? 11.5 : 10,
                    color: highlight ? _totalText : _text,
                    weight:
                        strong || highlight ? FontWeight.w800 : FontWeight.w500),
              )),
            ),
          ]),
        ));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bar(6),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Row(children: [
                _logo(36),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(design.brandName,
                          style: _t(22, weight: FontWeight.w900)),
                      if (design.showCompanyInfo)
                        Text(
                            '${design.companyName} - ${design.companyAddress}',
                            style: _t(9, color: _secondary)),
                    ],
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _mark(InvoiceColorPart.text, Text(title, style: _t(22, weight: FontWeight.w900))),
                  const SizedBox(height: 4),
                  _mark(InvoiceColorPart.titles, Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: _title.withAlpha(26),
                        borderRadius: BorderRadius.circular(6)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(doc.number,
                          style: _t(11, color: _title, weight: FontWeight.w700)),
                    ),
                  )),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _bar(1.4),
        const SizedBox(height: 12),
        // The same width AND height for the three boxes (owner 14-12).
        IntrinsicHeight(child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (design.showCustomer)
              infoBox(doc.isPurchase ? L.supplierInfo : L.customerInfo, [
                Text(doc.partyName.isEmpty ? '-' : doc.partyName,
                    style: _t(11, weight: FontWeight.w700)),
                if (doc.partyPhone.isNotEmpty)
                  Text(doc.partyPhone, style: _t(9, color: _secondary)),
              ]),
            if (design.showCustomer) const SizedBox(width: 10),
            infoBox(L.invoiceInfo, [
              Text('${L.date}: ${_date(doc)}', style: _t(10)),
              if (doc.branch.isNotEmpty)
                Text('${L.branch}: ${doc.branch}', style: _t(10)),
              if (doc.cashier.isNotEmpty)
                Text('${L.cashierFor(doc.cashierRole)}: ${doc.cashier}', style: _t(10)),
              if (doc.isReturn && doc.originalInvoice.isNotEmpty)
                Text('${L.originalInvoice}: ${doc.originalInvoice}', style: _t(10)),
            ]),
            if (design.showCompanyInfo) ...[
              const SizedBox(width: 10),
              infoBox(L.storeInfo, [
                Text(design.companyName,
                    style: _t(11, weight: FontWeight.w700)),
                Text(design.companyPhone, style: _t(10, color: _secondary)),
              ]),
            ],
          ],
        )),
        const SizedBox(height: 12),
        _paperTable(doc),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 4,
              child: Column(children: [
                Container(
                  decoration: BoxDecoration(
                      border: Border.all(color: _border),
                      borderRadius: BorderRadius.circular(8)),
                  child: Column(children: [
                    if (!doc.isReturn) ...[
                      // No discount/tax → hide those fields AND the subtotal;
                      // show only the total (then paid/remaining below).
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
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                      border: Border.all(color: _border),
                      borderRadius: BorderRadius.circular(8)),
                  child: Column(children: [
                    _mark(InvoiceColorPart.boxes, Container(
                      width: double.infinity,
                      color: _panel,
                      padding: const EdgeInsets.symmetric(
                          vertical: 6, horizontal: 10),
                      child: Text(doc.isReturn ? L.returnDetails : L.paymentMethod,
                          style: _t(11,
                              color: _title, weight: FontWeight.w800)),
                    )),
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
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (design.showQR)
                    _boxed(
                      height: _sideBox,
                      Row(children: [
                         Expanded(
                           child: Column(
                             crossAxisAlignment: CrossAxisAlignment.start,
                             mainAxisAlignment: MainAxisAlignment.center,
                             children: [
                               Text(L.viewInvoice,
                                   style: _t(11,
                                       color: _title,
                                       weight: FontWeight.w800)),
                               const SizedBox(height: 4),
                               Text(L.scanHint,
                                   style: _t(9, color: _secondary)),
                             ],
                           ),
                         ),
                         const SizedBox(width: 6),
                        _code(112, 38),
                      ]),
                    ),
                  // Notes: right under the QR box, the same size.
                  if (design.showNotes) ...[
                    if (design.showQR) const SizedBox(height: 8),
                    _boxed(
                      minHeight: _sideBox,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(L.notes,
                              style: _t(11,
                                  color: _title, weight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(
                              doc.notes.isNotEmpty
                                  ? doc.notes
                                  : design.notesText,
                              style: _t(9, color: _secondary)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (design.showFooter) ...[
          const SizedBox(height: 14),
          _bar(1.4),
          const SizedBox(height: 6),
          Center(child: Text(design.footerText, style: _t(9, color: _secondary))),
        ],
        // Bottom of the sheet, under the footer: the signature box and the
        // stamp box, each on its own — like a real voucher (owner 14-12).
        if (design.showSignature || design.showStamp) ...[
          const SizedBox(height: 10),
          _signatureArea(),
        ],
      ],
    );
  }

  static const double _sideBox = 84;

  // ── Thermal (80 / 58) ──────────────────────────────────────────────

  Widget _thermal(InvoiceDoc doc) {
    final L = InvoiceLabels.current();
    final title = doc.titleFor(design);
    final base = _narrow ? 8.0 : 9.0;

    final line = _border;
    Widget row(String l, String v,
        {bool strong = false,
        Color? c,
        String currency = '',
        double pad = 0,
        bool wrap = false}) {
      final shown = Text.rich(
        TextSpan(
          text: v,
          children: [
            if (currency.isNotEmpty)
              TextSpan(
                  text: ' $currency',
                  style: _t((strong ? base + 2 : base) - 2,
                      color: (c ?? _text).withAlpha(200),
                      weight: FontWeight.w600)),
          ],
        ),
        textAlign: TextAlign.end,
        style: _t(strong ? base + 2 : base,
            color: c ?? _text,
            weight: strong ? FontWeight.w800 : FontWeight.w500),
      );
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 3, horizontal: pad),
        child: Row(children: [
          Text(l, style: _t(base, color: _secondary)),
          const SizedBox(width: 8),
          // One line: an amount too wide gets smaller, it never drops to a
          // second line (same as the printed receipt). Free writing wraps.
          Expanded(
            child: wrap
                ? shown
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: shown),
          ),
        ]),
      );
    }

    Widget hair() => Container(height: 0.5, color: line);
    final hasAdjust = doc.discount.abs() > 0.0001 || doc.tax.abs() > 0.0001;

    // Items table: المنتج · الكمية · السعر · الإجمالي, in the direction of
    // the language; every value on one line inside its cell, shrinking to
    // fit (the twin of the printed receipt in invoice_pdf.dart).
    final nameLimit = _narrow ? 22 : 30;
    Widget fit(String t,
            {bool head = false,
            bool bold = false,
            AlignmentGeometry align = Alignment.center,
            TextDirection? dir}) =>
        Container(
          alignment: align,
          padding:
              EdgeInsets.symmetric(vertical: head ? 4 : 3.5, horizontal: 2.5),
          // A number is an [InvoiceAmount] (kept whole, shrunk to fit).
          child: dir == TextDirection.ltr
              ? InvoiceAmount(t,
                  style: _t(base,
                      weight: bold ? FontWeight.w800 : FontWeight.w500))
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(t,
                      maxLines: 1,
                      style: _t(base,
                          color: head ? _tableHeadText : _text,
                          weight: head || bold
                              ? FontWeight.w800
                              : FontWeight.w500)),
                ),
        );
    Widget name(String t) => t.length <= nameLimit
        ? fit(t, bold: true, align: AlignmentDirectional.centerStart)
        : Container(
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2.5),
            child: Text(t, style: _t(base * .72, weight: FontWeight.w800)),
          );
    final itemsTable = Table(
      key: const Key('receipt-items-table'),
      border: TableBorder.all(color: line, width: 0.5),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: _narrow
          ? const {
              0: FlexColumnWidth(4.3),
              1: FlexColumnWidth(1.7),
              2: FlexColumnWidth(2.6),
              3: FlexColumnWidth(2.8),
            }
          : const {
              0: FlexColumnWidth(4.7),
              1: FlexColumnWidth(1.7),
              2: FlexColumnWidth(2.7),
              3: FlexColumnWidth(3.0),
            },
      children: [
        TableRow(decoration: BoxDecoration(color: _tableHead), children: [
          for (final t in [L.colProduct, L.colQty, L.colPrice, L.colTotal])
            _mark(InvoiceColorPart.tableHead, fit(t, head: true)),
        ]),
        for (final it in doc.items)
          TableRow(children: [
            name(it.description),
            fit(it.quantityText, dir: TextDirection.ltr),
            fit(_money(it.unitPrice), dir: TextDirection.ltr),
            fit(_money(it.total), bold: true, dir: TextDirection.ltr),
          ]),
      ],
    );

    Widget divider() => Container(
        height: 0.6,
        color: _border,
        margin: const EdgeInsets.symmetric(vertical: 5));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bar(4),
        const SizedBox(height: 8),
        Row(children: [
          _logo(26),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(design.brandName, style: _t(15, weight: FontWeight.w900)),
                if (design.showCompanyInfo)
                  Text(design.companyName, style: _t(7.5, color: _secondary)),
                if (design.receiptPhone.isNotEmpty)
                  Text(design.receiptPhone,
                      key: const Key('receipt-phone'),
                      textDirection: TextDirection.ltr,
                      style: _t(8, color: _secondary, weight: FontWeight.w700)),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Flexible(
              child: Text(doc.number, style: _t(base, color: _secondary))),
          const Spacer(),
          _mark(InvoiceColorPart.titles, Text(title, style: _t(13, color: _title, weight: FontWeight.w900))),
        ]),
        divider(),
        row(L.date, _date(doc)),
        if (doc.date != null) row(L.time, formatClock(doc.date!)),
        if (doc.branch.isNotEmpty) row(L.branch, doc.branch),
        if (doc.cashier.isNotEmpty)
          row(L.cashierFor(doc.cashierRole), doc.cashier),
        if (design.showCustomer && doc.partyName.isNotEmpty)
          row(doc.isPurchase ? L.supplier : L.customer, doc.partyName, wrap: true),
        if (doc.isReturn && doc.originalInvoice.isNotEmpty)
          row(L.originalInvoice, doc.originalInvoice),
        divider(),
        itemsTable,
        const SizedBox(height: 6),
        // Totals: what was added up, then the amount to pay in one band.
        Container(
          decoration: BoxDecoration(border: Border.all(color: line, width: .6)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
                row(L.tax, _money(doc.tax), currency: doc.currencyName, pad: 7),
              ],
            ],
            _mark(InvoiceColorPart.total, Container(
              color: _total,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 7),
              child: Row(children: [
                Text(doc.isReturn ? L.returnValue : L.grandTotal,
                    style: _t(base + 2,
                        color: _totalText, weight: FontWeight.w800)),
                const SizedBox(width: 6),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text.rich(
                      TextSpan(
                        text: _money(doc.total),
                        children: [
                          if (doc.currencyName.isNotEmpty)
                            TextSpan(
                                text: ' ${doc.currencyName}',
                                style: _t(base,
                                    color: _totalText.withAlpha(215),
                                    weight: FontWeight.w600)),
                        ],
                      ),
                      style: _t(base + 3.5,
                          color: _totalText, weight: FontWeight.w800),
                    ),
                  ),
                ),
              ]),
            )),
          ]),
        ),
        const SizedBox(height: 5),
        // Payment: its own box with a title line, one line per fact.
        Container(
          decoration: BoxDecoration(border: Border.all(color: line, width: .6)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _mark(InvoiceColorPart.titles, Container(
              decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: _title, width: 1))),
              padding: const EdgeInsets.symmetric(vertical: 3.5, horizontal: 7),
              alignment: Alignment.center,
              child: Text(doc.isReturn ? L.returnDetails : L.paymentMethod,
                  style: _t(base + .5, color: _title, weight: FontWeight.w800)),
            )),
            if (!doc.isReturn) ...[
              row(L.paidShort, _money(doc.paid),
                  currency: doc.currencyName, pad: 7),
              hair(),
              row(L.remaining, _money(doc.balance),
                  currency: doc.currencyName,
                  strong: doc.balance > 0,
                  c: _title,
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
          ]),
        ),
        if (design.receiptNote(doc.notes, isReturn: doc.isReturn).isNotEmpty) ...[
          const SizedBox(height: 5),
          Container(
            key: const Key('receipt-notes'),
            decoration: BoxDecoration(border: Border.all(color: line, width: .6)),
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 7),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(L.notes,
                  style: _t(base + .5, color: _title, weight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(design.receiptNote(doc.notes, isReturn: doc.isReturn),
                  style: _t(base - .5, color: _text)),
            ]),
          ),
        ],
        if (design.showQR) ...[
          const SizedBox(height: 8),
          Center(child: _code(_narrow ? 112 : 140, _narrow ? 30 : 34)),
          const SizedBox(height: 2),
          Center(child: Text(L.scanHint, style: _t(8, color: _secondary))),
        ],
        const SizedBox(height: 6),
        _bar(4),
      ],
    );
  }

  // ── Items table (paper) ────────────────────────────────────────────

  Widget _paperTable(InvoiceDoc doc) {
    final L = InvoiceLabels.current();
    Widget head(String t, {int flex = 1}) => Expanded(
          flex: flex,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
            child: Text(t,
                style: _t(10.5, color: _tableHeadText, weight: FontWeight.w800)),
          ),
        );
    Widget cell(String t, {int flex = 1, TextAlign align = TextAlign.center}) =>
        Expanded(
          flex: flex,
          child: Container(
            alignment: align == TextAlign.start
                ? AlignmentDirectional.centerStart
                : (align == TextAlign.right
                    ? Alignment.centerRight
                    : Alignment.center),
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
            child: align == TextAlign.start
                ? Text(t, style: _t(10), textAlign: align)
                : InvoiceAmount(t, style: _t(10)),
          ),
        );

    return Container(
      decoration: BoxDecoration(
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(8)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        _mark(InvoiceColorPart.tableHead, Container(
          color: _tableHead,
          child: Row(children: [
            head('#', flex: 1),
            head(L.colProduct, flex: 6),
            head(L.colQty, flex: 2),
            head(L.colUnitPrice, flex: 3),
            head(L.colDiscount, flex: 2),
            head(L.colTotal, flex: 3),
          ]),
        )),
        for (var i = 0; i < doc.items.length; i++)
          Container(
            decoration: BoxDecoration(
                border: Border(top: BorderSide(color: _border, width: 0.5))),
            child: _mark(InvoiceColorPart.text, Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              cell('${i + 1}', flex: 1),
              cell(doc.items[i].description, flex: 6, align: TextAlign.start),
              cell(doc.items[i].quantityText, flex: 2),
              cell(_money(doc.items[i].unitPrice), flex: 3),
              cell(
                  doc.items[i].discount > 0
                      ? _money(doc.items[i].discount)
                      : '-',
                  flex: 2),
              cell(_money(doc.items[i].total), flex: 3),
            ])),
          ),
      ]),
    );
  }

  Widget _boxed(Widget child, {double? height, double minHeight = 0}) => Container(
        width: double.infinity,
        height: height,
        constraints: BoxConstraints(minHeight: minHeight),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            border: Border.all(color: _border),
            borderRadius: BorderRadius.circular(8)),
        child: child,
      );

  Widget _signatureArea() {
    final L = InvoiceLabels.current();
    // The box keeps its size (owner 21-12); the picture is moved and sized
    // inside it, and never leaves it.
    const h = 62.0;

    Widget voucher(String label, Uint8List? bytes, double rx, double ry,
        double rw, void Function(double, double, double)? change, Key key,
        {bool signLine = false}) {
      return Expanded(
        child: Container(
          decoration: BoxDecoration(
              border: Border.all(color: _border),
              borderRadius: BorderRadius.circular(8)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _mark(InvoiceColorPart.boxes, Container(
                color: _panel,
                padding:
                    const EdgeInsets.symmetric(vertical: 4, horizontal: 10),
                child: Text(label,
                    style: _t(10, color: _title, weight: FontWeight.w800)),
              )),
              SizedBox(
                height: h,
                child: LayoutBuilder(builder: (context, c) {
                  final w = c.maxWidth;
                  Widget? picture;
                  if (bytes != null) {
                    final r = invoiceSignatureRect(w, h, rx, ry, rw);
                    final imgW = r.width;
                    final left = r.left;
                    final top = r.top;
                    final img = Image.memory(bytes,
                        width: imgW,
                        height: r.height,
                        fit: BoxFit.contain,
                        alignment: Alignment.topLeft);
                    picture = Positioned(
                      key: key,
                      left: left,
                      top: top,
                      child: !interactive || change == null
                          ? img
                          : _SigGesture(
                              frameW: w,
                              frameH: h,
                              baseX: rx,
                              baseY: ry,
                              baseW: rw,
                              onChanged: change,
                              detailColor: _primary,
                              child: img,
                            ),
                    );
                  }
                  return Stack(children: [
                    if (signLine)
                      Positioned(
                        left: 22,
                        right: 22,
                        bottom: 11,
                        child: Container(
                            height: 0.8, color: const Color(0xFFB9AEB2)),
                      ),
                    if (picture != null) picture,
                  ]);
                }),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (design.showSignature)
          voucher(L.signature, design.signatureBytes, design.sigX, design.sigY,
              design.sigW, onSignatureChange, const ValueKey('signature'),
              signLine: true)
        else
          const Spacer(),
        const SizedBox(width: 12),
        if (design.showStamp)
          voucher(L.stamp, design.stampBytes, design.stampX, design.stampY,
              design.stampW, onStampChange, const ValueKey('stamp'))
        else
          const Spacer(),
      ],
    );
  }
}

/// Handles drag + pinch on the signature/stamp, clamped INSIDE the signature
/// frame (never larger than the frame, never outside it). Values are the same
/// [sigX]/[sigY]/[sigW] persisted by the editor.
class _SigGesture extends StatefulWidget {
  final double frameW;
  final double frameH;
  final double baseX;
  final double baseY;
  final double baseW;
  final Color detailColor;
  final void Function(double x, double y, double w) onChanged;
  final Widget child;
  const _SigGesture({
    required this.frameW,
    required this.frameH,
    required this.baseX,
    required this.baseY,
    required this.baseW,
    required this.detailColor,
    required this.onChanged,
    required this.child,
  });
  @override
  State<_SigGesture> createState() => _SigGestureState();
}

class _SigGestureState extends State<_SigGesture> {
  late double _x = widget.baseX;
  late double _y = widget.baseY;
  late double _w = widget.baseW;
  double _startW = 1.0;
  bool _dragging = false;

  @override
  void didUpdateWidget(covariant _SigGesture old) {
    super.didUpdateWidget(old);
    if (!_dragging) {
      _x = widget.baseX;
      _y = widget.baseY;
      _w = widget.baseW;
    }
  }

  void _emit(double x, double y, double w) {
    // Clamp: width never exceeds the frame (w=2 → full frame width) and the
    // element never leaves the frame.
    final nw = w.clamp(0.15, 2.2);
    final maxX = (1.0 - 0.5 * nw).clamp(0.0, 1.0);
    final maxY = (1.0 - 0.35 * nw).clamp(0.0, 1.0);
    _x = x.clamp(0.0, maxX);
    _y = y.clamp(0.0, maxY);
    _w = nw;
    widget.onChanged(_x, _y, _w);
  }

  @override
  Widget build(BuildContext context) {
    // Computer (owner 19-12): the mouse drags it, and the wheel over it
    // makes it larger or smaller — a mouse has no pinch.
    return Listener(
      onPointerSignal: (e) {
        if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
        GestureBinding.instance.pointerSignalResolver.register(e, (_) {
          _emit(_x, _y, _w * (e.scrollDelta.dy < 0 ? 1.08 : 1 / 1.08));
        });
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.move,
        child: _gesture(),
      ),
    );
  }

  Widget _gesture() {
    return GestureDetector(
      onScaleStart: (_) {
        _dragging = true;
        _startW = _w;
      },
      onScaleUpdate: (d) {
        final nx = _x + d.focalPointDelta.dx / widget.frameW;
        final ny = _y + d.focalPointDelta.dy / widget.frameH;
        _emit(nx, ny, _startW * d.scale);
      },
      onScaleEnd: (_) => _dragging = false,
      child: Container(
        decoration: BoxDecoration(
            border: Border.all(color: widget.detailColor.withAlpha(120))),
        child: widget.child,
      ),
    );
  }
}

/// Code 128 bars of [data], black on the white behind them.
class InvoiceBarcodePainter extends CustomPainter {
  InvoiceBarcodePainter(this.data);
  final String data;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = Colors.black;
    final bars = Barcode.code128()
        .make(data, width: size.width, height: size.height);
    for (final e in bars) {
      if (e is BarcodeBar && e.black) {
        canvas.drawRect(Rect.fromLTWH(e.left, e.top, e.width, e.height), paint);
      }
    }
  }

  @override
  bool shouldRepaint(InvoiceBarcodePainter old) => old.data != data;
}
