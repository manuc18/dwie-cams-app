import 'package:flutter/material.dart';

abstract final class DwieTheme {
  static const Color teal = Color(0xFF0D6B68);
  static const Color navy = Color(0xFF142B4A);
  static const Color warmBackground = Color(0xFFF7F4EE);

  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: teal,
          brightness: Brightness.light,
          surface: warmBackground,
        ).copyWith(
          primary: teal,
          secondary: navy,
          onSurface: navy,
          error: const Color(0xFFB3261E),
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: warmBackground,
      textTheme: const TextTheme(
        displaySmall: TextStyle(
          color: navy,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
        headlineSmall: TextStyle(color: navy, fontWeight: FontWeight.w700),
        titleLarge: TextStyle(color: navy, fontWeight: FontWeight.w700),
        bodyLarge: TextStyle(color: navy, height: 1.45),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.72),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.82),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0x1F142B4A)),
        ),
      ),
    );
  }
}
