import 'package:flutter/material.dart';

/// Pro Dark Studio GMTPC theme tokens.
class GmtpcTheme {
  GmtpcTheme._();

  static const Color windowBg = Color(0xFF111318);
  static const Color mainBg = Color(0xFF111318);
  static const Color studioBg = Color(0xFF14171E);
  static const Color viewportBg = Color(0xFF0C0E12);
  static const Color cardBg = Color(0xFF181B22);
  static const Color cardCyanBg = Color(0xFF1C222E);
  static const Color subpanelBg = Color(0xFF13161C);
  static const Color barBg = Color(0xFF151820);
  static const Color studioCardBg = Color(0xFF1B1F28);
  static const Color miniBarBg = Color(0xF2161922);

  static const Color border = Color(0xFF262B36);
  static const Color borderSubtle = Color(0xFF1F242E);

  static const Color cyanNeon = Color(0xFF38BDF8);
  static const Color cyanBright = Color(0xFF7DD3FC);
  static const Color amberGold = Color(0xFFF59E0B);
  static const Color yellowHover = Color(0xFFFBBF24);
  static const Color emeraldGreen = Color(0xFF22C55E);
  static const Color crimsonRed = Color(0xFFEF4444);
  static const Color crimsonDark = Color(0xFFDC2626);
  static const Color softRed = Color(0xFFF87171);
  static const Color neonPink = Color(0xFFEC4899);
  static const Color infoBlue = Color(0xFF60A5FA);

  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);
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
