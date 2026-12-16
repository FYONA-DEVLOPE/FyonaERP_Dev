import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// FYONA identity: bordeaux on graphite (dark) or soft grey (light), Cairo.
class Fy {
  Fy._();
  static const primary = Color(0xFFA01530);
  static const primaryLight = Color(0xFFB82040);
  static const primaryDark = Color(0xFF7A1020);
  static const red = [Color(0xFFC01838), primary, Color(0xFF7A1020)];
  static const graphite = [Color(0xFF565A63), Color(0xFF3A3D45), Color(0xFF22242A)];
  static const success = Color(0xFF2E9E4F);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFC62828);
  static const info = Color(0xFF2563EB);
}

@immutable
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.text,
    required this.text2,
    required this.text3,
    required this.dark,
  });
  final Color bg, surface, surface2, border, text, text2, text3;
  final bool dark;

  static const darkP = Palette(
    bg: Color(0xFF131418),
    surface: Color(0xFF1B1D22),
    surface2: Color(0xFF24272D),
    border: Color(0xFF2E3138),
    text: Color(0xFFE9EAEE),
    text2: Color(0xFF9CA3AF),
    text3: Color(0xFF6B7280),
    dark: true,
  );
  static const lightP = Palette(
    bg: Color(0xFFE7EAED),
    surface: Color(0xFFF0F2F4),
    surface2: Color(0xFFE2E6E9),
    border: Color(0xFFCBD1D6),
    text: Color(0xFF1F2328),
    text2: Color(0xFF5B6470),
    text3: Color(0xFF8A929C),
    dark: false,
  );

  @override
  Palette copyWith() => this;
  @override
  Palette lerp(ThemeExtension<Palette>? other, double t) => t < .5 ? this : (other as Palette? ?? this);
}

extension PaletteX on BuildContext {
  Palette get fy => Theme.of(this).extension<Palette>() ?? Palette.darkP;
}

ThemeData fyTheme(bool dark) {
  final p = dark ? Palette.darkP : Palette.lightP;
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    fontFamily: 'Cairo',
    colorScheme: ColorScheme.fromSeed(
      seedColor: Fy.primary,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: Fy.primary,
      surface: p.surface,
    ),
    scaffoldBackgroundColor: p.bg,
    extensions: [p],
  );
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      foregroundColor: p.text,
      titleTextStyle: TextStyle(fontFamily: 'Cairo', fontSize: 17, fontWeight: FontWeight.w800, color: p.text),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: TextStyle(color: p.text2),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Fy.primary, width: 1.4)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
