import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'melodica_colors.dart';
import 'melodica_radii.dart';
import 'melodica_spacing.dart';
import 'melodica_typography.dart';

/// Builds Melodica's custom Dark (default) and Light [ThemeData].
///
/// Suppresses stock Material chrome (ripples, elevation shadows, stock AppBar
/// tinting, and FAB elevation) while preserving Material accessibility,
/// scrolling physics, and text input primitives.
abstract final class MelodicaTheme {
  /// Returns the dark-first [ThemeData], optionally tinted by [accentOverride].
  static ThemeData dark({Color? accentOverride}) {
    final MelodicaColors colors = accentOverride == null
        ? MelodicaColors.dark
        : MelodicaColors.dark.withAccent(accentOverride);

    return _buildTheme(colors: colors);
  }

  /// Returns the light [ThemeData], optionally tinted by [accentOverride].
  static ThemeData light({Color? accentOverride}) {
    final MelodicaColors colors = accentOverride == null
        ? MelodicaColors.light
        : MelodicaColors.light.withAccent(accentOverride);

    return _buildTheme(colors: colors);
  }

  /// Constructs a flat, hairline-bordered [ThemeData] from [colors].
  static ThemeData _buildTheme({required MelodicaColors colors}) {
    final bool isDark = colors.brightness == Brightness.dark;
    final TextTheme textTheme = MelodicaTypography.textTheme(colors);

    return ThemeData(
      useMaterial3: true,
      brightness: colors.brightness,
      scaffoldBackgroundColor: colors.background,
      canvasColor: colors.background,
      cardColor: colors.surface,
      dividerColor: colors.borderHairline,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: colors.accentSoft,
      colorScheme: ColorScheme(
        brightness: colors.brightness,
        primary: colors.accent,
        onPrimary: colors.onAccent,
        secondary: colors.accent,
        onSecondary: colors.onAccent,
        error: colors.error,
        onError: colors.onError,
        surface: colors.surface,
        onSurface: colors.textPrimary,
        outline: colors.borderHairline,
        outlineVariant: colors.borderStrong,
      ),
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        foregroundColor: colors.textPrimary,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: colors.background,
              )
            : SystemUiOverlayStyle.dark.copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: colors.background,
              ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        color: colors.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: MelodicaRadii.card,
          side: BorderSide(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        disabledElevation: 0,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 0,
        modalElevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        backgroundColor: colors.surfaceElevated,
        modalBackgroundColor: colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: MelodicaRadii.sheet,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.borderHairline,
        thickness: MelodicaSpacing.hairline,
        space: MelodicaSpacing.hairline,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        hintStyle: MelodicaTypography.bodyLarge.copyWith(
          color: colors.textMuted,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.md,
          vertical: MelodicaSpacing.sm,
        ),
        border: OutlineInputBorder(
          borderRadius: MelodicaRadii.card,
          borderSide: BorderSide(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: MelodicaRadii.card,
          borderSide: BorderSide(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: MelodicaRadii.card,
          borderSide: BorderSide(
            color: colors.accent,
            width: MelodicaSpacing.hairline,
          ),
        ),
      ),
      iconTheme: IconThemeData(
        color: colors.textPrimary,
        size: 22,
      ),
      extensions: <ThemeExtension<dynamic>>[
        colors,
      ],
    );
  }
}
