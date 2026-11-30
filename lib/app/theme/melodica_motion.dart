import 'package:flutter/animation.dart';

/// Motion timing, curves, and tactile press-feedback tokens for Melodica.
abstract final class MelodicaMotion {
  /// 90ms instant feedback duration for press-down states.
  static const Duration instant = Duration(milliseconds: 90);

  /// 160ms fast transition duration for micro-interactions and toggles.
  static const Duration fast = Duration(milliseconds: 160);

  /// 260ms medium transition duration for sheets and surface cross-fades.
  static const Duration medium = Duration(milliseconds: 260);

  /// 400ms slow transition duration for ambient album-art tint shifts.
  static const Duration slow = Duration(milliseconds: 400);

  /// Standard easing curve for smooth UI transitions.
  static const Curve standard = Curves.easeOutCubic;

  /// Deceleration curve for entering sheets and overlays.
  static const Curve decelerate = Curves.easeOutQuart;

  /// Gentle overshoot curve for playful tactile releases.
  static const Curve spring = Curves.easeOutBack;

  /// Scale factor applied when a pressable element is held down.
  static const double pressScale = 0.97;

  /// Opacity applied when a pressable element is held down.
  static const double pressOpacity = 0.78;
}
