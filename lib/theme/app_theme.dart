import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Anti-AI Editorial Manuscript design system tokens aligned 1:1 with thai-quran-web (iQra Foundation).
class AppThemeColors {
  final Color background;
  final Color surface;
  final Color surfaceMuted;
  final Color borderSoft;
  final Color foreground;
  final Color textStrong;
  final Color textMuted;
  final Color textInverse;
  final Color primary;
  final Color primaryHover;
  final Color primaryLight;
  final Color primaryLightBorder;
  final Color accent;
  final Color mushafGold;
  final Color mushafGoldHover;
  final Color mushafGoldSoft;
  final Color mushafGoldBorder;
  final Color success;
  final Color warning;
  final Color danger;
  final Color dangerSoft;

  const AppThemeColors({
    required this.background,
    required this.surface,
    required this.surfaceMuted,
    required this.borderSoft,
    required this.foreground,
    required this.textStrong,
    required this.textMuted,
    required this.textInverse,
    required this.primary,
    required this.primaryHover,
    required this.primaryLight,
    required this.primaryLightBorder,
    required this.accent,
    required this.mushafGold,
    required this.mushafGoldHover,
    required this.mushafGoldSoft,
    required this.mushafGoldBorder,
    required this.success,
    required this.warning,
    required this.danger,
    required this.dangerSoft,
  });

  /// Official iQra Editorial Manuscript palette (warm parchment, deep jade emerald, and manuscript gold).
  factory AppThemeColors.teal({required bool isDark}) {
    if (isDark) {
      return const AppThemeColors(
        background: Color(0xFF131210),
        surface: Color(0xFF1C1B18),
        surfaceMuted: Color(0xFF24231F),
        borderSoft: Color(0xFF2E2C27),
        foreground: Color(0xFFD8D4CD),
        textStrong: Color(0xFFFAF6EE),
        textMuted: Color(0xFF96928A),
        textInverse: Color(0xFF131210),
        primary: Color(0xFF4A9E89),
        primaryHover: Color(0xFF3B8270),
        primaryLight: Color(0xFF162420),
        primaryLightBorder: Color(0xFF233A33),
        accent: Color(0xFFCCA252),
        mushafGold: Color(0xFFCCA252),
        mushafGoldHover: Color(0xFFB88B39),
        mushafGoldSoft: Color(0xFF292013),
        mushafGoldBorder: Color(0xFF553D1E),
        success: Color(0xFF4A9E89),
        warning: Color(0xFFCCA252),
        danger: Color(0xFFD97777),
        dangerSoft: Color(0xFF321715),
      );
    }
    return const AppThemeColors(
      background: Color(0xFFFBF9F5),
      surface: Color(0xFFFFFFFF),
      surfaceMuted: Color(0xFFF7F5EE),
      borderSoft: Color(0xFFE8E3D7),
      foreground: Color(0xFF42524A),
      textStrong: Color(0xFF1C2520),
      textMuted: Color(0xFF708078),
      textInverse: Color(0xFFFFFFFF),
      primary: Color(0xFF0E5A4A),
      primaryHover: Color(0xFF0A4437),
      primaryLight: Color(0xFFEAF2EE),
      primaryLightBorder: Color(0xFFB7D4C7),
      accent: Color(0xFF8A6530),
      mushafGold: Color(0xFF8A6530),
      mushafGoldHover: Color(0xFF735424),
      mushafGoldSoft: Color(0xFFF6EFE3),
      mushafGoldBorder: Color(0xFFD7C299),
      success: Color(0xFF296455),
      warning: Color(0xFF8A6530),
      danger: Color(0xFFA34C43),
      dangerSoft: Color(0xFFFAF0EE),
    );
  }
}

