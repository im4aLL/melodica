import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/widgets/artwork_frame.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/pressable_scale.dart';
import '../player/mock_playback_controller.dart';

/// Phase 1 Playlists tab screen displaying smart and user playlists.
class PlaylistsTabScreen extends StatelessWidget {
  /// Creates a [PlaylistsTabScreen].
  const PlaylistsTabScreen({
    required this.controller,
    super.key,
  });

  /// Playback controller used when starting a playlist track.
  final MockPlaybackController controller;

  /// Resolves the ordered [Track] objects belonging to [playlist].
  List<Track> _tracksForPlaylist(Playlist playlist) {
    final Map<String, Track> byId = <String, Track>{
      for (final Track track in controller.tracks) track.id: track,
    };

    return playlist.trackIds
        .map((String id) => byId[id])
        .whereType<Track>()
        .toList(growable: false);
  }

  /// Opens a nested playlist detail page inside the Playlists tab navigator.
  void _openPlaylist(BuildContext context, Playlist playlist) {
    final List<Track> tracks = _tracksForPlaylist(playlist);

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) {
          return _PlaylistPreviewPage(
            playlist: playlist,
            tracks: tracks,
            controller: controller,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final List<Playlist> playlists = MockFixtures.playlists;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Column(
      children: <Widget>[
        EditorialHeader(
          title: 'Playlists',
          subtitle: '${playlists.length} collections',
        ),
        Expanded(
          child: ListView.separated(
            key: const PageStorageKey<String>('playlists_tab_scroll'),
            padding: EdgeInsets.fromLTRB(
              MelodicaSpacing.screenHorizontal,
              MelodicaSpacing.xs,
              MelodicaSpacing.screenHorizontal,
              bottomInset,
            ),
            itemCount: playlists.length,
            separatorBuilder: (BuildContext context, int index) {
              return Divider(
                height: MelodicaSpacing.hairline,
                color: colors.borderHairline,
              );
            },
            itemBuilder: (BuildContext context, int index) {
              final Playlist playlist = playlists[index];
              final bool isSmart = playlist.kind != PlaylistKind.user;

              return PressableScale(
                semanticLabel: 'Open playlist ${playlist.name}',
                onTap: () => _openPlaylist(context, playlist),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: MelodicaSpacing.sm,
                  ),
                  child: Row(
                    children: <Widget>[
                      ArtworkFrame(
                        size: 50,
                        placeholderIcon: isSmart
                            ? Ionicons.sparkles
                            : Ionicons.listOutline,
                      ),
                      const SizedBox(width: MelodicaSpacing.md),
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
                              '${playlist.trackIds.length} tracks - ${isSmart ? 'Smart' : 'Custom'}',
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
            },
          ),
        ),
      ],
    );
  }
}

/// Nested playlist detail preview inside the Playlists tab navigator.
class _PlaylistPreviewPage extends StatelessWidget {
  /// Creates a [_PlaylistPreviewPage].
  const _PlaylistPreviewPage({
    required this.playlist,
    required this.tracks,
    required this.controller,
  });

  final Playlist playlist;
  final List<Track> tracks;
  final MockPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: <Widget>[
          EditorialHeader(
            title: playlist.name,
            subtitle: '${tracks.length} tracks',
            compact: true,
            leading: PressableScale(
              semanticLabel: 'Back to Playlists',
              onTap: () => Navigator.of(context).pop(),
              child: Padding(
                padding: const EdgeInsets.all(MelodicaSpacing.xs),
                child: Icon(
                  Ionicons.arrowBack,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                MelodicaSpacing.screenHorizontal,
                MelodicaSpacing.sm,
                MelodicaSpacing.screenHorizontal,
                bottomInset,
              ),
              itemCount: tracks.length,
              separatorBuilder: (BuildContext context, int index) {
                return Divider(
                  height: MelodicaSpacing.hairline,
                  color: colors.borderHairline,
                );
              },
              itemBuilder: (BuildContext context, int index) {
                final Track track = tracks[index];

                return PressableScale(
                  onTap: () => controller.playTrack(track, queue: tracks),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: MelodicaSpacing.sm,
                    ),
                    child: Row(
                      children: <Widget>[
                        const ArtworkFrame(size: 44),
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
                                  color: colors.textPrimary,
                                ),
                              ),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: MelodicaTypography.bodySmall.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          track.formattedDuration,
                          style: MelodicaTypography.timestamp.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
