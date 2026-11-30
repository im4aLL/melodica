import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../core/models/album_palette.dart';

/// Resolved atmospheric gradient and high-contrast foreground colors for the
/// full-screen Now Playing sheet.
///
/// Dynamically derives tints from an [AlbumPalette] while guaranteeing readable
/// WCAG AA contrast in both Dark and Light themes.
@immutable
class NowPlayingAtmosphere {
  /// Creates a resolved [NowPlayingAtmosphere] color set.
  const NowPlayingAtmosphere({
    required this.brightness,
    required this.gradientTop,
    required this.gradientMid,
    required this.gradientBottom,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.controlSurface,
    required this.controlBorder,
    required this.artworkGlow,
  });

  /// Active theme brightness for this atmosphere.
  final Brightness brightness;

  /// Upper atmospheric backdrop gradient stop.
  final Color gradientTop;

  /// Middle atmospheric backdrop gradient stop.
  final Color gradientMid;

  /// Lower atmospheric backdrop gradient stop.
  final Color gradientBottom;

  /// Contrast-checked highlight accent color derived from album artwork.
  final Color accent;

  /// Low-opacity accent tint for active badges and pills.
  final Color accentSoft;

  /// High-contrast foreground color placed on top of [accent].
  final Color onAccent;

  /// Primary text and icon color over the atmospheric gradient.
  final Color textPrimary;

  /// Secondary metadata and inactive icon color over the atmospheric gradient.
  final Color textSecondary;

  /// Muted timestamp and caption color over the atmospheric gradient.
  final Color textMuted;

  /// Subtle translucent container fill for pills and action buttons.
  final Color controlSurface;

  /// Hairline border color for translucent pills and action buttons.
  final Color controlBorder;

  /// Ambient glow color applied softly beneath the large artwork frame.
  final Color artworkGlow;

