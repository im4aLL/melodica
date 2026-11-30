import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../library_models.dart';

/// Flat artist row displayed in the Library Artists segment.
class ArtistRowCard extends StatelessWidget {
  /// Creates an [ArtistRowCard].
  const ArtistRowCard({
    required this.artist,
    required this.onTap,
    super.key,
  });

  /// Aggregated artist metadata to display.
  final ArtistSummary artist;

  /// Callback invoked when the artist row is tapped.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(artist.paletteId);

    return PressableScale(
      semanticLabel: 'Open artist ${artist.name}',
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MelodicaSpacing.sm),
        child: Row(
          children: <Widget>[
            ArtworkFrame(
              size: 48,
              artworkCachePath: artist.artworkCachePath,
              borderRadius: MelodicaRadii.pillRadius,
              placeholderTint: palette.primaryAccent,
              placeholderIcon: Ionicons.person,
            ),
            const SizedBox(width: MelodicaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    artist.metadataSummary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Ionicons.chevronForward,
              color: colors.textMuted,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}

/// Borderless album tile displayed in the Library Albums segment.
class AlbumGridCard extends StatelessWidget {
  /// Creates an [AlbumGridCard].
  const AlbumGridCard({
    required this.album,
    required this.onTap,
    super.key,
  });

  /// Aggregated album metadata to display.
  final AlbumSummary album;

  /// Callback invoked when the album card is tapped.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(album.paletteId);
    final String trackWord = album.tracks.length == 1 ? 'track' : 'tracks';

    return PressableScale(
      semanticLabel: 'Open album ${album.title}',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (
                  BuildContext context,
                  BoxConstraints constraints,
                ) {
                  return ArtworkFrame(
                    size: constraints.biggest.shortestSide,
                    artworkCachePath: album.artworkCachePath,
                    borderRadius: MelodicaRadii.card,
                    placeholderTint: palette.primaryAccent,
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: MelodicaSpacing.xs),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MelodicaTypography.titleMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${album.artist} - ${album.tracks.length} $trackWord',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MelodicaTypography.bodySmall.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Flat borderless sort selector strip for the Library Songs segment.
class SongSortBar extends StatelessWidget {
  /// Creates a [SongSortBar].
  const SongSortBar({
    required this.activeOrder,
    required this.onSelectOrder,
    super.key,
  });

  /// Active sort order.
  final SongSortOrder activeOrder;

  /// Callback invoked when a sort chip is tapped.
  final ValueChanged<SongSortOrder> onSelectOrder;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          Icon(
            Ionicons.swapVertical,
            size: 16,
            color: colors.textMuted,
          ),
          const SizedBox(width: MelodicaSpacing.xs),
          ...SongSortOrder.values.map((SongSortOrder order) {
            final bool isSelected = order == activeOrder;
            return Padding(
              padding: const EdgeInsets.only(right: MelodicaSpacing.xs),
              child: PressableScale(
                semanticLabel: 'Sort by ${order.label}',
                onTap: () => onSelectOrder(order),
                child: AnimatedContainer(
                  duration: MelodicaMotion.fast,
                  curve: MelodicaMotion.standard,
                  padding: const EdgeInsets.symmetric(
                    horizontal: MelodicaSpacing.sm,
                    vertical: MelodicaSpacing.xxs + 2,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? colors.accent : colors.surface,
                    borderRadius: MelodicaRadii.pillRadius,
                  ),
                  child: Text(
                    order.label,
                    style: MelodicaTypography.labelSmall.copyWith(
                      color:
                          isSelected ? colors.onAccent : colors.textSecondary,
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
