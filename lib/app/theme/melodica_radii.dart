import 'package:flutter/material.dart';

/// Corner radius tokens for Melodica surfaces, artwork, sheets, and pills.
abstract final class MelodicaRadii {
  /// 6px extra-small radius for compact badges and small artwork.
  static const double xs = 6;

  /// 8px small radius for track row thumbnails and compact controls.
  static const double sm = 8;

  /// 12px medium radius for flat cards, inputs, and tiles.
  static const double md = 12;

  /// 16px large radius for featured cards and album artwork frames.
  static const double lg = 16;

  /// 24px extra-large radius for modal bottom sheets.
  static const double xl = 24;

  /// Full pill radius for segmented controls and chips.
  static const double pill = 999;

  /// Standard card border radius.
  static const BorderRadius card = BorderRadius.all(Radius.circular(md));

  /// Standard list-row artwork border radius.
  static const BorderRadius artwork = BorderRadius.all(Radius.circular(sm));

  /// Large featured artwork border radius.
  static const BorderRadius artworkLarge = BorderRadius.all(
    Radius.circular(lg),
  );

  /// Top-rounded border radius for custom bottom sheets.
  static const BorderRadius sheet = BorderRadius.vertical(
    top: Radius.circular(xl),
  );

  /// Pill border radius.
  static const BorderRadius pillRadius = BorderRadius.all(
    Radius.circular(pill),
  );
}
