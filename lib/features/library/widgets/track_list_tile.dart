import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/translucent_surface.dart';

/// Reusable track list row for Library, Artist Detail, and Album Detail.
class TrackListTile extends StatelessWidget {
  /// Creates a [TrackListTile].
  const TrackListTile({
    required this.track,
    required this.isCurrent,
    required this.onTap,
    required this.onMorePressed,
    super.key,
    this.subtitle,
    this.trackIndexLabel,
  });

  /// Track metadata displayed in this row.
  final Track track;

  /// Whether this track is currently loaded in the playback controller.
  final bool isCurrent;

  /// Callback invoked when the row is tapped to start playback.
  final VoidCallback onTap;

  /// Callback invoked when the trailing overflow button is tapped.
  final VoidCallback onMorePressed;

  /// Optional custom subtitle overriding `artist - album`.
  final String? subtitle;

  /// Optional 2-digit track index shown instead of [ArtworkFrame] on albums.
  final String? trackIndexLabel;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);
    final String resolvedSubtitle = subtitle ?? '${track.artist} - ${track.album}';

    return PressableScale(
      semanticLabel: 'Play ${track.title} by ${track.artist}',
      onTap: onTap,
      child: TranslucentSurface(
        tintColor: isCurrent ? palette.primaryAccent : null,
        borderColor: isCurrent ? colors.accent : colors.borderHairline,
        padding: const EdgeInsets.fromLTRB(
          MelodicaSpacing.sm,
          MelodicaSpacing.sm,
          MelodicaSpacing.xs,
          MelodicaSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            if (trackIndexLabel != null)
              SizedBox(
                width: 34,
                child: Text(
                  trackIndexLabel!,
                  textAlign: TextAlign.center,
                  style: MelodicaTypography.timestamp.copyWith(
                    color: isCurrent ? colors.accent : colors.textMuted,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              )
            else
              ArtworkFrame(
                size: 46,
                placeholderTint: palette.primaryAccent,
              ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: isCurrent ? colors.accent : colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    resolvedSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (track.isFavorite) ...<Widget>[
              const SizedBox(width: MelodicaSpacing.xs),
              Icon(
                Icons.favorite_rounded,
                size: 14,
                color: colors.accent,
              ),
            ],
            const SizedBox(width: MelodicaSpacing.xs),
            Text(
              track.formattedDuration,
              style: MelodicaTypography.timestamp.copyWith(
                color: colors.textMuted,
              ),
            ),
            PressableScale(
              semanticLabel: 'More options for ${track.title}',
              onTap: onMorePressed,
              child: Padding(
                padding: const EdgeInsets.all(MelodicaSpacing.xs),
                child: Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
