import 'package:flutter/material.dart';

/// Design tokens ported from index.css (--vg-*).
class Vg {
  static const tabActive = Color(0xFF3391FF);
  static const blue = Color(0xFF3A8DFF);
  static const blueSoft = Color(0xFFCDE0FF);
  static const border = Color(0xFFDBE6F7);
  static const pillBorder = Color(0xFFC9D9F2);
  static const bg = Color(0xFFEEF4FF);
  static const text = Color(0xFF0F172A);
  static const slate400 = Color(0xFF94A3B8);
  static const slate500 = Color(0xFF64748B);
  static const slate100 = Color(0xFFF1F5F9);
  static const green = Color(0xFF16A34A);
  static const amber = Color(0xFFD97706);
  static const red = Color(0xFFDC2626);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Vg.tabActive, brightness: Brightness.light);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Vg.bg,
    // For Plus Jakarta Sans: add the font as an asset (or google_fonts) and set fontFamily here.
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Vg.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Vg.blueSoft,
    ),
  );
}
