import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Inzo color system. Every color has a light and a dark value;
/// [C.dark] is set by the app before each build.
class C {
  static bool dark = false;

  static Color _p(int light, int darkV) => Color(dark ? darkV : light);

  // Brand
  static Color get accent => _p(0xFF4F3BD8, 0xFF8A7BFF);
  static Color get accentSoft => _p(0xFFEFECFD, 0xFF2A2548);
  static Color get pulseBg => _p(0xFFF6F5FE, 0xFF1D1A31);
  static Color get pulseTrack => _p(0xFFE4E1F8, 0xFF37325E);
  static Color get segBg => _p(0xFFE9E6FB, 0xFF2A2548);
  static Color get botInk => _p(0xFF1E1A3D, 0xFFE6E2FF);

  // Surfaces
  static Color get bg => _p(0xFFFFFFFF, 0xFF0E0E11);
  static Color get card => _p(0xFFFFFFFF, 0xFF1C1C21);
  static Color get group => _p(0xFFF5F5F8, 0xFF1C1C21);
  static Color get settingsBg => _p(0xFFF2F2F7, 0xFF000000);
  static Color get field => _p(0xFFF2F2F5, 0xFF26262C);
  static Color get chip => _p(0xFFECECF0, 0xFF2C2C33);
  static Color get pressed => _p(0xFFEDEDF2, 0xFF2C2C33);
  static Color get pinnedRow => _p(0xFFF8F8FB, 0xFF15151A);
  static Color get menu => _p(0xF7FFFFFF, 0xF2222228);
  static Color get glass => _p(0xC7FFFFFF, 0xC71C1C21);
  static Color get glassBorder => _p(0x99FFFFFF, 0x26FFFFFF);
  static Color get scrim => _p(0x5717171C, 0x99000000);

  // Lines
  static Color get line => _p(0xFFEDEDF1, 0xFF2A2A31);
  static Color get rowLine => _p(0xFFF0F0F3, 0xFF222228);
  static Color get line2 => _p(0xFFE3E3E9, 0xFF33333B);

  // Text
  static Color get ink => _p(0xFF17171C, 0xFFF2F2F5);
  static Color get text2 => _p(0xFF2A2A33, 0xFFD8D8DF);
  static Color get sub => _p(0xFF6B6B76, 0xFF8E8E99);
  static Color get sub2 => _p(0xFF5C5C68, 0xFFA3A3AE);
  static Color get sub3 => _p(0xFFB9B9C4, 0xFF5A5A64);

  // Status
  static Color get amberText => _p(0xFF7A4800, 0xFFF2B65A);
  static Color get amberBg => _p(0xFFFFF1D6, 0xFF3A2C12);
  static Color get amberLine => _p(0xFFF0D9AE, 0xFF5A4520);
  static Color get amberBar => _p(0xFFE39A2D, 0xFFE39A2D);
  static Color get greenBg => _p(0xFFE3F5EA, 0xFF13301F);
  static Color get greenInk => _p(0xFF145C33, 0xFF74D6A0);
  static Color get redBg => _p(0xFFFCE8E8, 0xFF3A1A1C);
  static Color get red => _p(0xFFD93A3A, 0xFFFF6B6B);
  static Color get blueBg => _p(0xFFE3EEFA, 0xFF16263A);
  static Color get tgBlue => _p(0xFF2271C3, 0xFF5AA7F0);
  static Color get photo1 => _p(0xFFEDEFF4, 0xFF26262C);
  static Color get photo2 => _p(0xFFDFE3EA, 0xFF1F1F25);
}

/// Telegram-like easing.
const Curve kEase = Cubic(0.2, 0.8, 0.2, 1);

/// Power-saving mode shortens or skips decorative animations.
class Motion {
  static bool reduced = false;

  static Duration d(int ms) => Duration(milliseconds: reduced ? (ms * 0.15).round() : ms);
}

ThemeData buildTheme() {
  final dark = C.dark;
  return ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: C.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF4F3BD8),
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: C.accent,
      surface: C.card,
    ),
    cupertinoOverrideTheme: CupertinoThemeData(brightness: dark ? Brightness.dark : Brightness.light, primaryColor: C.accent),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    dividerColor: C.line,
    textSelectionTheme: TextSelectionThemeData(cursorColor: C.accent),
    snackBarTheme: SnackBarThemeData(backgroundColor: dark ? const Color(0xFF2C2C33) : const Color(0xFF17171C)),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
    }),
  );
}
