import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/empty_error_state.dart';
import '../../core/widgets/melodica_bottom_sheet.dart';
import '../../core/widgets/pressable_scale.dart';
import '../library/widgets/library_feedback.dart';
import '../player/mock_playback_controller.dart';
import 'playlist_detail_screen.dart';
import 'widgets/playlist_artwork_collage.dart';
import 'widgets/playlist_dialogs.dart';

/// Playlists tab displaying pinned smart-list cards above user-created
/// playlists, with inline creation and per-playlist management.
class PlaylistsTabScreen extends StatelessWidget {
  /// Creates a [PlaylistsTabScreen].
  const PlaylistsTabScreen({
    required this.controller,
    super.key,
  });

  /// Shared playback and playlist state controller.
  final MockPlaybackController controller;

  /// Pushes [PlaylistDetailScreen] inside the Playlists tab navigator.
  void _openPlaylist(BuildContext context, Playlist playlist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) {
          return PlaylistDetailScreen(
            playlistId: playlist.id,
            controller: controller,
          );
        },
      ),
    );
  }

  /// Opens the Create Playlist dialog and adds the new playlist on submit.
  void _handleCreatePlaylist(BuildContext context) {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    showCreatePlaylistDialog(
      context: Navigator.of(context, rootNavigator: true).context,
      onCreate: (String name) async {
        final Playlist? created = await controller.catalog.createPlaylist(name);
        if (created != null) {
          showFloatingLibrarySnackBar(messenger, 'Created "$name"');
        }
      },
    );
  }

  /// Opens quick Rename / Delete actions for a user [playlist].
  void _openPlaylistActions(BuildContext context, Playlist playlist) {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final BuildContext rootContext =
        Navigator.of(context, rootNavigator: true).context;

    showMelodicaBottomSheet<void>(
      context: rootContext,
      title: playlist.name,
      subtitle: 'Custom Playlist',
      builder: (BuildContext sheetContext) {
        final MelodicaColors colors = sheetContext.melodicaColors;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _SheetActionTile(
              icon: Ionicons.pencilOutline,
              label: 'Rename Playlist',
              onTap: () {
                Navigator.of(sheetContext).pop();
                showRenamePlaylistDialog(
                  context: rootContext,
                  playlist: playlist,
                  onRename: (String newName) async {
                    final bool renamed = await controller.catalog
                        .renamePlaylist(playlist.id, newName);
                    if (renamed) {
                      showFloatingLibrarySnackBar(
                        messenger,
                        'Renamed playlist to "$newName"',
                      );
                    }
                  },
                );
              },
            ),
            const SizedBox(height: MelodicaSpacing.xs),
            _SheetActionTile(
              icon: Ionicons.trashOutline,
              label: 'Delete Playlist',
              iconColor: colors.error,
              labelColor: colors.error,
              onTap: () {
                Navigator.of(sheetContext).pop();
                showDeletePlaylistDialog(
                  context: rootContext,
                  playlist: playlist,
                  onConfirmDelete: () async {
                    final bool deleted = await controller.catalog
                        .deletePlaylist(playlist.id);
                    if (deleted) {
                      showFloatingLibrarySnackBar(
                        messenger,
                        'Deleted "${playlist.name}"',
                      );
                    }
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return ListenableBuilder(
      listenable: controller.catalog,
      builder: (BuildContext context, Widget? child) {
        final List<Playlist> smartLists = controller.catalog.smartLists;
        final List<Playlist> userPlaylists = controller.catalog.userPlaylists;
        final String playlistWord =
            userPlaylists.length == 1 ? 'playlist' : 'playlists';

        return Column(
          children: <Widget>[
            EditorialHeader(
              title: 'Playlists',
              subtitle:
                  '${smartLists.length} smart - ${userPlaylists.length} $playlistWord',
              actions: <Widget>[
                PressableScale(
                  semanticLabel: 'New Playlist',
                  onTap: () => _handleCreatePlaylist(context),
                  child: Container(
                    key: const ValueKey<String>('new_playlist_header_button'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: MelodicaSpacing.sm,
                      vertical: MelodicaSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: MelodicaRadii.pillRadius,
                      border: Border.all(
                        color: colors.borderHairline,
                        width: MelodicaSpacing.hairline,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Ionicons.add,
                          size: 16,
                          color: colors.accent,
                        ),
                        const SizedBox(width: MelodicaSpacing.xxs),
                        Text(
                          'New Playlist',
                          style: MelodicaTypography.labelMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: ListView(
                key: const PageStorageKey<String>('playlists_tab_scroll'),
                padding: EdgeInsets.fromLTRB(
                  MelodicaSpacing.screenHorizontal,
                  MelodicaSpacing.xs,
                  MelodicaSpacing.screenHorizontal,
                  bottomInset,
                ),
                children: <Widget>[
                  Text(
                    'SMART LISTS',
                    style: MelodicaTypography.labelSmall.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: MelodicaSpacing.sm),
                  ...smartLists.map((Playlist smartList) {
                    final List<Track> tracks = controller.catalog
                        .tracksForPlaylist(smartList);
                    return Padding(
                      padding: const EdgeInsets.only(
                        bottom: MelodicaSpacing.xs,
                      ),
                      child: _SmartListCard(
                        playlist: smartList,
                        tracks: tracks,
                        onTap: () => _openPlaylist(context, smartList),
                      ),
                    );
                  }),
                  const SizedBox(height: MelodicaSpacing.md),
                  Text(
                    'YOUR PLAYLISTS',
                    style: MelodicaTypography.labelSmall.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: MelodicaSpacing.sm),
                  if (userPlaylists.isEmpty)
                    EmptyErrorState(
                      icon: Ionicons.musicalNotesOutline,
                      title: 'No Playlists Yet',
                      message:
                          'Create a custom playlist to organize your favorite tracks.',
                      actionLabel: 'New Playlist',
                      onAction: () => _handleCreatePlaylist(context),
                    )
                  else
                    ...List<Widget>.generate(userPlaylists.length, (int index) {
                      final Playlist playlist = userPlaylists[index];
                      final List<Track> tracks = controller.catalog
                          .tracksForPlaylist(playlist);

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          _UserPlaylistRow(
                            playlist: playlist,
                            tracks: tracks,
                            onTap: () => _openPlaylist(context, playlist),
                            onMorePressed: () =>
                                _openPlaylistActions(context, playlist),
                          ),
                          if (index < userPlaylists.length - 1)
                            Divider(
                              height: MelodicaSpacing.hairline,
                              color: colors.borderHairline,
                            ),
                        ],
                      );
                    }),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Pinned card representing one of Melodica's built-in smart lists.
class _SmartListCard extends StatelessWidget {
  /// Creates a [_SmartListCard].
  const _SmartListCard({
    required this.playlist,
    required this.tracks,
    required this.onTap,
  });

  final Playlist playlist;
  final List<Track> tracks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final String trackWord = tracks.length == 1 ? 'track' : 'tracks';

    return PressableScale(
      semanticLabel: 'Open smart list ${playlist.name}',
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(MelodicaSpacing.sm),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: MelodicaRadii.card,
          border: Border.all(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
        child: Row(
          children: <Widget>[
            PlaylistArtworkCollage(
              playlist: playlist,
              tracks: tracks,
              size: 48,
              borderRadius: MelodicaRadii.artwork,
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
                    '${tracks.length} $trackWord - Automatic',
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
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

/// Row representing a user-created playlist with collage artwork and actions.
class _UserPlaylistRow extends StatelessWidget {
  /// Creates a [_UserPlaylistRow].
  const _UserPlaylistRow({
    required this.playlist,
    required this.tracks,
    required this.onTap,
    required this.onMorePressed,
  });

  final Playlist playlist;
  final List<Track> tracks;
  final VoidCallback onTap;
  final VoidCallback onMorePressed;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final String trackWord = tracks.length == 1 ? 'track' : 'tracks';
    final Duration totalDuration = tracks.fold<Duration>(
      Duration.zero,
      (Duration sum, Track item) => sum + item.duration,
    );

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
              size: 50,
              borderRadius: MelodicaRadii.artwork,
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
                    '${tracks.length} $trackWord - ${Track.formatDuration(totalDuration)}',
                    style: MelodicaTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            PressableScale(
              semanticLabel: 'More actions for ${playlist.name}',
              onTap: onMorePressed,
              child: Padding(
                padding: const EdgeInsets.all(MelodicaSpacing.xs),
                child: Icon(
                  Ionicons.ellipsisVertical,
                  color: colors.textMuted,
                  size: 18,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Action tile inside the playlist overflow bottom sheet.
class _SheetActionTile extends StatelessWidget {
  /// Creates a [_SheetActionTile].
  const _SheetActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
    this.labelColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PressableScale(
      semanticLabel: label,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.md,
          vertical: MelodicaSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: MelodicaRadii.card,
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 20,
              color: iconColor ?? colors.textPrimary,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Text(
              label,
              style: MelodicaTypography.titleMedium.copyWith(
                color: labelColor ?? colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
