import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../core/desktop/desktop_edition.dart';

/// First view of an invoice page (A4 preview, 595 wide + 12 around).
///
/// Phones: fit to the width, as before. Computer (owner 14-12: the invoice
/// opened hugely enlarged on the title): the WHOLE sheet fits the window —
/// the smaller of the width fit and the height fit — and sits in the
/// middle, whatever the screen size.
class InvoicePageFit {
  static const a4Width = 595.0;
  static const _pad = 12.0;

  /// The scale that shows the sheet as described above.
  static double scale(BoxConstraints c) {
    final byWidth = c.maxWidth / a4Width;
    if (!DesktopEdition.enabled || !c.maxHeight.isFinite) return byWidth;
    final sheetW = a4Width + _pad * 2;
    final sheetH = a4Width * 1.4142 + _pad * 2;
    return math.min(c.maxWidth / sheetW, c.maxHeight / sheetH).clamp(.2, 1.6);
  }

  /// The opening transform: scaled, and centred on the computer.
  static Matrix4 matrix(BoxConstraints c) {
    final s = scale(c);
    final m = Matrix4.identity();
    if (DesktopEdition.enabled) {
      final dx = (c.maxWidth - (a4Width + _pad * 2) * s) / 2;
      if (dx > 0) m.translateByDouble(dx, 0, 0, 1);
    }
    return m..scaleByDouble(s, s, 1, 1);
  }
}
