import 'package:flutter/material.dart';

/// Provides shell layout clearance metrics to nested tab screens.
///
/// Ensures scrollable content inside each tab pads past the floating
/// mini-player and custom bottom navigation bar.
class MelodicaShellScope extends InheritedWidget {
  /// Creates a [MelodicaShellScope] with [bottomInset].
  const MelodicaShellScope({
    required this.bottomInset,
    required super.child,
    super.key,
  });

  /// Default fallback bottom clearance when no [MelodicaShellScope] is mounted.
  static const double defaultBottomInset = 176;

  /// Total bottom clearance in logical pixels required to clear the
  /// mini-player, bottom navigation bar, and system gesture inset.
  final double bottomInset;

  /// Computes the bottom clearance for [context], accounting for system bottom
  /// padding and accessibility text scaling.
  static double computeBottomInset(BuildContext context) {
    final double safeBottom = MediaQuery.paddingOf(context).bottom;
    final double scaleFactor = MediaQuery.textScalerOf(context).scale(1.0);
    final double textScaleAllowance =
        (scaleFactor - 1.0).clamp(0.0, 1.5) * 28.0;

    return defaultBottomInset + safeBottom + textScaleAllowance;
  }

  /// Returns the bottom content inset from the nearest [MelodicaShellScope],
  /// falling back to [computeBottomInset].
  static double bottomInsetOf(BuildContext context) {
    final MelodicaShellScope? scope =
        context.dependOnInheritedWidgetOfExactType<MelodicaShellScope>();

    if (scope != null) {
      return scope.bottomInset;
    }

    return computeBottomInset(context);
  }

  @override
  bool updateShouldNotify(covariant MelodicaShellScope oldWidget) {
    return oldWidget.bottomInset != bottomInset;
  }
}
