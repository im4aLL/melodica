import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../features/library/library_controller.dart';
import '../theme/melodica_spacing.dart';

/// Provides shell layout clearance metrics and theme controls to nested tab
/// screens.
///
/// Ensures scrollable content inside each tab pads past the floating
/// mini-player, custom bottom navigation bar, and active soft keyboard, while
/// letting nested routes (such as Settings) read and update [themeMode] live.
class MelodicaShellScope extends InheritedWidget {
  /// Creates a [MelodicaShellScope] with [bottomInset], optional [themeMode],
  /// optional [onThemeModeChanged], and optional [libraryController].
  const MelodicaShellScope({
    required this.bottomInset,
    required super.child,
    this.themeMode = ThemeMode.dark,
    this.onThemeModeChanged = _noopThemeModeChanged,
    this.libraryController,
    super.key,
  });

  /// Default no-op callback when [MelodicaShellScope] is mounted in isolation.
  static void _noopThemeModeChanged(ThemeMode mode) {}

  /// Default fallback bottom clearance when no [MelodicaShellScope] is mounted.
  static const double defaultBottomInset = 176;

  /// Total bottom clearance in logical pixels required to clear the
  /// mini-player, bottom navigation bar, and system gesture or keyboard inset.
  final double bottomInset;

  /// Active app-wide [ThemeMode] (`dark`, `light`, or `system`).
  final ThemeMode themeMode;

  /// Callback that updates the active app-wide [ThemeMode].
  final ValueChanged<ThemeMode> onThemeModeChanged;

  /// Optional controller managing runtime permissions, MediaStore sync, and
  /// device file deletion.
  final LibraryController? libraryController;

  /// Computes the bottom clearance for [context], accounting for system bottom
  /// padding, soft keyboard view insets, and accessibility text scaling.
  static double computeBottomInset(BuildContext context) {
    final double safeBottom = MediaQuery.paddingOf(context).bottom;
    final double keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final double scaleFactor = MediaQuery.textScalerOf(context).scale(1.0);
    final double textScaleAllowance =
        (scaleFactor - 1.0).clamp(0.0, 1.5) * 28.0;
    final double shellClearance =
        defaultBottomInset + safeBottom + textScaleAllowance;

    return math.max(shellClearance, keyboardBottom + MelodicaSpacing.md);
  }

  /// Returns the nearest [MelodicaShellScope], or `null` if none is mounted.
  static MelodicaShellScope? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MelodicaShellScope>();
  }

  /// Returns the bottom content inset from the nearest [MelodicaShellScope],
  /// falling back to [computeBottomInset].
  static double bottomInsetOf(BuildContext context) {
    final MelodicaShellScope? scope = maybeOf(context);

    if (scope != null) {
      return scope.bottomInset;
    }

    return computeBottomInset(context);
  }

  @override
  bool updateShouldNotify(covariant MelodicaShellScope oldWidget) {
    return oldWidget.bottomInset != bottomInset ||
        oldWidget.themeMode != themeMode ||
        oldWidget.libraryController != libraryController;
  }
}
