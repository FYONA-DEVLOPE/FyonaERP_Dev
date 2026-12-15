import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../core/desktop/desktop_edition.dart';

/// First view of an invoice page (A4 preview, 595 wide + 12 around).
///
/// Phones: fit to the width, as before. Computer (owner 14-12: the invoice
/// opened hugely enlarged on the title): the WHOLE sheet fits the window —
/// the smaller of the width fit and the height fit — and sits in the
/// middle, whatever the screen size. Owner 15-12: a short invoice looked
/// tiny because room was kept for a full A4 page it does not fill; the fit
/// now uses the invoice's own height (never more than one A4 page, so a
/// long invoice stays readable and scrolls).
class InvoicePageFit {
  static const a4Width = 595.0;
  static const _pad = 12.0;

  /// The scale that shows the sheet as described above.
  static double scale(BoxConstraints c, {double? sheetHeight}) {
    final byWidth = c.maxWidth / a4Width;
    if (!DesktopEdition.enabled || !c.maxHeight.isFinite) return byWidth;
    final sheetW = a4Width + _pad * 2;
    final a4H = a4Width * 1.4142 + _pad * 2;
    final sheetH = sheetHeight != null && sheetHeight > 120
        ? math.min(sheetHeight, a4H)
        : a4H;
    return math.min(c.maxWidth / sheetW, c.maxHeight / sheetH).clamp(.2, 1.6);
  }

  /// The opening transform: scaled, and centred on the computer.
  /// [sheetHeight]: the laid-out height of the sheet with its padding.
  static Matrix4 matrix(BoxConstraints c, {double? sheetHeight}) {
    final s = scale(c, sheetHeight: sheetHeight);
    final m = Matrix4.identity();
    if (DesktopEdition.enabled) {
      final dx = (c.maxWidth - (a4Width + _pad * 2) * s) / 2;
      if (dx > 0) m.translateByDouble(dx, 0, 0, 1);
    }
    return m..scaleByDouble(s, s, 1, 1);
  }
}