/// Canonical 4-color brightened Tajweed palette matching `src/lib/tajweedService.ts` in thai-quran-web.
class TajweedPalette {
  static Color? getColor(String className, {required bool isDark}) {
    final sanitized = className
        .replaceAll("'", '')
        .replaceAll('"', '')
        .trim()
        .toLowerCase();
    switch (sanitized) {
      // Group 1 — Emerald Green: Ghunnah, Idgham (with Ghunnah), Ikhfa, Iqlab
      case 'ghunnah':
      case 'idgham':
      case 'idgham_ghunnah':
      case 'idgham_shafawi':
      case 'idgham_muthamaasilayn':
      case 'ikhfa':
      case 'ikhafa':
      case 'ikhfa_shafawi':
      case 'ikhafa_shafawi':
      case 'iqlab':
        return isDark ? const Color(0xFF7EE07E) : const Color(0xFF2B8A3E);
      // Group 2 — Blue: Qalqalah
      case 'qalqalah':
      case 'qalaqah':
        return isDark ? const Color(0xFF8CB4F0) : const Color(0xFF3B66A8);
      // Group 3 — Red: Madd 2–5 Harakat
      case 'madda_normal':
      case 'madda_permissible':
      case 'madda_obligatory':
      case 'madda_obligatory_monfasel':
      case 'madda_obligatory_mottasel':
      case 'madd':
        return isDark ? const Color(0xFFF27D7D) : const Color(0xFFC93B3B);
      // Group 3b — Deep Crimson: Madd Lazim 6 Harakat
      case 'madda_necessary':
        return isDark ? const Color(0xFFFF9494) : const Color(0xFFA11D2D);
      // Group 4 — Neutral Grey: Silent & Assimilated without Ghunnah
      case 'ham_wasl':
      case 'laam_shamsiyah':
      case 'silent':
      case 'slnt':
      case 'idgham_wo_ghunnah':
      case 'idgham_mutajanisayn':
      case 'idgham_mutaqaribayn':
        return isDark ? const Color(0xFFA8A49A) : const Color(0xFF9E988E);
      default:
        return null;
    }
  }
}

class AppTheme {
  /// Standard geometry radius for crisp editorial containers (`rounded-xl` = 12.0px)
  static const radius = 12.0;

  /// Compact badge / chip radius (`rounded-lg` = 8.0px)
  static const radiusSm = 8.0;

  /// Mushaf book spread outer frame radius (`rounded-2xl` = 16.0px)
  static const radiusLg = 16.0;

  static Future<void> prewarmFonts() async {
    Future<void> loadUthmanic() async {
      try {
        final fontLoader = FontLoader('UthmanicHafs');
        fontLoader.addFont(rootBundle.load('assets/fonts/UthmanicHafs.ttf'));
        await fontLoader.load();
      } catch (e) {
        debugPrint('Error pre-warming UthmanicHafs font: $e');
      }
    }

    Future<void> loadGoogleFonts() async {
      try {
        await GoogleFonts.pendingFonts([
          GoogleFonts.notoSansThai(fontWeight: FontWeight.w400),
          GoogleFonts.notoSansThai(fontWeight: FontWeight.w500),
          GoogleFonts.notoSansThai(fontWeight: FontWeight.w600),
          GoogleFonts.notoSansThai(fontWeight: FontWeight.w700),
          GoogleFonts.sarabun(fontWeight: FontWeight.w400),
          GoogleFonts.sarabun(fontWeight: FontWeight.w500),
          GoogleFonts.sarabun(fontWeight: FontWeight.w600),
          GoogleFonts.sarabun(fontWeight: FontWeight.w700),
          GoogleFonts.notoSans(fontWeight: FontWeight.w400),
          GoogleFonts.notoSans(fontWeight: FontWeight.w500),
          GoogleFonts.notoSans(fontWeight: FontWeight.w600),
          GoogleFonts.notoSans(fontWeight: FontWeight.w700),
        ]).timeout(const Duration(seconds: 3));
      } catch (e) {
        debugPrint('Error pre-warming Google Fonts: $e');
      }
    }

    await Future.wait([loadUthmanic(), loadGoogleFonts()]);
  }

