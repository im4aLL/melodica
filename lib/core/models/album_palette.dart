import 'package:flutter/material.dart';

/// Represents an atmospheric color palette derived from album artwork.
@immutable
class AlbumPalette {
  /// Creates an [AlbumPalette] for dynamic UI tinting.
  const AlbumPalette({
    required this.id,
    required this.label,
    required this.primaryAccent,
    required this.secondaryTint,
    required this.backdropStart,
    required this.backdropEnd,
  });

  /// Palette identifier referenced by [Track.paletteId].
  final String id;

  /// Human-readable album or mood label.
  final String label;

  /// Dominant accent color used for progress highlights and controls.
  final Color primaryAccent;

  /// Secondary complementary tint for subtle gradients and artwork placeholders.
  final Color secondaryTint;

  /// Deep atmospheric gradient start color for the Now Playing backdrop.
  final Color backdropStart;

  /// Deep atmospheric gradient end color for the Now Playing backdrop.
  final Color backdropEnd;

  static const String _encodedPrefix = 'pal_v1_';

  /// Encodes this palette's 4 colors into a deterministic `palette_id` string
  /// suitable for SQLite persistence.
  static String encodeColors({
    required Color primaryAccent,
    required Color secondaryTint,
    required Color backdropStart,
    required Color backdropEnd,
  }) {
    return '$_encodedPrefix'
        '${_toHex(primaryAccent)}_'
        '${_toHex(secondaryTint)}_'
        '${_toHex(backdropStart)}_'
        '${_toHex(backdropEnd)}';
  }

  /// Parses an encoded `palette_id` produced by [encodeColors], or returns
  /// `null` when [paletteId] is not an encoded extracted palette.
  static AlbumPalette? tryParse(
    String? paletteId, {
    String label = 'Extracted Artwork',
  }) {
    if (paletteId == null || !paletteId.startsWith(_encodedPrefix)) {
      return null;
    }

    final List<String> parts =
        paletteId.substring(_encodedPrefix.length).split('_');
    if (parts.length != 4) {
      return null;
    }

    final Color? primary = _fromHex(parts[0]);
    final Color? secondary = _fromHex(parts[1]);
    final Color? start = _fromHex(parts[2]);
    final Color? end = _fromHex(parts[3]);

    if (primary == null || secondary == null || start == null || end == null) {
      return null;
    }

    return AlbumPalette(
      id: paletteId,
      label: label,
      primaryAccent: primary,
      secondaryTint: secondary,
      backdropStart: start,
      backdropEnd: end,
    );
  }

  /// Formats [color] as an 8-character lowercase ARGB hex string.
  static String _toHex(Color color) {
    return color.toARGB32().toRadixString(16).padLeft(8, '0');
  }

  /// Parses an 8-character ARGB hex string into a [Color], or `null` if invalid.
  static Color? _fromHex(String hex) {
    if (hex.length != 8) {
      return null;
    }
    final int? value = int.tryParse(hex, radix: 16);
    if (value == null) {
      return null;
    }
    return Color(value);
  }
}
