import 'dart:ui';

import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';

/// Flat, softly translucent surface with a crisp 1px hairline border.
///
/// Replaces elevated Material cards with atmospheric depth, optional backdrop
/// blur, and optional subtle album-art accent tinting.
class TranslucentSurface extends StatelessWidget {
  /// Creates a flat translucent container with a hairline border.
  const TranslucentSurface({
    required this.child,
    super.key,
    this.padding,
    this.borderRadius = MelodicaRadii.card,
    this.tintColor,
    this.borderColor,
    this.enableBlur = false,
    this.blurSigma = 16,
  });

  /// Content rendered inside the surface.
  final Widget child;

  /// Optional inner padding.
  final EdgeInsetsGeometry? padding;

  /// Corner radius for the container and backdrop clip.
  final BorderRadius borderRadius;

  /// Optional accent color blended subtly into the surface background.
  final Color? tintColor;

  /// Optional override for the 1px hairline border color.
  final Color? borderColor;

  /// Whether to apply a frosted [BackdropFilter] blur behind the surface.
  final bool enableBlur;

  /// Gaussian blur sigma used when [enableBlur] is true.
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final Color baseColor = tintColor == null
        ? colors.surfaceTranslucent
        : Color.alphaBlend(
            tintColor!.withValues(alpha: 0.14),
            colors.surfaceTranslucent,
          );

    final BoxDecoration decoration = BoxDecoration(
      color: baseColor,
      borderRadius: borderRadius,
      border: Border.all(
        color: borderColor ?? colors.borderHairline,
        width: MelodicaSpacing.hairline,
      ),
    );

    final Widget inner = padding == null
        ? child
        : Padding(
            padding: padding!,
            child: child,
          );

    if (!enableBlur) {
      return DecoratedBox(
        decoration: decoration,
        child: ClipRRect(
          borderRadius: borderRadius,
          child: inner,
        ),
      );
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: DecoratedBox(
          decoration: decoration,
          child: inner,
        ),
      ),
    );
  }
}
