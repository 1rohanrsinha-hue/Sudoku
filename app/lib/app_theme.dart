import 'package:flutter/material.dart';

class AppTheme {
  static ThemeData get light {
    final cs = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1A6FC4),
      brightness: Brightness.light,
    ).copyWith(
      primary: const Color(0xFF1A6FC4),
      onPrimary: Colors.white,
      surface: const Color(0xFFF0F4FF),
      onSurface: const Color(0xFF1A1A2E),
      onSurfaceVariant: const Color(0xFF555E70),
      outline: const Color(0xFFBBC4D4),
      outlineVariant: const Color(0xFFBBC4D4),
      surfaceContainerHigh: const Color(0xFFEDF1FB),
      surfaceContainerHighest: const Color(0xFFEDF1FB),
      surfaceTint: Colors.transparent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: Colors.white,
      dividerColor: const Color(0xFFBBC4D4),
      iconTheme: const IconThemeData(color: Color(0xFF555E70)),
    );
  }

  static ThemeData get dark {
    final cs = ColorScheme.fromSeed(
      seedColor: const Color(0xFF4A9FE4),
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF4A9FE4),
      onPrimary: Colors.white,
      surface: const Color(0xFF1E2030),
      onSurface: const Color(0xFFE4E8F5),
      onSurfaceVariant: const Color(0xFF8892A8),
      outline: const Color(0xFF2E3450),
      outlineVariant: const Color(0xFF2E3450),
      surfaceContainerHigh: const Color(0xFF252840),
      surfaceContainerHighest: const Color(0xFF252840),
      surfaceTint: Colors.transparent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: const Color(0xFF12131E),
      dividerColor: const Color(0xFF2E3450),
      iconTheme: const IconThemeData(color: Color(0xFF8892A8)),
    );
  }
}
