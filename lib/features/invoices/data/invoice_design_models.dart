import 'dart:convert';
import 'dart:typed_data';

/// Business invoice design preset — two templates: paper (A4) and thermal
/// (80mm). Completely separate from the Personal receipt-design system; stored
/// under its own SharedPreferences keys.
///
/// The same preset is applied to BOTH sale and purchase invoices; the kind
/// only changes the printed title/party labels.
double _size(Object? saved, double oldDefault, double now) {
  final v = (saved as num?)?.toDouble();
  return v == null || (v - oldDefault).abs() < 0.0005 ? now : v;
}

/// Where the signature (or stamp) picture sits inside its [w] × [h] box:
/// its size follows [rw] up to the whole box, and it stays inside the box
/// wherever it is dragged. One rule for the screen and for print.
({double left, double top, double width, double height}) invoiceSignatureRect(
    double w, double h, double rx, double ry, double rw) {
  final scale = rw.clamp(0.15, 2.2).toDouble();
  final width = (w * 0.5 * scale).clamp(10.0, w - 8).toDouble();
  final height = (h * 0.62 * scale).clamp(8.0, h - 4).toDouble();
  final left = (w * rx).clamp(4.0, w - width - 4).toDouble();
  final top = (h * ry).clamp(2.0, h - height - 2).toDouble();
  return (left: left, top: top, width: width, height: height);
}

/// The parts of an invoice the merchant colours (owner 21-12: «by the
/// invoice's own design — every bar and every box»). Each one is something
/// that is really on the sheet; tapping it on the live preview opens it.
enum InvoiceColorPart {
  bars('invColorBars'),
  titles('invColorTitles'),
  tableHead('invColorTableHead'),
  tableHeadText('invColorTableHeadText'),
  total('invColorTotal'),
  totalText('invColorTotalText'),
  boxes('invColorBoxes'),
  borders('invColorBorders'),
  text('colorText'),
  secondaryText('colorSecondaryText');

  const InvoiceColorPart(this.label);

  /// Translation key of its name.
  final String label;

  /// The small receipts have no filled boxes.
  bool on(String templateId) => this != boxes || !templateId.contains('thermal');
}

class InvoiceDesignPreset {
  /// The signature and stamp boxes keep their size (owner 21-12: a larger
  /// signature made the box grow and crowded the sheet). The picture is
  /// moved and sized INSIDE its box.
  double get signatureBoxScale => 1.0;

  /// The colour of [part] as it prints. A part never coloured by itself
  /// follows the design's main colour, as it did before 21-12.
  int colorOf(InvoiceColorPart part) => switch (part) {
        InvoiceColorPart.bars => primaryColor,
        InvoiceColorPart.titles => titleColor ?? primaryColor,
        InvoiceColorPart.tableHead => tableHeadColor ?? primaryColor,
        InvoiceColorPart.tableHeadText => tableHeadTextColor ?? 0xFFFFFFFF,
        InvoiceColorPart.total => totalColor ?? primaryColor,
        InvoiceColorPart.totalText => totalTextColor ?? 0xFFFFFFFF,
        InvoiceColorPart.boxes => panelColor,
        InvoiceColorPart.borders =>
          borderColor ?? (templateId.contains('thermal') ? 0xFFD9D0D3 : 0xFFE3DADD),
        InvoiceColorPart.text => textColor,
        InvoiceColorPart.secondaryText => secondaryTextColor,
      };

  InvoiceDesignPreset withColor(InvoiceColorPart part, int argb) {
    final c = argb | 0xFF000000; // print has no see-through colours
    return switch (part) {
      InvoiceColorPart.bars => copyWith(primaryColor: c),
      InvoiceColorPart.titles => copyWith(titleColor: c),
      InvoiceColorPart.tableHead => copyWith(tableHeadColor: c),
      InvoiceColorPart.tableHeadText => copyWith(tableHeadTextColor: c),
      InvoiceColorPart.total => copyWith(totalColor: c),
      InvoiceColorPart.totalText => copyWith(totalTextColor: c),
      InvoiceColorPart.boxes => copyWith(panelColor: c),
      InvoiceColorPart.borders => copyWith(borderColor: c),
      InvoiceColorPart.text => copyWith(textColor: c),
      InvoiceColorPart.secondaryText => copyWith(secondaryTextColor: c),
    };
  }

