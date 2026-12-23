import 'package:material_ui/material_ui.dart';

/// ألوان الهوية.
abstract final class Brand {
  static const royal = Color(0xFF1E3FAE);
  static const navy = Color(0xFF0B1B3F);
  static const gold = Color(0xFFF2B705);
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Brand.royal,
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xFF9DB2FF) : Brand.royal,
        onPrimary: dark ? Brand.navy : Colors.white,
        secondary: Brand.gold,
        onSecondary: Brand.navy,
        surface: dark ? const Color(0xFF0D1426) : const Color(0xFFF4F6FB),
        surfaceContainerLowest: dark ? const Color(0xFF151E36) : Colors.white,
        outlineVariant: dark
            ? const Color(0xFF28324F)
            : const Color(0xFFE1E6F2),
      );

  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Tajawal',
    scaffoldBackgroundColor: scheme.surface,
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLowest,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
  );
}
