import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class C {
  static const accent = Color(0xFF4F3BD8);
  static const ink = Color(0xFF17171C);
  static const text2 = Color(0xFF2A2A33);
  static const sub = Color(0xFF6B6B76);
  static const sub2 = Color(0xFF5C5C68);
  static const line = Color(0xFFEDEDF1);
  static const rowLine = Color(0xFFF0F0F3);
  static const field = Color(0xFFF2F2F5);
  static const accentSoft = Color(0xFFEFECFD);
  static const pulseBg = Color(0xFFF6F5FE);
  static const pulseTrack = Color(0xFFE4E1F8);
  static const segBg = Color(0xFFE9E6FB);
  static const amberText = Color(0xFF7A4800);
  static const amberBg = Color(0xFFFFF1D6);
  static const amberLine = Color(0xFFF0D9AE);
  static const amberBar = Color(0xFFE39A2D);
  static const botInk = Color(0xFF1E1A3D);
  static const greenBg = Color(0xFFE3F5EA);
  static const greenInk = Color(0xFF145C33);
  static const tgBlue = Color(0xFF2271C3);
}

/// Telegram-like easing.
const Curve kEase = Cubic(0.2, 0.8, 0.2, 1);

ThemeData buildTheme() {
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Vazirmatn',
    scaffoldBackgroundColor: Colors.white,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.accent,
      primary: C.accent,
      surface: Colors.white,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: const TextSelectionThemeData(cursorColor: C.accent),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
    }),
  );
}