  /// The design's first colours again.
  InvoiceDesignPreset withDefaultColors() {
    final d = InvoiceDesignPreset(templateId: templateId);
    return copyWith(
        primaryColor: d.primaryColor,
        panelColor: d.panelColor,
        textColor: d.textColor,
        secondaryTextColor: d.secondaryTextColor,
        clearPartColors: true);
  }

  // Parts coloured on their own (null: they follow [primaryColor]).
  final int? titleColor;
  final int? tableHeadColor;
  final int? tableHeadTextColor;
  final int? totalColor;
  final int? totalTextColor;
  final int? borderColor;

  final String templateId; // 'paper' | 'thermal'

  // Brand colours.
  final int primaryColor; // burgundy
  final int panelColor; // light panel
  final int textColor;
  final int secondaryTextColor;

  // Brand / store info.
  final String brandName;
  final String companyName;
  final String companyAddress;
  final String companyPhone;
  final String titleSale;
  final String titlePurchase;
  final String titleReturnCustomer;
  final String titleReturnSupplier;
  final String footerText;
  final String notesText;

  // Images.
  final Uint8List? logoBytes;
  final Uint8List? signatureBytes;
  final Uint8List? stampBytes;

  // Signature / stamp position (relative 0..1 inside the signature area).
  final double sigX;
  final double sigY;
  final double sigW;
  final double stampX;
  final double stampY;
  final double stampW;

  final double fontSizeScale;

  // Visibility.
  final bool showLogo;
  final bool showQR;
  final bool showSignature;
  final bool showStamp;
  final bool showCompanyInfo;
  final bool showCustomer;
  final bool showCashier;
  final bool showNotes;
  final bool showFooter;
  final bool showProductImages;

  const InvoiceDesignPreset({
    required this.templateId,
    this.primaryColor = 0xFF8E102F,
    this.panelColor = 0xFFF5F1F2,
    this.textColor = 0xFF1A1A1A,
    this.secondaryTextColor = 0xFF6B6B6B,
    this.titleColor,
    this.tableHeadColor,
    this.tableHeadTextColor,
    this.totalColor,
    this.totalTextColor,
    this.borderColor,
    this.brandName = 'FYONA',
    this.companyName = 'مؤسسة فيونا التجارية',
    this.companyAddress = 'صنعاء - اليمن',
    this.companyPhone = '777 000 000',
    this.titleSale = 'فاتورة بيع',
    this.titlePurchase = 'فاتورة شراء',
    this.titleReturnCustomer = 'مرتجع عميل',
    this.titleReturnSupplier = 'مرتجع مورد',
    this.footerText = 'نظام فيونا المحاسبي',
    this.notesText = 'شكراً لتعاملك معنا. يمكن تخصيص سياسة الاسترجاع أو أي ملاحظة خاصة بالفاتورة.',
    this.logoBytes,
    this.signatureBytes,
    this.stampBytes,
    this.sigX = 0.30,
    this.sigY = 0.25,
    this.sigW = 1.0,
    this.stampX = 0.70,
    this.stampY = 0.25,
    this.stampW = 1.0,
    this.fontSizeScale = 1.0,
    this.showLogo = true,
    this.showQR = true,
    this.showSignature = true,
    this.showStamp = true,
    this.showCompanyInfo = true,
    this.showCustomer = true,
    this.showCashier = true,
    this.showNotes = true,
    this.showFooter = true,
    this.showProductImages = true,
  });

