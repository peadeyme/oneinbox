import 'dart:io' show Platform;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Inzo color system. Every color has a light and a dark value;
/// [C.dark] is set by the app before each build.
class C {
  static bool dark = false;

  static Color _p(int light, int darkV) => Color(dark ? darkV : light);

  // Brand
  static Color get accent => _p(0xFF5A4BDB, 0xFF968AF6);
  /// Filled surfaces with white text on them (your bubbles, main buttons): a deeper
  /// purple in dark mode so white text stays readable (the light accent is for text and icons).
  static Color get accentFill => _p(0xFF5A4BDB, 0xFF6B5AE8);
  static Color get accentSoft => _p(0xFFF0EEFD, 0xFF282442);
  /// 0.75 (19-12, Pedram chose «ب»): your own messages in light purple with dark text.
  static Color get mineBubble => mineL != null ? Color(dark ? mineD! : mineL!) : _p(0xFFEAE5FF, 0xFF332E66);
  /// D4 (20-12): your bubble's tint from the chat wallpaper (set by the app); null = default.
  static int? mineL, mineD;
  /// D4: the plain wallpaper is on (customers' bubbles keep their hairline there).
  static bool wallPlain = false;
  static Color get pulseBg => _p(0xFFF6F5FE, 0xFF1D1A31);
  static Color get pulseTrack => _p(0xFFE4E1F8, 0xFF37325E);
  static Color get segBg => _p(0xFFE9E6FB, 0xFF2A2548);
  static Color get botInk => _p(0xFF1E1A3D, 0xFFE6E2FF);

  // Surfaces
  static Color get bg => _p(0xFFFFFFFF, 0xFF0E0E11);
  static Color get card => _p(0xFFFFFFFF, 0xFF1C1C21);
  static Color get group => _p(0xFFF5F5F8, 0xFF26262C); // 22-12: in dark it was the card's own colour — quotes and tiles on a card had no shape
  static Color get settingsBg => _p(0xFFF2F2F7, 0xFF0E0E11);
  /// The soft grey ground of the newer screens (assistant, chats): white cards sit on it.
  static Color get canvas => _p(0xFFF6F5F8, 0xFF0E0D12);
  /// Hairline around the white cards and round buttons on [canvas].
  static Color get edge => _p(0xFFE7E4EC, 0xFF2C2A33);
  static Color get field => _p(0xFFF2F2F5, 0xFF26262C);
  static Color get chip => _p(0xFFECECF0, 0xFF2C2C33);
  /// Selected pill inside a capsule (folder tabs, segmented controls).
  static Color get pill => _p(0xFFFFFFFF, 0xFF45454F);
  /// Floating capsule behind the folder tabs and the mini player.
  static Color get capsule => _p(0xFFF1F1F5, 0xFF1F1F25);
  static Color get pressed => _p(0xFFEDEDF2, 0xFF2C2C33);
  static Color get pinnedRow => _p(0xFFFFFFFF, 0xFF0E0E11); // 0.75: pinned rows aren't grey (read as «selected»); the pin says it
  static Color get menu => _p(0xF7FFFFFF, 0xF2222228);
  static Color get glass => _p(0x9EFFFFFF, 0xA61C1C21);
  static Color get glassTop => _p(0xC2FFFFFF, 0xB8262630);
  static Color get glassBorder => _p(0x99FFFFFF, 0x26FFFFFF);
  static Color get scrim => _p(0x5717171C, 0x99000000);

  // Lines
  static Color get line => _p(0xFFEAEAEF, 0xFF2A2A31);
  static Color get rowLine => _p(0xFFE4E4EA, 0xFF2B2B32);
  static Color get line2 => _p(0xFFE3E3E9, 0xFF33333B);

  // Text
  static Color get ink => _p(0xFF17171C, 0xFFF2F2F5);
  static Color get text2 => _p(0xFF2A2A33, 0xFFD8D8DF);
  static Color get sub => _p(0xFF6B6B76, 0xFF8E8E99);
  static Color get sub2 => _p(0xFF5C5C68, 0xFFA3A3AE);
  static Color get sub3 => _p(0xFFB9B9C4, 0xFF5A5A64);
  /// Message preview in lists: lighter than names, like Telegram.
  static Color get preview => _p(0xFF777586, 0xFF8D8D98); // 0.75: a little darker (easier to read)
  /// Unread badge of a muted chat.
  static Color get mutedBadge => _p(0xFFB4B4BE, 0xFF4E4E58);

  // Status
  static Color get amberText => _p(0xFF7A4800, 0xFFF2B65A);
  static Color get amberBg => _p(0xFFFFF1D6, 0xFF3A2C12);
  static Color get amberLine => _p(0xFFF0D9AE, 0xFF5A4520);
  static Color get amberBar => _p(0xFFEAA544, 0xFFE0A04A);
  static Color get greenBg => _p(0xFFE3F5EA, 0xFF13301F);
  static Color get greenInk => _p(0xFF145C33, 0xFF74D6A0);
  static Color get redBg => _p(0xFFFCE8E8, 0xFF3A1A1C);
  static Color get red => _p(0xFFE5484D, 0xFFFF7A78);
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
  final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  return ThemeData(
    useMaterial3: true,
    // a computer: thin scrollbars that show while scrolling or under the mouse, tighter spacing
    visualDensity: desktop ? VisualDensity.compact : VisualDensity.standard,
    scrollbarTheme: desktop
        ? ScrollbarThemeData(
            thickness: const WidgetStatePropertyAll(6),
            radius: const Radius.circular(6),
            thumbColor: WidgetStatePropertyAll(dark ? const Color(0x55FFFFFF) : const Color(0x40000000)),
            crossAxisMargin: 2,
          )
        : null,
    // Latin text in the system font (SF on iPhone), Persian in Vazirmatn. Windows and
    // Linux system fonts carry their own (plain) Persian letters, so the fallback is
    // never reached there: Vazirmatn is the main font on those.
    fontFamily: Platform.isWindows || Platform.isLinux ? 'Vazirmatn' : null,
    fontFamilyFallback: const ['Vazirmatn'],
    brightness: dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: C.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF5A4BDB),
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

/// Soft, continuous ("squircle") corners like iOS, used for cards and buttons.
ShapeDecoration squircle({required Color color, double radius = 18, List<BoxShadow>? shadows, BorderSide side = BorderSide.none}) => ShapeDecoration(
      color: color,
      shadows: shadows,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(radius), side: side),
    );
