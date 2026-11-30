import 'package:flutter/material.dart';

/// Corner radius tokens for Melodica surfaces, artwork, sheets, and pills.
abstract final class MelodicaRadii {
  /// 6px extra-small radius for compact badges and small artwork.
  static const double xs = 6;

  /// 10px small radius for track row thumbnails and input fields.
  static const double sm = 10;

  /// 14px medium radius for cards, tiles, and mini-player container.
  static const double md = 14;

  /// 20px large radius for featured cards and album artwork frames.
  static const double lg = 20;

  /// 28px extra-large radius for modal bottom sheets.
  static const double xl = 28;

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
