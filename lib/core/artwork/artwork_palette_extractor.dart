import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/album_palette.dart';

/// Extracts dominant and vibrant accent [AlbumPalette] colors from raw RGBA
/// artwork pixels with WCAG 2.1 contrast guards.
abstract final class ArtworkPaletteExtractor {
  static const Color _defaultPrimary = Color(0xFF7A89FF);
  static const Color _defaultSecondary = Color(0xFF5663B8);
  static const Color _defaultBackdropStart = Color(0xFF141628);
  static const Color _defaultBackdropEnd = Color(0xFF0A0A10);

  /// Extracts a contrast-safe [AlbumPalette] from [rgbaBytes] (`RGBA8888`)
  /// of dimensions [width] x [height].
  static AlbumPalette extractFromRgba({
    required Uint8List rgbaBytes,
    required int width,
    required int height,
    String label = 'Extracted Artwork',
  }) {
    final int pixelCount = width * height;
    if (pixelCount <= 0 || rgbaBytes.length < pixelCount * 4) {
      return _fallbackPalette(label);
    }

    final Map<int, _ColorBucket> buckets = _quantizePixels(
      rgbaBytes: rgbaBytes,
      width: width,
      height: height,
    );

    if (buckets.isEmpty) {
      return _fallbackPalette(label);
    }

    final List<_ColorCandidate> candidates = <_ColorCandidate>[
      for (final _ColorBucket bucket in buckets.values)
        _ColorCandidate.fromBucket(bucket),
    ];

    final _ColorCandidate dominant = _pickDominant(candidates);
    final _ColorCandidate vibrant = _pickVibrantAccent(candidates, dominant);
    final Color secondary = _pickSecondaryTint(candidates, vibrant);

    final HSLColor domHsl = HSLColor.fromColor(dominant.color);
    final bool isMonochrome = domHsl.saturation < 0.08;
    final Color backdropStart = domHsl
        .withSaturation(
          isMonochrome ? 0.0 : domHsl.saturation.clamp(0.16, 0.52),
        )
        .withLightness(0.11)
        .toColor();
    final Color backdropEnd = domHsl
        .withSaturation(
          isMonochrome ? 0.0 : domHsl.saturation.clamp(0.12, 0.40),
        )
        .withLightness(0.05)
        .toColor();

    final Color safePrimary = _ensureAccentContrast(
      seed: vibrant.color,
      backgrounds: <Color>[backdropStart, backdropEnd],
      minContrast: 4.5,
    );

    final String id = AlbumPalette.encodeColors(
      primaryAccent: safePrimary,
      secondaryTint: secondary,
      backdropStart: backdropStart,
      backdropEnd: backdropEnd,
    );

    return AlbumPalette(
      id: id,
      label: label,
      primaryAccent: safePrimary,
      secondaryTint: secondary,
      backdropStart: backdropStart,
      backdropEnd: backdropEnd,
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

  /// Quantizes 2D-grid-sampled pixels into 5-bit RGB buckets so power-of-2
  /// dimensions do not alias onto a single column.
  static Map<int, _ColorBucket> _quantizePixels({
    required Uint8List rgbaBytes,
    required int width,
    required int height,
  }) {
    final int stepX = math.max(1, width ~/ 32);
    final int stepY = math.max(1, height ~/ 32);
    final Map<int, _ColorBucket> buckets = <int, _ColorBucket>{};

    for (int y = 0; y < height; y += stepY) {
      final int rowOffset = y * width;
      for (int x = 0; x < width; x += stepX) {
        final int offset = (rowOffset + x) * 4;
        final int alpha = rgbaBytes[offset + 3];
        if (alpha < 128) {
          continue;
        }

        final int r = rgbaBytes[offset];
        final int g = rgbaBytes[offset + 1];
        final int b = rgbaBytes[offset + 2];
        final int key = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3);

        final _ColorBucket? existing = buckets[key];
        if (existing == null) {
          buckets[key] = _ColorBucket(r: r, g: g, b: b);
        } else {
          existing.add(r, g, b);
        }
      }
    }

    return buckets;
  }

  /// Picks the dominant color bucket, preferring non-extreme lightness when
  /// a strong chromatic bucket exists.
  static _ColorCandidate _pickDominant(List<_ColorCandidate> candidates) {
    candidates.sort(
      (_ColorCandidate a, _ColorCandidate b) => b.count.compareTo(a.count),
    );
    final _ColorCandidate top = candidates.first;
    final int minCount = math.max(1, (top.count * 0.08).round());

    for (final _ColorCandidate candidate in candidates) {
      if (candidate.count < minCount) {
        break;
      }
      if (candidate.hsl.lightness >= 0.12 &&
          candidate.hsl.lightness <= 0.88 &&
          candidate.hsl.saturation >= 0.18) {
        return candidate;
      }
    }

    return top;
  }

  /// Picks the most vibrant accent candidate weighted by population and
  /// saturation.
  static _ColorCandidate _pickVibrantAccent(
    List<_ColorCandidate> candidates,
    _ColorCandidate dominant,
  ) {
    _ColorCandidate best = dominant;
    double bestScore = -1;

    for (final _ColorCandidate candidate in candidates) {
      final double l = candidate.hsl.lightness;
      if (l < 0.16 || l > 0.86) {
        continue;
      }
      final double score =
          candidate.count * (0.35 + candidate.hsl.saturation * 2.5);
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }

    return best;
  }

  /// Picks a complementary/analogous secondary tint distinct from [primary].
  static Color _pickSecondaryTint(
    List<_ColorCandidate> candidates,
    _ColorCandidate primary,
  ) {
    _ColorCandidate? distinct;
    double bestScore = -1;

    for (final _ColorCandidate candidate in candidates) {
      final double hueDiff =
          _hueDistance(candidate.hsl.hue, primary.hsl.hue);
      if (hueDiff < 24 ||
          candidate.hsl.lightness < 0.18 ||
          candidate.hsl.lightness > 0.82) {
        continue;
      }
      final double score =
          candidate.count * (0.3 + candidate.hsl.saturation * 2.0);
      if (score > bestScore) {
        bestScore = score;
        distinct = candidate;
      }
    }

    if (distinct != null) {
      return distinct.color;
    }

    final HSLColor shifted = primary.hsl
        .withHue((primary.hsl.hue + 32) % 360)
        .withLightness(primary.hsl.lightness.clamp(0.38, 0.62));
    return shifted.toColor();
  }

  /// Adjusts [seed] lightness until it meets [minContrast] against every color
  /// in [backgrounds].
  static Color _ensureAccentContrast({
    required Color seed,
    required List<Color> backgrounds,
    required double minContrast,
  }) {
    HSLColor hsl = HSLColor.fromColor(seed);
    double lightness = hsl.lightness.clamp(0.54, 0.82);
    if (hsl.saturation >= 0.08) {
      hsl = hsl.withSaturation(hsl.saturation.clamp(0.40, 0.88));
    } else {
      hsl = hsl.withSaturation(0.0);
    }
    hsl = hsl.withLightness(lightness);
    Color candidate = hsl.toColor();

    while (_minContrast(candidate, backgrounds) < minContrast &&
        lightness < 0.94) {
      lightness = (lightness + 0.04).clamp(0.0, 0.94);
      hsl = hsl.withLightness(lightness);
      candidate = hsl.toColor();
    }

    return candidate;
  }

  /// Returns the minimum WCAG contrast ratio of [foreground] against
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

  /// Computes circular hue distance in degrees `[0, 180]`.
  static double _hueDistance(double a, double b) {
    final double diff = (a - b).abs();
    return diff > 180 ? 360 - diff : diff;
  }

  /// Returns the default atmospheric palette when pixels are empty or invalid.
  static AlbumPalette _fallbackPalette(String label) {
    final String id = AlbumPalette.encodeColors(
      primaryAccent: _defaultPrimary,
      secondaryTint: _defaultSecondary,
      backdropStart: _defaultBackdropStart,
      backdropEnd: _defaultBackdropEnd,
    );
    return AlbumPalette(
      id: id,
      label: label,
      primaryAccent: _defaultPrimary,
      secondaryTint: _defaultSecondary,
      backdropStart: _defaultBackdropStart,
      backdropEnd: _defaultBackdropEnd,
    );
  }
}

/// Mutable RGB accumulator for a quantized color bucket.
class _ColorBucket {
  /// Creates a [_ColorBucket] seeded with the first pixel `(r, g, b)`.
  _ColorBucket({
    required int r,
    required int g,
    required int b,
  })  : count = 1,
        sumR = r,
        sumG = g,
        sumB = b;

  int count;
  int sumR;
  int sumG;
  int sumB;

  /// Adds another pixel `(r, g, b)` to this bucket.
  void add(int r, int g, int b) {
    count++;
    sumR += r;
    sumG += g;
    sumB += b;
  }
}

/// Immutable averaged color candidate with precomputed HSL representation.
class _ColorCandidate {
  /// Creates a [_ColorCandidate].
  const _ColorCandidate({
    required this.count,
    required this.color,
    required this.hsl,
  });

  /// Builds a [_ColorCandidate] from an accumulated [_ColorBucket].
  factory _ColorCandidate.fromBucket(_ColorBucket bucket) {
    final Color color = Color.fromARGB(
      255,
      bucket.sumR ~/ bucket.count,
      bucket.sumG ~/ bucket.count,
      bucket.sumB ~/ bucket.count,
    );
    return _ColorCandidate(
      count: bucket.count,
      color: color,
      hsl: HSLColor.fromColor(color),
    );
  }

  final int count;
  final Color color;
  final HSLColor hsl;
}
