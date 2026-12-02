import 'package:material_ui/material_ui.dart';

/// Cyberpunk / Modern Dark GMTPC theme tokens.
class GmtpcTheme {
  GmtpcTheme._();

  static const Color windowBg = Color(0xFF0B0F19);
  static const Color mainBg = Color(0xFF070B14);
  static const Color studioBg = Color(0xFF080C16);
  static const Color viewportBg = Color(0xFF050811);
  static const Color cardBg = Color(0xFF0D1322);
  static const Color cardCyanBg = Color(0xFF0D1527);
  static const Color subpanelBg = Color(0xFF080D1A);
  static const Color barBg = Color(0xFF0C1222);
  static const Color studioCardBg = Color(0xFF10192D);
  static const Color miniBarBg = Color(0xF2131B2E);

  static const Color border = Color(0xFF1E2E4A);
  static const Color borderSubtle = Color(0xFF18253D);

  static const Color cyanNeon = Color(0xFF00F0FF);
  static const Color cyanBright = Color(0xFF38E8F5);
  static const Color amberGold = Color(0xFFFFB800);
  static const Color yellowHover = Color(0xFFFFE600);
  static const Color emeraldGreen = Color(0xFF00E676);
  static const Color crimsonRed = Color(0xFFFF1744);
  static const Color crimsonDark = Color(0xFFD50000);
  static const Color softRed = Color(0xFFFF5252);
  static const Color neonPink = Color(0xFFFF007F);
  static const Color infoBlue = Color(0xFF64B5F6);

  static const Color textPrimary = Color(0xFFE2E8F0);
  static const Color textSecondary = Color(0xFFA0AEC0);
  static const Color textMuted = Color(0xFF64748B);

  static const String monoFont = 'Consolas';

  static ThemeData buildTheme() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: mainBg,
      canvasColor: cardBg,
      colorScheme: const ColorScheme.dark(
        primary: cyanNeon,
        secondary: amberGold,
        surface: cardBg,
        error: crimsonRed,
        onPrimary: Color(0xFF050811),
        onSecondary: Color(0xFF050811),
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
      dividerColor: border,
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return cyanNeon;
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(viewportBg),
        side: const BorderSide(color: border, width: 1.5),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: cyanNeon,
        inactiveTrackColor: border,
        thumbColor: cyanNeon,
        overlayColor: cyanNeon.withValues(alpha: 0.2),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: cyanNeon,
        unselectedLabelColor: textSecondary,
        indicatorColor: cyanNeon,
      ),
      useMaterial3: true,
    );
  }
}
