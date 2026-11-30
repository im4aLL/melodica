import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';

/// Displays album artwork with a crisp hairline frame and a refined
/// atmospheric placeholder when artwork is missing or unavailable.
class ArtworkFrame extends StatelessWidget {
  /// Creates an artwork frame.
  const ArtworkFrame({
    super.key,
    this.imageProvider,
    this.size = 56,
    this.borderRadius = MelodicaRadii.artwork,
    this.placeholderTint,
    this.placeholderIcon = Icons.music_note_rounded,
  });

  /// Optional image provider for cached or embedded album artwork.
  final ImageProvider<Object>? imageProvider;

  /// Width and height of the square artwork frame.
  final double size;

  /// Corner radius of the frame.
  final BorderRadius borderRadius;

  /// Optional tint color used to subtly colorize the missing-art placeholder.
  final Color? placeholderTint;

  /// Icon rendered inside the missing-art placeholder.
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(
          color: colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: imageProvider != null
            ? Image(
                image: imageProvider!,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (
                  BuildContext context,
                  Object error,
                  StackTrace? stackTrace,
                ) {
                  return _MissingArtworkPlaceholder(
                    size: size,
                    tint: placeholderTint,
                    icon: placeholderIcon,
                  );
                },
              )
            : _MissingArtworkPlaceholder(
                size: size,
                tint: placeholderTint,
                icon: placeholderIcon,
              ),
      ),
    );
  }
}

/// Refined gradient and geometric icon placeholder for tracks without artwork.
class _MissingArtworkPlaceholder extends StatelessWidget {
  /// Creates a missing-artwork placeholder sized to [size].
  const _MissingArtworkPlaceholder({
    required this.size,
    required this.icon,
    this.tint,
  });

  final double size;
  final Color? tint;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final Color effectiveTint = tint ?? colors.accent;
    final double iconSize = (size * 0.38).clamp(16, 56);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color.alphaBlend(
              effectiveTint.withValues(alpha: 0.22),
              colors.surfaceElevated,
            ),
            colors.surface,
          ],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (size >= 72)
            Container(
              width: size * 0.62,
              height: size * 0.62,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.borderHairline,
                  width: MelodicaSpacing.hairline,
                ),
              ),
            ),
          Icon(
            icon,
            size: iconSize,
            color: colors.textSecondary.withValues(alpha: 0.8),
          ),
        ],
      ),
    );
  }
}
