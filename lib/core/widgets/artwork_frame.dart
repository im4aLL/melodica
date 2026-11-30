import 'dart:io';

import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';

/// Displays borderless flat album artwork with a clean, vibrant color block
/// placeholder when artwork is missing or unavailable.
class ArtworkFrame extends StatelessWidget {
  /// Creates an artwork frame.
  const ArtworkFrame({
    super.key,
    this.imageProvider,
    this.artworkCachePath,
    this.size = 56,
    this.borderRadius = MelodicaRadii.artwork,
    this.placeholderTint,
    this.placeholderIcon = Ionicons.musicalNote,
  });

  /// Optional image provider for cached or embedded album artwork.
  final ImageProvider<Object>? imageProvider;

  /// Optional local filesystem path to a cached artwork thumbnail.
  final String? artworkCachePath;

  /// Width and height of the square artwork frame.
  final double size;

  /// Corner radius of the frame.
  final BorderRadius borderRadius;

  /// Optional tint color used to colorize the missing-art placeholder.
  final Color? placeholderTint;

  /// Icon rendered inside the missing-art placeholder.
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final int cachePx =
        (size * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 512);
    final ImageProvider<Object>? resolvedProvider = imageProvider ??
        ((artworkCachePath != null && artworkCachePath!.isNotEmpty)
            ? ResizeImage.resizeIfNeeded(
                cachePx,
                cachePx,
                FileImage(File(artworkCachePath!)),
              )
            : null);

    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: resolvedProvider != null
            ? Image(
                image: resolvedProvider,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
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

/// Clean flat placeholder for tracks and albums without embedded artwork.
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
    final bool hasTint = tint != null;
    final Color background = hasTint
        ? tint!.withValues(alpha: 0.88)
        : colors.surfaceElevated;
    final Color foreground = hasTint
        ? Colors.white.withValues(alpha: 0.9)
        : colors.textMuted;
    final double iconSize = (size * 0.38).clamp(16, 52);

    return ColoredBox(
      color: background,
      child: Center(
        child: Icon(
          icon,
          size: iconSize,
          color: foreground,
        ),
      ),
    );
  }
}
