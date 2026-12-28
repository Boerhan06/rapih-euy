import 'package:flutter/material.dart';

/// Spacing, radius, and hit-target constants aligned with Laws of UX
/// (Proximity, Common Region, and Fitts's Law 44px minimum touch/click targets).
class AppSpacing {
  static const double xs = 4.0;
  static const double sm = 8.0;
  static const double md = 16.0;
  static const double lg = 24.0;
  static const double xl = 32.0;

  static const double cardRadius = 22.0;
  static const double modalRadius = 28.0;
  static const double pillRadius = 999.0;
  static const double minTapHeight = 44.0;
}

/// Corporate Crisp motion system constants following Material Design 3 curves
/// and reduced-motion accessibility resolution.
class AppMotion {
  static const Duration tooltip = Duration(milliseconds: 100);
  static const Duration quick = Duration(milliseconds: 140);
  static const Duration standard = Duration(milliseconds: 240);
  static const Duration emphasized = Duration(milliseconds: 340);
  static const Duration gauge = Duration(milliseconds: 650);

  static const Curve standardCurve = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve entranceCurve = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve exitCurve = Cubic(0.3, 0.0, 1.0, 1.0);

  static bool isReducedMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration resolve(BuildContext context, Duration base) =>
      isReducedMotion(context) ? Duration.zero : base;
}

class AppTheme {
  // Strict 2-Color Palette: Crisp White & Matcha
  static const Color background = Color(0xFFF7FBF8); // Ultra-soft white-matcha canvas
  static const Color surface = Color(0xFFFFFFFF); // Crisp pure white cards & sidebar
  static const Color surfaceOatmeal = Color(0xFFF1F7F3); // Matcha Mist subtle container fill
  static const Color matchaMist = Color(0xFFF1F7F3); // Matcha Mist alias
  static const Color matchaTint = Color(0xFFE2F0E6); // Soft Matcha pill / active nav bg
  static const Color matchaPastel = Color(0xFFE2F0E6); // Remapped to Matcha Tint
  static const Color matchaSoft = Color(0xFFA8CFB5); // Soft Matcha accent bar
  static const Color matchaPrimary = Color(0xFF3A7253); // Primary Matcha CTA & progress fill
  static const Color matchaDark = Color(0xFF1E3F2E); // Deep forest Matcha headings & emphasis

  // Backward-compatible legacy token aliases mapped strictly to White & Matcha
  static const Color butterPastel = Color(0xFFE2F0E6); // Mapped to Matcha Tint
  static const Color butterDark = Color(0xFF3A7253); // Mapped to Matcha Primary
  static const Color peachPastel = Color(0xFFECF5EF); // Mapped to soft Matcha Mist
  static const Color peachDark = Color(0xFF1E3F2E); // Mapped to Deep Matcha
  static const Color charcoal = Color(0xFF1E3F2E); // Deep forest Matcha
  static const Color charcoalLight = Color(0xFF2E5641); // Secondary forest Matcha

  // Semantic & Interaction Colors
  static const Color danger = Color(0xFFB43B3B); // Refined muted crimson (delete/error only)
  static const Color success = Color(0xFF3A7253); // Matcha Primary
  static const Color warning = Color(0xFF2E5641); // Deep Matcha accent
  static const Color focusRing = Color(0xFF3A7253);
  static const Color hoverOverlay = Color(0x0A1E3F2E);
  static const Color focusOverlay = Color(0x143A7253);

  // Text Colors
  static const Color textPrimary = Color(0xFF162B20); // Deep readable matcha-ink
  static const Color textSecondary = Color(0xFF526B5D); // Readable muted matcha
  static const Color textMuted = Color(0xFF60786B); // >= 4.5:1 AA contrast on #FFFFFF

  // Border & Dividers
  static const Color borderLight = Color(0xFFE1ECE4); // Clean matcha hairline
  static const Color borderMedium = Color(0xFFC4DEC9); // Soft matcha outline

