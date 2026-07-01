import 'package:flutter/material.dart';

class AppTheme {
  static ThemeData get light {
    final cs =
        ColorScheme.fromSeed(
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
    final cs =
        ColorScheme.fromSeed(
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

  // Fixed, dark-brightness palette used whenever a wallpaper background is
  // active. Deliberately not derived from light/dark settings: it must stay
  // legible over two dark, busy photos regardless of the user's theme choice.
  static ThemeData get wallpaper {
    final cs =
        ColorScheme.fromSeed(
          seedColor: const Color(0xFF6FB1FF),
          brightness: Brightness.dark,
        ).copyWith(
          primary: const Color(0xFF6FB1FF),
          onPrimary: Colors.white,
          surface: const Color(0x261A1A2E),
          onSurface: Colors.white,
          onSurfaceVariant: const Color(0xFFC7CCDC),
          outline: const Color(0x59FFFFFF),
          outlineVariant: const Color(0x59FFFFFF),
          surfaceContainerHigh: const Color(0x26242A42),
          surfaceContainerHighest: const Color(0x26242A42),
          surfaceTint: Colors.transparent,
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: const Color(0xFF1A1A2E),
      dividerColor: const Color(0x59FFFFFF),
      iconTheme: const IconThemeData(color: Color(0xFFC7CCDC)),
    );
  }
}
