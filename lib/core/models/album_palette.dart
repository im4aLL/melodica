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
}