  static InvoiceDesignPreset defaults(String templateId, {String? phone}) =>
      InvoiceDesignPreset(
        templateId: templateId,
        companyPhone:
            (phone == null || phone.trim().isEmpty) ? companyPhonePlaceholder : phone.trim(),
      );

  static const String companyPhonePlaceholder = '777 000 000';
  static const String notesPlaceholder =
      'شكراً لتعاملك معنا. يمكن تخصيص سياسة الاسترجاع أو أي ملاحظة خاصة بالفاتورة.';

  /// Small (thermal) receipts, owner 19-12: the note written in the design
  /// had no place on them. The invoice's own note first, else the design's
  /// note — never the sample text nobody wrote. A return already prints its
  /// own note as the reason.
  String receiptNote(String own, {bool isReturn = false}) {
    if (!showNotes) return '';
    final mine = isReturn ? '' : own.trim();
    if (mine.isNotEmpty) return clampReceiptNote(mine);
    return clampReceiptNote(receiptNoteText);
  }

  /// The note written in the design, without the sample text.
  String get receiptNoteText {
    final written = notesText.trim();
    return written == notesPlaceholder ? '' : written;
  }

  /// Longest note on a small receipt (owner 21-12): a few lines on 58 mm
  /// paper, so it never pushes the receipt out of shape.
  static const int receiptNoteMax = 120;

  /// [text] within [receiptNoteMax] (a longer one written before the limit
  /// ends with «…»), on one paragraph.
  static String clampReceiptNote(String text) {
    final flat = text.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');
    final chars = flat.runes.toList();
    if (chars.length <= receiptNoteMax) return flat;
    return '${String.fromCharCodes(chars.take(receiptNoteMax - 1)).trimRight()}…';
  }

  /// The merchant's number on a small receipt (never the sample number).
  String get receiptPhone {
    if (!showCompanyInfo) return '';
    final p = companyPhone.trim();
    return p == companyPhonePlaceholder ? '' : p;
  }

