import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// 和紙風配色，對應設計畫布「清曆 V1 簡約畫面」。
abstract final class Washi {
  static const paper = Color(0xFFFFF8F0); // 底色
  static const paperDeep = Color(0xFFF4EDE2); // 次層、chip 底
  static const ink = Color(0xFF1E1B15); // 主要文字
  static const inkMuted = Color(0xFF5C574F); // 次要文字
  static const rule = Color(0xFFE9E1D7); // 分隔線
  static const border = Color(0xFFDCD3C5); // 外框
  static const aizome = Color(0xFF153353); // 藍染靛：主按鈕、今天
  static const shu = Color(0xFF9B2C1C); // 朱紅：假日、危險操作
  static const shuTint = Color(0xFFF6E1DC);

  /// 成員顏色：深色當文字／色點，淺色當 chip 底。
  static const members = <(Color, Color)>[
    (Color(0xFF2E4A6B), Color(0xFFE3EAF3)), // 靛
    (Color(0xFF93412A), Color(0xFFF6E4DC)), // 柿
    (Color(0xFF4C653F), Color(0xFFE4EEDC)), // 抹茶
    (Color(0xFF5B4B7A), Color(0xFFECE6F3)), // 藤
    (Color(0xFF7A5A1E), Color(0xFFF3EAD3)), // 黃土
    (Color(0xFF4A4F55), Color(0xFFE8E8E6)), // 鼠
  ];

  static const mono = TextStyle(fontFamily: 'monospace', fontFeatures: [FontFeature.tabularFigures()]);
}

abstract final class WashiTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: Washi.aizome,
      primary: Washi.aizome,
      onPrimary: Colors.white,
      surface: Washi.paper,
      onSurface: Washi.ink,
      error: Washi.shu,
    );

    // 中文內文 Noto Sans TC；標題用 Noto Serif TC。
    final base = GoogleFonts.notoSansTcTextTheme().apply(
      bodyColor: Washi.ink,
      displayColor: Washi.ink,
    );
    final serif = GoogleFonts.notoSerifTc(fontWeight: FontWeight.w500, letterSpacing: 2);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: Washi.paper,
      dividerColor: Washi.rule,
      textTheme: base.copyWith(
        headlineMedium: serif.copyWith(fontSize: 26, color: Washi.ink),
        titleLarge: serif.copyWith(fontSize: 20, color: Washi.ink),
        titleMedium: serif.copyWith(fontSize: 15, letterSpacing: 1, color: Washi.ink),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Washi.paper,
        foregroundColor: Washi.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: const DividerThemeData(color: Washi.rule, thickness: 1, space: 1),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Washi.aizome,
        foregroundColor: Colors.white,
        shape: CircleBorder(),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: Washi.aizome,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Washi.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Washi.border),
        ),
      ),
    );
  }
}
