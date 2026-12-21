/// The short, readable form of a document number for the screen and the PDF.
///
/// Device documents keep a long, globally unique number (two phones offline
/// can never collide, and the database enforces it). People see a short
/// prefix and the first 8 characters of its unique part instead:
///
///   INV-20261124-4DAF502718C45245BA5728D264E50019  →  INV-4DAF5027
///   5243e4c5-5733-4fae-b9f9-4261d37042c4 (TRF)    →  TRF-5243E4C5
///
/// The short code is part of the full number, so searching by it still finds
/// the document. Any other number (server, manual, legacy) is shown as is.
String shortDocumentNumber(Object? raw, {String? uuidPrefix}) {
  final value = '${raw ?? ''}'.trim();
  if (value.isEmpty || value == 'null') return '';
  final dated = _dated.firstMatch(value);
  // In order of creation (owner, 28-11): OPEN-208, INV-15 — known once the
  // branch's documents were read (DocumentSerials).
  final serial = dated == null ? null : DocumentSerials.of(value);
  if (serial != null) return '${dated![1]!.toUpperCase()}-$serial';
  if (dated != null) {
    return '${dated[1]!.toUpperCase()}-${dated[2]!.substring(0, 8).toUpperCase()}';
  }
  if (_uuid.hasMatch(value)) {
    final code = value.replaceAll('-', '').substring(0, 8).toUpperCase();
    return uuidPrefix == null || uuidPrefix.isEmpty ? code : '$uuidPrefix-$code';
  }
  return value;
}

final _dated = RegExp(r'^([A-Za-z]{2,5})-\d{8}-([0-9A-Fa-f]{32})$');
final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Sequential numbers of the branch's device documents, per kind (INV,
/// PUR, OPEN, RET…), in the order they were made. Read from the ledger
/// (the stored number stays the long unique one: two phones offline never
/// collide); the screens show `OPEN-208` instead of a long code.
abstract final class DocumentSerials {
  static final _of = <String, int>{};
  static final _back = <String, String>{};

  static void put(Map<String, int> serials) {
    _of
      ..clear()
      ..addAll(serials);
    _back
      ..clear()
      ..addAll({for (final e in serials.entries) '${e.key.split('-').first}-${e.value}': e.key});
  }

  static int? of(String number) => _of[number.trim().toUpperCase()];

  /// Whether [number] is a device document number not read yet.
  static bool missing(Object? number) {
    final v = '${number ?? ''}'.trim();
    return _dated.hasMatch(v) && !_of.containsKey(v.toUpperCase());
  }

  /// The full number a short one (`OPEN-208`) stands for, for search.
  static String? full(String short) => _back[short.trim().toUpperCase()];
}

/// The barcode printed on an invoice (owner 21-12): fourteen digits and
/// nothing else, so every scanner reads it — also the ones that read no QR —
/// whatever the keyboard language, and it fits a 58 mm receipt.
///
/// It is the start of the document's own unique part, written as a number:
/// «1» + the first 10 hex characters of a device document, «2» + the first
/// 8 of a transfer's. Any other number (server, manual, legacy) is printed
/// as it is.
String documentBarcode(Object? raw) {
  final value = '${raw ?? ''}'.trim();
  if (value.isEmpty || value == 'null') return '';
  final dated = _dated.firstMatch(value);
  if (dated != null) {
    final n = int.parse(dated[2]!.substring(0, 10), radix: 16);
    return '1${n.toString().padLeft(13, '0')}';
  }
  if (_uuid.hasMatch(value)) {
    final n = int.parse(value.substring(0, 8), radix: 16);
    return '2${n.toString().padLeft(13, '0')}';
  }
  return value;
}

/// What to search for after an invoice barcode was read: the piece of the
/// document's number it stands for. Anything else comes back unchanged.
String documentFromBarcode(String scanned) {
  final v = scanned.trim();
  if (!_barcode.hasMatch(v)) return v;
  final n = int.parse(v.substring(1));
  final digits = v[0] == '1' ? 10 : 8;
  if (n >= (1 << (digits * 4))) return v;
  return n.toRadixString(16).padLeft(digits, '0').toUpperCase();
}

/// Whether [scanned] is a piece [documentFromBarcode] gave back.
bool isDocumentPiece(String scanned) => _piece.hasMatch(scanned.trim());

final _barcode = RegExp(r'^[12]\d{13}$');
final _piece = RegExp(r'^([0-9A-Fa-f]{8}|[0-9A-Fa-f]{10})$');
