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
import 'album_detail_screen.dart';
import 'library_models.dart';
import 'widgets/track_list_tile.dart';
import 'widgets/track_overflow_sheet.dart';

/// Nested Artist Detail screen displaying the artist's Albums section at the
/// top and an All Songs section (including loose singles) below.
class ArtistDetailScreen extends StatelessWidget {
  /// Creates an [ArtistDetailScreen] for [artist].
  const ArtistDetailScreen({
    required this.artist,
    required this.controller,
    super.key,
  });

  /// Initial artist summary used to identify the artist.
  final ArtistSummary artist;

  /// Shared playback controller for track playback and live library updates.
  final MockPlaybackController controller;

  /// Pushes [AlbumDetailScreen] onto the current tab's nested navigator.
  void _openAlbum(BuildContext context, AlbumSummary album) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) => AlbumDetailScreen(
          album: album,
          controller: controller,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) {
          final ArtistSummary liveArtist = _resolveArtist(controller.tracks);
          final String? activeTrackId = controller.currentTrack?.id;

          return Column(
            children: <Widget>[
              EditorialHeader(
                title: liveArtist.name,
                subtitle: liveArtist.metadataSummary,
                compact: true,
                leading: PressableScale(
                  semanticLabel: 'Back to Library',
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
                    if (liveArtist.albums.isNotEmpty) ...<Widget>[
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          MelodicaSpacing.screenHorizontal,
                          MelodicaSpacing.xs,
                          MelodicaSpacing.screenHorizontal,
                          MelodicaSpacing.sm,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Text(
                            'Albums',
                            style: MelodicaTypography.headline.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: SizedBox(
                          height: 196,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(
                              horizontal: MelodicaSpacing.screenHorizontal,
                            ),
                            itemCount: liveArtist.albums.length,
                            separatorBuilder:
                                (BuildContext context, int index) {
                              return const SizedBox(
                                width: MelodicaSpacing.sm,
                              );
                            },
                            itemBuilder: (BuildContext context, int index) {
                              final AlbumSummary album =
                                  liveArtist.albums[index];

                              return _ArtistAlbumCard(
                                album: album,
                                onTap: () => _openAlbum(context, album),
                              );
                            },
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(
                        child: SizedBox(height: MelodicaSpacing.lg),
                      ),
                    ],
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        MelodicaSpacing.screenHorizontal,
                        MelodicaSpacing.xs,
                        MelodicaSpacing.screenHorizontal,
                        MelodicaSpacing.sm,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          'All Songs',
                          style: MelodicaTypography.headline.copyWith(
                            color: colors.textPrimary,
                          ),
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
                        itemCount: liveArtist.allSongs.length,
                        separatorBuilder: (BuildContext context, int index) {
                          return const SizedBox(
                            height: MelodicaSpacing.listItemGap,
                          );
                        },
                        itemBuilder: (BuildContext context, int index) {
                          final Track track = liveArtist.allSongs[index];
                          final bool isLoose =
                              LibraryCatalog.isLooseSingle(track);
                          final String trackSubtitle = isLoose
                              ? '${track.artist} - Single'
                              : '${track.artist} - ${track.album}';

                          return TrackListTile(
                            track: track,
                            subtitle: trackSubtitle,
                            isCurrent: track.id == activeTrackId,
                            onTap: () => controller.playTrack(
                              track,
                              queue: liveArtist.allSongs,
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

  /// Resolves the live [ArtistSummary] from [allTracks], or an empty fallback.
  ArtistSummary _resolveArtist(List<Track> allTracks) {
    final List<ArtistSummary> artists = LibraryCatalog.groupArtists(allTracks);
    for (final ArtistSummary candidate in artists) {
      if (candidate.name.toLowerCase() == artist.name.toLowerCase()) {
        return candidate;
      }
    }
    return ArtistSummary(
      name: artist.name,
      albums: const <AlbumSummary>[],
      looseSongs: const <Track>[],
      allSongs: const <Track>[],
      paletteId: artist.paletteId,
    );
  }
}

/// Horizontal album card displayed in the Albums section of [ArtistDetailScreen].
class _ArtistAlbumCard extends StatelessWidget {
  /// Creates an [_ArtistAlbumCard].
  const _ArtistAlbumCard({
    required this.album,
    required this.onTap,
  });

  final AlbumSummary album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(album.paletteId);
    final String trackWord = album.tracks.length == 1 ? 'track' : 'tracks';

    return SizedBox(
      width: 148,
      child: PressableScale(
        semanticLabel: 'Open album ${album.title}',
        onTap: onTap,
        child: TranslucentSurface(
          tintColor: palette.primaryAccent,
          padding: const EdgeInsets.all(MelodicaSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Center(
                child: ArtworkFrame(
                  size: 112,
                  borderRadius: MelodicaRadii.card,
                  placeholderTint: palette.primaryAccent,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.sm),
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
                '${album.tracks.length} $trackWord - ${album.formattedDuration}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
