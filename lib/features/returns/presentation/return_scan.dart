import '../../invoices/presentation/widgets/invoice_qr_scan.dart';
import '../data/returns_api.dart';

/// What a barcode read inside «المرتجعات» stands for (owner 22-12): a scan
/// there is always an invoice — never a product. The sale or purchase
/// invoice to return from, or a return already made.
class ReturnScanHit {
  const ReturnScanHit.invoice(Map<String, dynamic> this.invoice) : madeReturn = null;
  const ReturnScanHit.made(Map<String, dynamic> this.madeReturn) : invoice = null;

  final Map<String, dynamic>? invoice;
  final Map<String, dynamic>? madeReturn;

  /// `sale_return` / `purchase_return`: the side the document belongs to.
  String get kind {
    final made = madeReturn;
    if (made != null) return '${made['kind'] ?? 'sale_return'}';
    return '${invoice?['invoice_type'] ?? 'sale'}' == 'purchase' ? 'purchase_return' : 'sale_return';
  }

  String get id => '${(invoice ?? madeReturn)?['id'] ?? ''}';
}

/// The document the scanned [code] names, looked up on both sides — the
/// person does not choose «مرتجع عميل» or «مرتجع مورد» first. [preferType]
/// (`sale` / `purchase`) is tried first. Null: no such invoice.
Future<ReturnScanHit?> findScannedReturnDocument(
  ReturnsApi api,
  String code, {
  String preferType = 'sale',
}) async {
  final number = invoiceNumberFromQr(code);
  if (number.isEmpty) return null;
  final types = preferType == 'purchase' ? const ['purchase', 'sale'] : const ['sale', 'purchase'];
  for (final type in types) {
    List<Map<String, dynamic>> found = const [];
    try {
      final raw = await api.searchInvoices(type, number);
      found = [
        for (final m in raw.whereType<Map>())
          {...Map<String, dynamic>.from(m), if ('${m['invoice_type'] ?? ''}'.isEmpty) 'invoice_type': type},
      ];
    } catch (_) {}
    for (final m in found) {
      if (sameInvoiceNumber(m['invoice_number'], number)) return ReturnScanHit.invoice(m);
    }
  }
  try {
    for (final m in (await api.list()).whereType<Map>()) {
      if (sameInvoiceNumber(m['return_number'], number)) {
        return ReturnScanHit.made(Map<String, dynamic>.from(m));
      }
    }
  } catch (_) {}
  // Never a guess: the exact invoice, or «الفاتورة غير موجودة».
  return null;
}
