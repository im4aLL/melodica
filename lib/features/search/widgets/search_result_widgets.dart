import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../library/library_models.dart';
import '../../playlists/widgets/playlist_artwork_collage.dart';

/// Editorial section header separating grouped search result categories.
class SearchSectionHeader extends StatelessWidget {
  /// Creates a [SearchSectionHeader].
  const SearchSectionHeader({
    required this.title,
    required this.count,
    super.key,
  });

  /// Category title (e.g., `Songs`, `Artists`, `Albums`, `Playlists`).
  final String title;

  /// Number of matching results in this section.
  final int count;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.only(
          top: MelodicaSpacing.md,
          bottom: MelodicaSpacing.xs,
        ),
        child: Row(
          children: <Widget>[
            Text(
              title,
              style: MelodicaTypography.headline.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(width: MelodicaSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.xs,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: MelodicaRadii.pillRadius,
                border: Border.all(
                  color: colors.borderHairline,
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Text(
                '$count',
                style: MelodicaTypography.labelMedium.copyWith(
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

/// Flat album row displayed in grouped Search results.
class SearchAlbumTile extends StatelessWidget {
  /// Creates a [SearchAlbumTile].
  const SearchAlbumTile({
    required this.album,
    required this.onTap,
    super.key,
  });

  /// Album metadata to display.
  final AlbumSummary album;

  /// Callback invoked when the album row is tapped.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(album.paletteId);
    final String trackWord = album.tracks.length == 1 ? 'track' : 'tracks';

    return PressableScale(
      semanticLabel: 'Open album ${album.title}',
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MelodicaSpacing.sm),
        child: Row(
          children: <Widget>[
            ArtworkFrame(
              size: 46,
              artworkCachePath: album.artworkCachePath,
              borderRadius: MelodicaRadii.artwork,
              placeholderTint: palette.primaryAccent,
              placeholderIcon: Ionicons.discOutline,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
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
            ),
            Icon(
              Ionicons.chevronForward,
              size: 18,
              color: colors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// Flat playlist row displayed in grouped Search results.
class SearchPlaylistTile extends StatelessWidget {
  /// Creates a [SearchPlaylistTile].
  const SearchPlaylistTile({
    required this.playlist,
    required this.tracks,
    required this.onTap,
    super.key,
  });

  /// Playlist metadata to display.
  final Playlist playlist;

  /// Resolved tracks belonging to [playlist].
  final List<Track> tracks;

  /// Callback invoked when the playlist row is tapped.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final String songWord = tracks.length == 1 ? 'song' : 'songs';
    final String subtitle = playlist.isSmartList
        ? 'Smart List - ${tracks.length} $songWord'
        : '${tracks.length} $songWord';

    return PressableScale(
      semanticLabel: 'Open playlist ${playlist.name}',
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: MelodicaSpacing.sm),
        child: Row(
          children: <Widget>[
            PlaylistArtworkCollage(
              playlist: playlist,
              tracks: tracks,
              size: 46,
              borderRadius: MelodicaRadii.artwork,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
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
              size: 18,
              color: colors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
