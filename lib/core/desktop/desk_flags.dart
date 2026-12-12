import 'package:flutter/painting.dart';

import 'desktop_edition.dart';

/// Country flags on the computer.
///
/// Phones draw a flag from the system emoji font. Windows has no flag
/// pictures in its emoji font and shows the two letters instead («YE»), so
/// the computer edition carries a small flags-only font (Twemoji country
/// flags, graphics CC-BY 4.0, font MIT) and draws the same flags with it.
/// Phones never use it: their style is exactly what it was.
const String kDeskFlagsFont = 'FyonaFlags';

TextStyle flagTextStyle(double size) => DesktopEdition.enabled
    ? TextStyle(fontSize: size, fontFamily: kDeskFlagsFont)
    : TextStyle(fontSize: size);

/// The same font as a fallback for every text of the computer edition, so a
/// flag inside any label (currencies, branches) is drawn too. The font holds
/// nothing but flags, so no other character ever comes from it.
List<String>? get deskFlagFallback =>
    DesktopEdition.enabled ? const [kDeskFlagsFont] : null;