  /// Returns a [LinearGradient] spanning the full-screen Now Playing canvas.
  LinearGradient get backgroundGradient => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const <double>[0.0, 0.46, 1.0],
        colors: <Color>[gradientTop, gradientMid, gradientBottom],
      );

  /// Resolves a contrast-safe [NowPlayingAtmosphere] from [palette] and
  /// [baseColors].
  factory NowPlayingAtmosphere.resolve({
    required AlbumPalette palette,
    required MelodicaColors baseColors,
  }) {
    final bool isDark = baseColors.brightness == Brightness.dark;

    final Color top = isDark
        ? Color.lerp(palette.backdropStart, palette.primaryAccent, 0.24)!
        : Color.lerp(baseColors.background, palette.primaryAccent, 0.20)!;
    final Color mid = isDark
        ? Color.lerp(palette.backdropStart, palette.backdropEnd, 0.45)!
        : Color.lerp(baseColors.background, palette.secondaryTint, 0.08)!;
    final Color bottom = isDark ? palette.backdropEnd : baseColors.background;

    final List<Color> backdropStops = <Color>[top, mid, bottom];

    final Color safeAccent = _ensureAccentContrast(
      seed: palette.primaryAccent,
      isDark: isDark,
      backgrounds: backdropStops,
      minContrast: 4.5,
    );

    const Color lightOnAccent = Color(0xFFF7F7FA);
    const Color darkOnAccent = Color(0xFF0E0E10);
    final Color onAccent = contrastRatio(safeAccent, lightOnAccent) >=
            contrastRatio(safeAccent, darkOnAccent)
        ? lightOnAccent
        : darkOnAccent;

    final Color primaryText = isDark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF111111);
    final Color secondaryText = _ensureTextContrast(
      seed: isDark ? const Color(0xFFD2D2DA) : const Color(0xFF45454C),
      isDark: isDark,
      backgrounds: backdropStops,
      minContrast: 4.5,
    );
    final Color mutedText = _ensureTextContrast(
      seed: isDark ? const Color(0xFFA8A8B3) : const Color(0xFF5A5A64),
      isDark: isDark,
      backgrounds: backdropStops,
      minContrast: 3.5,
    );

    return NowPlayingAtmosphere(
      brightness: baseColors.brightness,
      gradientTop: top,
      gradientMid: mid,
      gradientBottom: bottom,
      accent: safeAccent,
      accentSoft: safeAccent.withValues(alpha: isDark ? 0.22 : 0.14),
      onAccent: onAccent,
      textPrimary: primaryText,
      textSecondary: secondaryText,
      textMuted: mutedText,
      controlSurface: isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.05),
      controlBorder: isDark
          ? Colors.white.withValues(alpha: 0.14)
          : Colors.black.withValues(alpha: 0.10),
      artworkGlow: palette.primaryAccent.withValues(alpha: isDark ? 0.34 : 0.22),
    );
  }

  /// Linearly interpolates between two [NowPlayingAtmosphere] snapshots.
  static NowPlayingAtmosphere lerp(
    NowPlayingAtmosphere a,
    NowPlayingAtmosphere b,
    double t,
  ) {
    return NowPlayingAtmosphere(
      brightness: t < 0.5 ? a.brightness : b.brightness,
      gradientTop: Color.lerp(a.gradientTop, b.gradientTop, t)!,
      gradientMid: Color.lerp(a.gradientMid, b.gradientMid, t)!,
      gradientBottom: Color.lerp(a.gradientBottom, b.gradientBottom, t)!,
      accent: Color.lerp(a.accent, b.accent, t)!,
      accentSoft: Color.lerp(a.accentSoft, b.accentSoft, t)!,
      onAccent: Color.lerp(a.onAccent, b.onAccent, t)!,
      textPrimary: Color.lerp(a.textPrimary, b.textPrimary, t)!,
      textSecondary: Color.lerp(a.textSecondary, b.textSecondary, t)!,
      textMuted: Color.lerp(a.textMuted, b.textMuted, t)!,
      controlSurface: Color.lerp(a.controlSurface, b.controlSurface, t)!,
      controlBorder: Color.lerp(a.controlBorder, b.controlBorder, t)!,
      artworkGlow: Color.lerp(a.artworkGlow, b.artworkGlow, t)!,
    );
  }

  /// Computes the WCAG 2.1 contrast ratio between [first] and [second].
  static double contrastRatio(Color first, Color second) {
    final double lum1 = first.computeLuminance();
    final double lum2 = second.computeLuminance();
    final double brightest = math.max(lum1, lum2);
    final double darkest = math.min(lum1, lum2);

    return (brightest + 0.05) / (darkest + 0.05);
  }

  /// Adjusts [seed] lightness until it meets [minContrast] against every color
  /// in [backgrounds].
  static Color _ensureAccentContrast({
    required Color seed,
    required bool isDark,
    required List<Color> backgrounds,
    required double minContrast,
  }) {
    final HSLColor hsl = HSLColor.fromColor(seed);
    final double initialLightness = isDark
        ? hsl.lightness.clamp(0.62, 0.84)
        : hsl.lightness.clamp(0.22, 0.42);

    return _adjustLightnessForContrast(
      initialHsl: hsl.withLightness(initialLightness),
      isDark: isDark,
      backgrounds: backgrounds,
      minContrast: minContrast,
    );
  }

  /// Adjusts neutral text [seed] lightness until it meets [minContrast]
  /// against all [backgrounds].
  static Color _ensureTextContrast({
    required Color seed,
    required bool isDark,
    required List<Color> backgrounds,
    required double minContrast,
  }) {
    return _adjustLightnessForContrast(
      initialHsl: HSLColor.fromColor(seed),
      isDark: isDark,
      backgrounds: backgrounds,
      minContrast: minContrast,
    );
  }

  /// Steps [initialHsl] lightness toward lighter (in dark mode) or darker (in
  /// light mode) until [minContrast] is achieved against all [backgrounds].
  static Color _adjustLightnessForContrast({
    required HSLColor initialHsl,
    required bool isDark,
    required List<Color> backgrounds,
    required double minContrast,
  }) {
    HSLColor hsl = initialHsl;
    double lightness = hsl.lightness;
    Color candidate = hsl.toColor();

    while (_minContrast(candidate, backgrounds) < minContrast) {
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
      candidate = hsl.toColor();
    }

    return candidate;
  }

  /// Returns the lowest WCAG contrast ratio of [foreground] against all
  /// [backgrounds].
  static double _minContrast(Color foreground, List<Color> backgrounds) {
    double lowest = double.infinity;

    for (final Color bg in backgrounds) {
      final double ratio = contrastRatio(foreground, bg);
      if (ratio < lowest) {
        lowest = ratio;
      }
    }

    return lowest;
  }
}