  // Clearly Visible Soft Multi-Layer Elevation Shadows (Matcha-tinted)
  static List<BoxShadow> get softShadow => const [
        BoxShadow(
          color: Color(0x141E3F2E),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
        BoxShadow(
          color: Color(0x0A1E3F2E),
          blurRadius: 4,
          offset: Offset(0, 2),
        ),
      ];

  static List<BoxShadow> get cardShadow => const [
        BoxShadow(
          color: Color(0x181E3F2E),
          blurRadius: 24,
          offset: Offset(0, 8),
        ),
        BoxShadow(
          color: Color(0x0D1E3F2E),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
      ];

  static List<BoxShadow> get panelShadow => const [
        BoxShadow(
          color: Color(0x1C1E3F2E),
          blurRadius: 32,
          offset: Offset(0, 12),
        ),
        BoxShadow(
          color: Color(0x0F1E3F2E),
          blurRadius: 8,
          offset: Offset(0, 3),
        ),
      ];

  static List<BoxShadow> get liftShadow => const [
        BoxShadow(
          color: Color(0x241E3F2E),
          blurRadius: 36,
          offset: Offset(0, 14),
        ),
        BoxShadow(
          color: Color(0x121E3F2E),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get ctaShadow => const [
        BoxShadow(
          color: Color(0x333A7253),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ];

  static ThemeData get theme {
    final base = ThemeData.light(useMaterial3: true);
    final textTheme = base.textTheme.apply(
      fontFamily: 'PlusJakartaSans',
      bodyColor: textPrimary,
      displayColor: textPrimary,
    );

    return base.copyWith(
      scaffoldBackgroundColor: background,
      hoverColor: hoverOverlay,
      focusColor: focusOverlay,
      highlightColor: const Color(0x0D3A7253),
      splashColor: const Color(0x123A7253),
      colorScheme: const ColorScheme.light(
        primary: matchaPrimary,
        secondary: matchaTint,
        surface: surface,
        onPrimary: Colors.white,
        onSurface: textPrimary,
        error: danger,
      ),
      textTheme: textTheme.copyWith(
        displayLarge: textTheme.displayLarge?.copyWith(
          color: textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: textTheme.titleLarge?.copyWith(
          color: textPrimary,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: textTheme.titleMedium?.copyWith(
          color: textPrimary,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: textTheme.bodyLarge?.copyWith(
          color: textPrimary,
        ),
        bodyMedium: textTheme.bodyMedium?.copyWith(
          color: textSecondary,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.cardRadius),
          side: const BorderSide(color: borderLight, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.modalRadius),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return 8.0;
          }
          return 6.0;
        }),
        radius: const Radius.circular(AppSpacing.pillRadius),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.dragged)) {
            return matchaPrimary.withValues(alpha: 0.50);
          }
          if (states.contains(WidgetState.hovered)) {
            return matchaPrimary.withValues(alpha: 0.34);
          }
          return matchaPrimary.withValues(alpha: 0.18);
        }),
        trackColor: WidgetStateProperty.all(Colors.transparent),
        interactive: true,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 450),
        showDuration: const Duration(seconds: 3),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: matchaDark,
          borderRadius: BorderRadius.circular(10),
          boxShadow: softShadow,
        ),
        textStyle: const TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: matchaPrimary,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(AppSpacing.minTapHeight, AppSpacing.minTapHeight),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          ),
          textStyle: const TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          backgroundColor: surface,
          side: const BorderSide(color: borderMedium),
          minimumSize: const Size(AppSpacing.minTapHeight, AppSpacing.minTapHeight),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          ),
          textStyle: const TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: matchaPrimary,
          minimumSize: const Size(AppSpacing.minTapHeight, AppSpacing.minTapHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.pillRadius),
          ),
          textStyle: const TextStyle(
            fontFamily: 'PlusJakartaSans',
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize:
              const Size(AppSpacing.minTapHeight, AppSpacing.minTapHeight),
        ),
      ),
    );
  }
}
