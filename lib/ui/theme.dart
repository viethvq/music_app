import 'package:flutter/material.dart';

class AppTheme {
  static const defaultSeed = Color(0xFF7C6BFF);

  static ThemeData build(Brightness brightness, Color? seed) {
    final isDark = brightness == Brightness.dark;
    final effectiveSeed = seed ?? defaultSeed;
    final scheme = ColorScheme.fromSeed(
      seedColor: effectiveSeed,
      brightness: brightness,
      surface: isDark ? const Color(0xFF0B0D14) : const Color(0xFFF6F7FB),
    );

    final bg = isDark ? const Color(0xFF0B0D14) : const Color(0xFFF6F7FB);
    final surface = isDark ? const Color(0xFF131722) : Colors.white;
    final surfaceHi =
        isDark ? const Color(0xFF1A1F2E) : const Color(0xFFECEFF6);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme.copyWith(
        surface: surface,
        surfaceContainerLowest: bg,
        surfaceContainerLow: surface,
        surfaceContainer: surfaceHi,
        surfaceContainerHigh:
            isDark ? const Color(0xFF21273A) : const Color(0xFFE4E8F2),
      ),
      scaffoldBackgroundColor: bg,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: isDark ? 0.25 : 0.45),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surfaceHi.withValues(alpha: isDark ? 0.65 : 0.7),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.3),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.25),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.14),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF23293B) : const Color(0xFF1F2430),
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.2),
        space: 1,
      ),
    );
  }
}