  /// Returns the system bar overlay style matching the theme brightness.
  static SystemUiOverlayStyle statusBarOverlayStyle({required bool isDark}) {
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  /// Returns the theme color tokens.
  static AppThemeColors colors({
    required bool isDark,
    String palette = 'teal',
  }) {
    return AppThemeColors.teal(isDark: isDark);
  }

  static TextTheme applyTextLocale(TextTheme theme, Locale? locale) {
    TextStyle? normalizeStyle(TextStyle? style) =>
        style?.copyWith(locale: locale, letterSpacing: 0);
    return theme.copyWith(
      displayLarge: normalizeStyle(theme.displayLarge),
      displayMedium: normalizeStyle(theme.displayMedium),
      displaySmall: normalizeStyle(theme.displaySmall),
      headlineLarge: normalizeStyle(theme.headlineLarge),
      headlineMedium: normalizeStyle(theme.headlineMedium),
      headlineSmall: normalizeStyle(theme.headlineSmall),
      titleLarge: normalizeStyle(theme.titleLarge),
      titleMedium: normalizeStyle(theme.titleMedium),
      titleSmall: normalizeStyle(theme.titleSmall),
      bodyLarge: normalizeStyle(theme.bodyLarge),
      bodyMedium: normalizeStyle(theme.bodyMedium),
      bodySmall: normalizeStyle(theme.bodySmall),
      labelLarge: normalizeStyle(theme.labelLarge),
      labelMedium: normalizeStyle(theme.labelMedium),
      labelSmall: normalizeStyle(theme.labelSmall),
    );
  }

  /// Builds Material 3 ThemeData bridge using web theme tokens and language-appropriate typography.
  static ThemeData toThemeData({
    required bool isDark,
    String palette = 'teal',
    String languageCode = 'th',
    bool applyThaiWordBreakLocale = false,
  }) {
    final c = colors(isDark: isDark, palette: palette);
    final baseTheme = ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
    );
    final isThai = languageCode == 'th';
    final effectiveLocale =
        (isThai || applyThaiWordBreakLocale) ? const Locale('th', 'TH') : null;
    final textTheme = applyTextLocale(
      (isThai
              ? GoogleFonts.notoSansThaiTextTheme(baseTheme.textTheme)
              : GoogleFonts.notoSansTextTheme(baseTheme.textTheme))
          .apply(bodyColor: c.textStrong, displayColor: c.textStrong),
      effectiveLocale,
    );

    final defaultFontFamily = isThai
        ? GoogleFonts.notoSansThai().fontFamily
        : GoogleFonts.notoSans().fontFamily;

    return ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      primaryColor: c.primary,
      scaffoldBackgroundColor: c.background,
      fontFamily: defaultFontFamily,
      textTheme: textTheme,
      primaryTextTheme: textTheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
        },
      ),

      colorScheme: ColorScheme(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: c.primary,
        onPrimary: c.textInverse,
        primaryContainer: c.primaryLight,
        onPrimaryContainer: c.primary,
        secondary: c.mushafGold,
        onSecondary: c.textInverse,
        secondaryContainer: c.mushafGoldSoft,
        onSecondaryContainer: c.mushafGold,
        tertiary: c.mushafGold,
        onTertiary: c.textInverse,
        surface: c.surface,
        onSurface: c.textStrong,
        surfaceContainerLow: c.surfaceMuted,
        onSurfaceVariant: c.foreground,
        outline: c.borderSoft,
        outlineVariant: c.borderSoft,
        error: c.danger,
        onError: Colors.white,
      ),

      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: c.borderSoft, width: 1),
        ),
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: statusBarOverlayStyle(isDark: isDark),
        iconTheme: IconThemeData(color: c.textStrong),
        titleTextStyle: isThai
            ? GoogleFonts.notoSansThai(
                color: c.textStrong,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ).copyWith(locale: effectiveLocale)
            : GoogleFonts.notoSans(
                color: c.textStrong,
                fontSize: 20,
                fontWeight: FontWeight.w700,
              ).copyWith(locale: effectiveLocale),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: c.borderSoft, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: c.borderSoft, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: c.primary, width: 1.5),
        ),
      ),

      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.primary,
        disabledColor: c.surfaceMuted,
        side: BorderSide(color: c.borderSoft, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        labelStyle: (isThai
                ? GoogleFonts.notoSansThai(
                    color: c.textStrong,
                    fontWeight: FontWeight.w600,
                  )
                : GoogleFonts.notoSans(
                    color: c.textStrong,
                    fontWeight: FontWeight.w600,
                  ))
            .copyWith(locale: effectiveLocale, letterSpacing: 0),
        secondaryLabelStyle: (isThai
                ? GoogleFonts.notoSansThai(
                    color: c.textInverse,
                    fontWeight: FontWeight.w600,
                  )
                : GoogleFonts.notoSans(
                    color: c.textInverse,
                    fontWeight: FontWeight.w600,
                  ))
            .copyWith(locale: effectiveLocale, letterSpacing: 0),
      ),

      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        elevation: 0,
        indicatorColor: c.primaryLight,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: c.primary, size: 24);
          }
          return IconThemeData(color: c.textMuted, size: 24);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          final color = isSelected ? c.primary : c.textMuted;
          final weight = isSelected ? FontWeight.w700 : FontWeight.w500;
          return isThai
              ? GoogleFonts.notoSansThai(
                  color: color,
                  fontWeight: weight,
                  fontSize: 12,
                ).copyWith(locale: effectiveLocale)
              : GoogleFonts.notoSans(
                  color: color,
                  fontWeight: weight,
                  fontSize: 12,
                ).copyWith(locale: effectiveLocale);
        }),
      ),

      dividerTheme: DividerThemeData(
        color: c.borderSoft,
        space: 1,
        thickness: 1,
      ),
    );
  }
}

extension BuildContextThemeExt on BuildContext {
  ThemeData get theme => Theme.of(this);
  ColorScheme get colorScheme => Theme.of(this).colorScheme;

  AppThemeColors get appColors => AppTheme.colors(
    isDark: Theme.of(this).brightness == Brightness.dark,
    palette: 'teal',
  );
}
