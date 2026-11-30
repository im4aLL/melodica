import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';

/// Flat tonal surface container for Melodica's minimalist UI.
///
/// Renders a solid, borderless tonal fill by default. Optional [borderColor]
/// or [showBorder] can add a crisp 1px hairline border when explicitly needed.
class TranslucentSurface extends StatelessWidget {
  /// Creates a flat tonal container.
  const TranslucentSurface({
    required this.child,
    super.key,
    this.padding,
    this.borderRadius = MelodicaRadii.card,
    this.tintColor,
    this.borderColor,
    this.showBorder = false,
    this.enableBlur = false,
    this.blurSigma = 16,
  });

  /// Content rendered inside the surface.
  final Widget child;

  /// Optional inner padding.
  final EdgeInsetsGeometry? padding;

  /// Corner radius for the container and clip.
  final BorderRadius borderRadius;

  /// Optional accent color blended subtly into the surface background.
  final Color? tintColor;

  /// Optional override for the 1px hairline border color.
  final Color? borderColor;

  /// Whether to render a 1px hairline border around the surface.
  final bool showBorder;

  /// Retained for API compatibility; flat surfaces omit backdrop blur.
  final bool enableBlur;

  /// Retained for API compatibility.
  final double blurSigma;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final Color baseColor = tintColor == null
        ? colors.surface
        : Color.alphaBlend(
            tintColor!.withValues(alpha: 0.08),
            colors.surface,
          );

    final BoxDecoration decoration = BoxDecoration(
      color: baseColor,
      borderRadius: borderRadius,
      border: (showBorder || borderColor != null)
          ? Border.all(
              color: borderColor ?? colors.borderHairline,
              width: MelodicaSpacing.hairline,
            )
          : null,
    );

    final Widget inner = padding == null
        ? child
        : Padding(
            padding: padding!,
            child: child,
          );

    return DecoratedBox(
      decoration: decoration,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: inner,
      ),
    );
  }
}
