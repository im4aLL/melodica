import 'package:flutter/material.dart';

import 'melodica_colors.dart';

/// Centralized typography tokens for Melodica.
///
/// Pairs a geometric display family for editorial screen titles and track
/// headers with a clean sans-serif body family and tabular numerals for
/// timestamps and counters.
abstract final class MelodicaTypography {
  /// Geometric display font stack for screen headers and featured titles.
  static const String displayFontFamily = 'Outfit';

  /// Clean readable body font stack for lists, metadata, and controls.
  static const String bodyFontFamily = 'Inter';

  /// Fallback font families when custom font assets are not bundled.
  static const List<String> displayFallback = <String>[
    'Plus Jakarta Sans',
    'Space Grotesk',
    'sans-serif',
  ];

  /// Fallback font families for body copy.
  static const List<String> bodyFallback = <String>[
    'Roboto',
    'sans-serif',
  ];

  /// Large editorial display style for primary screen headers.
  static const TextStyle displayLarge = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFallback,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.12,
    letterSpacing: -0.7,
  );

  /// Medium display style for artist/album detail headers.
  static const TextStyle displayMedium = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFallback,
    fontSize: 24,
    fontWeight: FontWeight.w600,
    height: 1.18,
    letterSpacing: -0.4,
  );

  /// Section headline style.
  static const TextStyle headline = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFallback,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.24,
    letterSpacing: -0.25,
  );

  /// Track title style in Now Playing and featured cards.
  static const TextStyle titleLarge = TextStyle(
    fontFamily: displayFontFamily,
    fontFamilyFallback: displayFallback,
    fontSize: 18,
    fontWeight: FontWeight.w600,
    height: 1.28,
    letterSpacing: -0.2,
  );

  /// Row title style for track lists, albums, and playlists.
  static const TextStyle titleMedium = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    height: 1.32,
    letterSpacing: -0.1,
  );

  /// Primary body copy style.
  static const TextStyle bodyLarge = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 15,
    fontWeight: FontWeight.w400,
    height: 1.42,
  );

  /// Secondary metadata style (artist name, album subtitle).
  static const TextStyle bodyMedium = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.38,
  );

  /// Compact caption style.
  static const TextStyle bodySmall = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.34,
  );

  /// Medium label style for buttons, tabs, and segmented pills.
  static const TextStyle labelMedium = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.1,
  );

  /// Small uppercase/compact label style for badges and metadata tags.
  static const TextStyle labelSmall = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.3,
  );

  /// Tabular-numeral style for track durations, seek timestamps, and counts.
  static const TextStyle timestamp = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.2,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );

  /// Larger tabular-numeral style for prominent player scrubbers.
  static const TextStyle timestampLarge = TextStyle(
    fontFamily: bodyFontFamily,
    fontFamilyFallback: bodyFallback,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    height: 1.2,
    fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
  );

  /// Builds a Material [TextTheme] bound to [colors].
  static TextTheme textTheme(MelodicaColors colors) {
    return TextTheme(
      displayLarge: displayLarge.copyWith(color: colors.textPrimary),
      displayMedium: displayMedium.copyWith(color: colors.textPrimary),
      headlineMedium: headline.copyWith(color: colors.textPrimary),
      titleLarge: titleLarge.copyWith(color: colors.textPrimary),
      titleMedium: titleMedium.copyWith(color: colors.textPrimary),
      bodyLarge: bodyLarge.copyWith(color: colors.textPrimary),
      bodyMedium: bodyMedium.copyWith(color: colors.textSecondary),
      bodySmall: bodySmall.copyWith(color: colors.textMuted),
      labelMedium: labelMedium.copyWith(color: colors.textPrimary),
      labelSmall: labelSmall.copyWith(color: colors.textSecondary),
    );
  }
}
