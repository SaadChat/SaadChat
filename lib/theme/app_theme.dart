import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppColors {
  static const Color primary = Color(0xFF0B7A5F);
  static const Color dark = Color(0xFF084F3F);
  static const Color accent = Color(0xFF25D366);
  static const Color background = Color(0xFFF0F2F5);
  static const Color ownBubble = Color(0xFFDCF8C6);
  static const Color otherBubble = Color(0xFFFFFFFF);
  static const Color tickBlue = Color(0xFF34B7F1);
  static const Color tickGrey = Color(0xFF8A8A8A);
  static const Color textGrey = Color(0xFF667781);

  static const Color darkBackground = Color(0xFF0B141A);
  static const Color darkSurface = Color(0xFF1F2C34);
  static const Color darkOwnBubble = Color(0xFF005C4B);
  static const Color darkOtherBubble = Color(0xFF202C33);

  static bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

  /// Card / list-row / input colour that fits light and dark mode.
  static Color surface(BuildContext c) => isDark(c) ? darkSurface : Colors.white;

  static Color ownBubbleOf(BuildContext c) => isDark(c) ? darkOwnBubble : ownBubble;
  static Color otherBubbleOf(BuildContext c) => isDark(c) ? darkOtherBubble : otherBubble;

  /// Main text colour.
  static Color text(BuildContext c) => isDark(c) ? Colors.white : const Color(0xFF111B21);

  /// Quiet text colour.
  static Color subtext(BuildContext c) => isDark(c) ? const Color(0xFF8696A0) : textGrey;

  /// Thin divider colour.
  static Color divider(BuildContext c) => isDark(c) ? const Color(0xFF2A3942) : const Color(0xFFE4E6EB);

  /// Nice, stable colour for a name (group sender names, avatars).
  static Color forName(String name) {
    const palette = [
      Color(0xFF1F9D74),
      Color(0xFF3D7BD9),
      Color(0xFFC2547B),
      Color(0xFFE08A1E),
      Color(0xFF7E57C2),
      Color(0xFF00897B),
      Color(0xFFD1495B),
      Color(0xFF5D7B89),
    ];
    var hash = 0;
    for (final unit in name.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }
}

class AppTheme {
  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: brightness,
    ).copyWith(
      primary: isDark ? AppColors.accent : AppColors.primary,
      onPrimary: isDark ? Colors.black : Colors.white,
      secondary: AppColors.accent,
      onSecondary: Colors.white,
      surface: isDark ? AppColors.darkSurface : Colors.white,
      onSurface: isDark ? Colors.white : const Color(0xFF111B21),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? AppColors.darkBackground : AppColors.background,
      dividerColor: isDark ? const Color(0xFF2A3942) : const Color(0xFFE4E6EB),
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.accent,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: CircleBorder(),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        indicatorColor: AppColors.accent.withAlpha(isDark ? 90 : 70),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          );
        }),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: isDark ? AppColors.accent : AppColors.primary,
          minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: isDark ? AppColors.accent : AppColors.primary),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: isDark ? AppColors.accent : AppColors.primary),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? AppColors.darkSurface : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: isDark ? const Color(0xFF2A3942) : const Color(0xFFD0D5DB)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: isDark ? const Color(0xFF2A3942) : const Color(0xFFD0D5DB)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: isDark ? AppColors.accent : AppColors.primary, width: 2),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? AppColors.accent : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? AppColors.accent.withAlpha(110) : null,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
    );
  }
}