  InvoiceDesignPreset copyWith({
    String? templateId,
    int? primaryColor,
    int? panelColor,
    int? textColor,
    int? secondaryTextColor,
    int? titleColor,
    int? tableHeadColor,
    int? tableHeadTextColor,
    int? totalColor,
    int? totalTextColor,
    int? borderColor,
    bool clearPartColors = false,
    String? brandName,
    String? companyName,
    String? companyAddress,
    String? companyPhone,
    String? titleSale,
    String? titlePurchase,
    String? titleReturnCustomer,
    String? titleReturnSupplier,
    String? footerText,
    String? notesText,
    Uint8List? logoBytes,
    Uint8List? signatureBytes,
    Uint8List? stampBytes,
    bool clearLogo = false,
    bool clearSignature = false,
    bool clearStamp = false,
    double? sigX,
    double? sigY,
    double? sigW,
    double? stampX,
    double? stampY,
    double? stampW,
    double? fontSizeScale,
    bool? showLogo,
    bool? showQR,
    bool? showSignature,
    bool? showStamp,
    bool? showCompanyInfo,
    bool? showCustomer,
    bool? showCashier,
    bool? showNotes,
    bool? showFooter,
    bool? showProductImages,
  }) {
    return InvoiceDesignPreset(
      templateId: templateId ?? this.templateId,
      primaryColor: primaryColor ?? this.primaryColor,
      panelColor: panelColor ?? this.panelColor,
      textColor: textColor ?? this.textColor,
      secondaryTextColor: secondaryTextColor ?? this.secondaryTextColor,
      titleColor: clearPartColors ? titleColor : (titleColor ?? this.titleColor),
      tableHeadColor: clearPartColors ? tableHeadColor : (tableHeadColor ?? this.tableHeadColor),
      tableHeadTextColor: clearPartColors ? tableHeadTextColor : (tableHeadTextColor ?? this.tableHeadTextColor),
      totalColor: clearPartColors ? totalColor : (totalColor ?? this.totalColor),
      totalTextColor: clearPartColors ? totalTextColor : (totalTextColor ?? this.totalTextColor),
      borderColor: clearPartColors ? borderColor : (borderColor ?? this.borderColor),
      brandName: brandName ?? this.brandName,
      companyName: companyName ?? this.companyName,
      companyAddress: companyAddress ?? this.companyAddress,
      companyPhone: companyPhone ?? this.companyPhone,
      titleSale: titleSale ?? this.titleSale,
      titlePurchase: titlePurchase ?? this.titlePurchase,
      titleReturnCustomer: titleReturnCustomer ?? this.titleReturnCustomer,
      titleReturnSupplier: titleReturnSupplier ?? this.titleReturnSupplier,
      footerText: footerText ?? this.footerText,
      notesText: notesText ?? this.notesText,
      logoBytes: clearLogo ? null : (logoBytes ?? this.logoBytes),
      signatureBytes:
          clearSignature ? null : (signatureBytes ?? this.signatureBytes),
      stampBytes: clearStamp ? null : (stampBytes ?? this.stampBytes),
      sigX: sigX ?? this.sigX,
      sigY: sigY ?? this.sigY,
      sigW: sigW ?? this.sigW,
      stampX: stampX ?? this.stampX,
      stampY: stampY ?? this.stampY,
      stampW: stampW ?? this.stampW,
      fontSizeScale: fontSizeScale ?? this.fontSizeScale,
      showLogo: showLogo ?? this.showLogo,
      showQR: showQR ?? this.showQR,
      showSignature: showSignature ?? this.showSignature,
      showStamp: showStamp ?? this.showStamp,
      showCompanyInfo: showCompanyInfo ?? this.showCompanyInfo,
      showCustomer: showCustomer ?? this.showCustomer,
      showCashier: showCashier ?? this.showCashier,
      showNotes: showNotes ?? this.showNotes,
      showFooter: showFooter ?? this.showFooter,
      showProductImages: showProductImages ?? this.showProductImages,
    );
  }

  Map<String, dynamic> toJson() => {
        'templateId': templateId,
        'primaryColor': primaryColor,
        'panelColor': panelColor,
        'textColor': textColor,
        'secondaryTextColor': secondaryTextColor,
        if (titleColor != null) 'titleColor': titleColor,
        if (tableHeadColor != null) 'tableHeadColor': tableHeadColor,
        if (tableHeadTextColor != null) 'tableHeadTextColor': tableHeadTextColor,
        if (totalColor != null) 'totalColor': totalColor,
        if (totalTextColor != null) 'totalTextColor': totalTextColor,
        if (borderColor != null) 'borderColor': borderColor,
        'brandName': brandName,
        'companyName': companyName,
        'companyAddress': companyAddress,
        'companyPhone': companyPhone,
        'titleSale': titleSale,
        'titlePurchase': titlePurchase,
        'titleReturnCustomer': titleReturnCustomer,
        'titleReturnSupplier': titleReturnSupplier,
        'footerText': footerText,
        'notesText': notesText,
        'logo_bytes':
            logoBytes == null ? null : base64Encode(logoBytes!),
        'signature_bytes':
            signatureBytes == null ? null : base64Encode(signatureBytes!),
        'stamp_bytes': stampBytes == null ? null : base64Encode(stampBytes!),
        'sigX': sigX,
        'sigY': sigY,
        'sigW': sigW,
        'stampX': stampX,
        'stampY': stampY,
        'stampW': stampW,
        'fontSizeScale': fontSizeScale,
        'showLogo': showLogo,
        'showQR': showQR,
        'showSignature': showSignature,
        'showStamp': showStamp,
        'showCompanyInfo': showCompanyInfo,
        'showCustomer': showCustomer,
        'showCashier': showCashier,
        'showNotes': showNotes,
        'showFooter': showFooter,
        'showProductImages': showProductImages,
      };

