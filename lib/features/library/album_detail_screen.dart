import 'package:flutter/material.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/track.dart';
import '../../core/widgets/artwork_frame.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/widgets/translucent_surface.dart';
import '../player/mock_playback_controller.dart';
import 'library_models.dart';
import 'widgets/track_list_tile.dart';
import 'widgets/track_overflow_sheet.dart';

/// Nested Album Detail screen displaying artwork, metadata, Play/Shuffle
/// controls, and an ordered tracklist.
class AlbumDetailScreen extends StatelessWidget {
  /// Creates an [AlbumDetailScreen] for [album].
  const AlbumDetailScreen({
    required this.album,
    required this.controller,
    super.key,
  });

  /// Album metadata and initial tracklist.
  final AlbumSummary album;

  /// Shared playback controller for track playback and favorite/delete updates.
  final MockPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) {
          final List<Track> liveTracks = _resolveAlbumTracks(controller.tracks);
          final AlbumPalette palette =
              MockFixtures.paletteById(album.paletteId);
          final String? activeTrackId = controller.currentTrack?.id;

          return Column(
            children: <Widget>[
              EditorialHeader(
                title: album.title,
                subtitle: album.artist,
                compact: true,
                leading: PressableScale(
                  semanticLabel: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                  child: Padding(
                    padding: const EdgeInsets.all(MelodicaSpacing.xs),
                    child: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  slivers: <Widget>[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        MelodicaSpacing.screenHorizontal,
                        MelodicaSpacing.xs,
                        MelodicaSpacing.screenHorizontal,
                        MelodicaSpacing.md,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: _AlbumHeroCard(
                          album: album,
                          tracks: liveTracks,
                          palette: palette,
                          onPlay: liveTracks.isEmpty
                              ? null
                              : () => controller.playTrack(
                                    liveTracks.first,
                                    queue: liveTracks,
                                  ),
                          onShuffle: liveTracks.isEmpty
                              ? null
                              : () => controller.playShuffled(liveTracks),
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        MelodicaSpacing.screenHorizontal,
                        0,
                        MelodicaSpacing.screenHorizontal,
                        bottomInset,
                      ),
                      sliver: SliverList.separated(
                        itemCount: liveTracks.length,
                        separatorBuilder: (BuildContext context, int index) {
                          return const SizedBox(
                            height: MelodicaSpacing.listItemGap,
                          );
                        },
                        itemBuilder: (BuildContext context, int index) {
                          final Track track = liveTracks[index];
                          final int displayNumber =
                              track.trackNumber ?? (index + 1);
                          final String indexLabel =
                              displayNumber.toString().padLeft(2, '0');

                          return TrackListTile(
                            track: track,
                            subtitle: track.artist,
                            trackIndexLabel: indexLabel,
                            isCurrent: track.id == activeTrackId,
                            onTap: () => controller.playTrack(
                              track,
                              queue: liveTracks,
                            ),
                            onMorePressed: () => showTrackOverflowSheet(
                              context: context,
                              track: track,
                              controller: controller,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Resolves live album tracks from [allTracks] preserving album order.
  List<Track> _resolveAlbumTracks(List<Track> allTracks) {
    final List<AlbumSummary> albums = LibraryCatalog.groupAlbums(allTracks);
    for (final AlbumSummary candidate in albums) {
      if (candidate.title.toLowerCase() == album.title.toLowerCase() &&
          candidate.artist.toLowerCase() == album.artist.toLowerCase()) {
        return candidate.tracks;
      }
    }
    return const <Track>[];
  }
}

/// Header card displaying album artwork, metadata, and Play/Shuffle buttons.
class _AlbumHeroCard extends StatelessWidget {
  /// Creates an [_AlbumHeroCard].
  const _AlbumHeroCard({
    required this.album,
    required this.tracks,
    required this.palette,
    required this.onPlay,
    required this.onShuffle,
  });

  final AlbumSummary album;
  final List<Track> tracks;
  final AlbumPalette palette;
  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final Duration totalDuration = tracks.fold<Duration>(
      Duration.zero,
      (Duration sum, Track item) => sum + item.duration,
    );
    final String trackWord = tracks.length == 1 ? 'track' : 'tracks';
    final bool isEmpty = tracks.isEmpty;

    return TranslucentSurface(
      tintColor: palette.primaryAccent,
      padding: const EdgeInsets.all(MelodicaSpacing.md),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              ArtworkFrame(
                size: 108,
                borderRadius: MelodicaRadii.artworkLarge,
                placeholderTint: palette.primaryAccent,
              ),
              const SizedBox(width: MelodicaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      album.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MelodicaTypography.headline.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: MelodicaSpacing.xxs),
                    Text(
                      album.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MelodicaTypography.bodyLarge.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: MelodicaSpacing.xs),
                    Text(
                      '${tracks.length} $trackWord - ${Track.formatDuration(totalDuration)}',
                      style: MelodicaTypography.timestamp.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: MelodicaSpacing.md),
          Opacity(
            opacity: isEmpty ? 0.45 : 1.0,
            child: Row(
              children: <Widget>[
                Expanded(
                  child: PressableScale(
                    semanticLabel: 'Play album',
                    onTap: onPlay,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: MelodicaSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: colors.accent,
                        borderRadius: MelodicaRadii.pillRadius,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: colors.onAccent,
                          ),
                          const SizedBox(width: MelodicaSpacing.xxs),
                          Text(
                            'Play',
                            style: MelodicaTypography.labelMedium.copyWith(
                              color: colors.onAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: MelodicaSpacing.sm),
                Expanded(
                  child: PressableScale(
                    semanticLabel: 'Shuffle album',
                    onTap: onShuffle,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: MelodicaSpacing.sm,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: MelodicaRadii.pillRadius,
                        border: Border.all(
                          color: colors.borderHairline,
                          width: MelodicaSpacing.hairline,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(
                            Icons.shuffle_rounded,
                            size: 18,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: MelodicaSpacing.xs),
                          Text(
                            'Shuffle',
                            style: MelodicaTypography.labelMedium.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
