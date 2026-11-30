import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Semantic color tokens for Melodica's atmospheric dark-first UI.
///
/// Registered as a [ThemeExtension] so any widget can read active colors via
/// `Theme.of(context).extension<MelodicaColors>()` or `context.melodicaColors`.
@immutable
class MelodicaColors extends ThemeExtension<MelodicaColors> {
  /// Creates a complete set of semantic colors for a Melodica theme.
  const MelodicaColors({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceTranslucent,
    required this.borderHairline,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.error,
    required this.onError,
  });

  /// Default dark palette using pure neutral charcoal surfaces and monochrome
  /// high-contrast foregrounds.
  static const MelodicaColors dark = MelodicaColors(
    brightness: Brightness.dark,
    background: Color(0xFF0E0E0E),
    surface: Color(0xFF181818),
    surfaceElevated: Color(0xFF222222),
    surfaceTranslucent: Color(0xFF161616),
    borderHairline: Color(0xFF242424),
    borderStrong: Color(0xFF383838),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF9A9A9A),
    textMuted: Color(0xFF666666),
    accent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFF242424),
    onAccent: Color(0xFF0E0E0E),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFF5A623),
    error: Color(0xFFEF5350),
    onError: Color(0xFFFFFFFF),
  );

  /// Flat light palette with crisp neutral off-white canvas and monochrome
  /// black controls.
  static const MelodicaColors light = MelodicaColors(
    brightness: Brightness.light,
    background: Color(0xFFF5F5F5),
    surface: Color(0xFFEBEBEB),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceTranslucent: Color(0xFFFFFFFF),
    borderHairline: Color(0xFFE2E2E2),
    borderStrong: Color(0xFFC8C8C8),
    textPrimary: Color(0xFF111111),
    textSecondary: Color(0xFF6B6B6B),
    textMuted: Color(0xFF9A9A9A),
    accent: Color(0xFF111111),
    accentSoft: Color(0xFFE5E5E5),
    onAccent: Color(0xFFFFFFFF),
    success: Color(0xFF16A34A),
    warning: Color(0xFFD97706),
    error: Color(0xFFDC2626),
    onError: Color(0xFFFFFFFF),
  );

  /// Theme brightness for these colors.
  final Brightness brightness;

  /// Primary scaffold and canvas background.
  final Color background;

  /// Standard card and container surface.
  final Color surface;

  /// Elevated surface for sheets, dialogs, and active controls.
  final Color surfaceElevated;

  /// Translucent surface for floating bars, overlays, and frosted cards.
  final Color surfaceTranslucent;

  /// Subtle 1px hairline border for flat depth separation.
  final Color borderHairline;

  /// Stronger hairline border for focused or active states.
  final Color borderStrong;

  /// High-emphasis text and primary icons.
  final Color textPrimary;

  /// Secondary metadata, artist names, and subtitles.
  final Color textSecondary;

  /// Muted captions, placeholders, and disabled labels.
  final Color textMuted;

  /// Active accent color (default or dynamically extracted from album art).
  final Color accent;

  /// Low-opacity accent tint for pills, badges, and subtle backdrops.
  final Color accentSoft;

  /// Contrasting foreground color placed on top of [accent].
  final Color onAccent;

  /// Positive status color (saved downloads, active sync).
  final Color success;

  /// Caution status color (queued/warning states).
  final Color warning;

  /// Error status color (failed downloads, validation errors).
  final Color error;

  /// Contrasting foreground color placed on top of [error].
  final Color onError;

  /// Returns a copy tinted with [albumAccent] adjusted to meet WCAG AA (>= 4.5:1)
  /// contrast against both [surface] and [background].
  MelodicaColors withAccent(Color albumAccent) {
    const double minContrast = 4.5;
    final bool isDark = brightness == Brightness.dark;
    HSLColor hsl = HSLColor.fromColor(albumAccent);
    double lightness = isDark
        ? hsl.lightness.clamp(0.58, 0.80)
        : hsl.lightness.clamp(0.24, 0.45);
    Color safeAccent = hsl.withLightness(lightness).toColor();

    while (_minSurfaceContrast(safeAccent) < minContrast) {
      if (isDark) {
        if (lightness >= 0.96) {
          break;
        }

        lightness = (lightness + 0.03).clamp(0.0, 0.96);
      } else {
        if (lightness <= 0.08) {
          break;
        }

        lightness = (lightness - 0.03).clamp(0.08, 1.0);
      }

      hsl = hsl.withLightness(lightness);
      safeAccent = hsl.toColor();
    }

    const Color lightForeground = Color(0xFFF4F5F7);
    const Color darkForeground = Color(0xFF0B0D12);
    final Color contrastingOnAccent =
        _contrastRatio(safeAccent, lightForeground) >=
                _contrastRatio(safeAccent, darkForeground)
            ? lightForeground
            : darkForeground;

    return copyWith(
      accent: safeAccent,
      accentSoft: safeAccent.withValues(alpha: isDark ? 0.18 : 0.12),
      onAccent: contrastingOnAccent,
    );
  }

  /// Computes the minimum WCAG contrast ratio of [candidate] against
  /// [surface] and [background].
  double _minSurfaceContrast(Color candidate) {
    return math.min(
      _contrastRatio(candidate, surface),
      _contrastRatio(candidate, background),
    );
  }

  /// Computes the WCAG 2.1 contrast ratio between [first] and [second].
  static double _contrastRatio(Color first, Color second) {
    final double lum1 = first.computeLuminance();
    final double lum2 = second.computeLuminance();
    final double brightest = math.max(lum1, lum2);
    final double darkest = math.min(lum1, lum2);

    return (brightest + 0.05) / (darkest + 0.05);
  }

  @override
  MelodicaColors copyWith({
    Brightness? brightness,
    Color? background,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceTranslucent,
    Color? borderHairline,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? accent,
    Color? accentSoft,
    Color? onAccent,
    Color? success,
    Color? warning,
    Color? error,
    Color? onError,
  }) {
    return MelodicaColors(
      brightness: brightness ?? this.brightness,
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceTranslucent: surfaceTranslucent ?? this.surfaceTranslucent,
      borderHairline: borderHairline ?? this.borderHairline,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      onAccent: onAccent ?? this.onAccent,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      onError: onError ?? this.onError,
    );
  }

  @override
  MelodicaColors lerp(ThemeExtension<MelodicaColors>? other, double t) {
    if (other is! MelodicaColors) {
      return this;
    }

    return MelodicaColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceTranslucent:
          Color.lerp(surfaceTranslucent, other.surfaceTranslucent, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      onError: Color.lerp(onError, other.onError, t)!,
    );
  }
}

/// Convenience accessor for [MelodicaColors] on [BuildContext].
extension MelodicaColorsContext on BuildContext {
  /// Returns the active [MelodicaColors] from the nearest [Theme], falling back
  /// to [MelodicaColors.dark] if no extension is registered.
  MelodicaColors get melodicaColors =>
      Theme.of(this).extension<MelodicaColors>() ?? MelodicaColors.dark;
}