  factory InvoiceDesignPreset.fromJson(Map<String, dynamic> j) {
    Uint8List? dec(dynamic v) {
      if (v is! String || v.isEmpty) return null;
      try {
        return base64Decode(v);
      } catch (_) {
        return null;
      }
    }

    final d = InvoiceDesignPreset.defaults(
        (j['templateId'] ?? 'paper').toString());
    return InvoiceDesignPreset(
      templateId: (j['templateId'] ?? d.templateId).toString(),
      primaryColor: (j['primaryColor'] as num?)?.toInt() ?? d.primaryColor,
      panelColor: (j['panelColor'] as num?)?.toInt() ?? d.panelColor,
      textColor: (j['textColor'] as num?)?.toInt() ?? d.textColor,
      secondaryTextColor:
          (j['secondaryTextColor'] as num?)?.toInt() ?? d.secondaryTextColor,
      titleColor: (j['titleColor'] as num?)?.toInt(),
      tableHeadColor: (j['tableHeadColor'] as num?)?.toInt(),
      tableHeadTextColor: (j['tableHeadTextColor'] as num?)?.toInt(),
      totalColor: (j['totalColor'] as num?)?.toInt(),
      totalTextColor: (j['totalTextColor'] as num?)?.toInt(),
      borderColor: (j['borderColor'] as num?)?.toInt(),
      brandName: (j['brandName'] ?? d.brandName).toString(),
      companyName: (j['companyName'] ?? d.companyName).toString(),
      companyAddress: (j['companyAddress'] ?? d.companyAddress).toString(),
      companyPhone: (j['companyPhone'] ?? d.companyPhone).toString(),
      titleSale: (j['titleSale'] ?? d.titleSale).toString(),
      titlePurchase: (j['titlePurchase'] ?? d.titlePurchase).toString(),
      titleReturnCustomer:
          (j['titleReturnCustomer'] ?? d.titleReturnCustomer).toString(),
      titleReturnSupplier:
          (j['titleReturnSupplier'] ?? d.titleReturnSupplier).toString(),
      footerText: (j['footerText'] ?? d.footerText).toString(),
      notesText: (j['notesText'] ?? d.notesText).toString(),
      logoBytes: dec(j['logo_bytes']),
      signatureBytes: dec(j['signature_bytes']),
      stampBytes: dec(j['stamp_bytes']),
      sigX: (j['sigX'] as num?)?.toDouble() ?? d.sigX,
      sigY: (j['sigY'] as num?)?.toDouble() ?? d.sigY,
      // 0.32 / 0.28 were the old untouched sizes (far too small to read,
      // owner 19-12): a design never resized gets today's clear size.
      sigW: _size(j['sigW'], 0.32, d.sigW),
      stampX: (j['stampX'] as num?)?.toDouble() ?? d.stampX,
      stampY: (j['stampY'] as num?)?.toDouble() ?? d.stampY,
      stampW: _size(j['stampW'], 0.28, d.stampW),
      fontSizeScale:
          (j['fontSizeScale'] as num?)?.toDouble() ?? d.fontSizeScale,
      showLogo: (j['showLogo'] as bool?) ?? d.showLogo,
      showQR: (j['showQR'] as bool?) ?? d.showQR,
      showSignature: (j['showSignature'] as bool?) ?? d.showSignature,
      showStamp: (j['showStamp'] as bool?) ?? d.showStamp,
      showCompanyInfo: (j['showCompanyInfo'] as bool?) ?? d.showCompanyInfo,
      showCustomer: (j['showCustomer'] as bool?) ?? d.showCustomer,
      showCashier: (j['showCashier'] as bool?) ?? d.showCashier,
      showNotes: (j['showNotes'] as bool?) ?? d.showNotes,
      showFooter: (j['showFooter'] as bool?) ?? d.showFooter,
      showProductImages:
          (j['showProductImages'] as bool?) ?? d.showProductImages,
    );
  }
}
