import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/widgets/artwork_frame.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/empty_error_state.dart';
import '../../core/widgets/melodica_bottom_sheet.dart';
import '../../core/widgets/pressable_scale.dart';
import '../library/widgets/library_feedback.dart';
import '../library/widgets/track_list_tile.dart';
import '../library/widgets/track_overflow_sheet.dart';
import '../player/mock_playback_controller.dart';
import 'widgets/playlist_artwork_collage.dart';
import 'widgets/playlist_dialogs.dart';

/// Shared detail screen for both user-created playlists and built-in smart
/// lists.
class PlaylistDetailScreen extends StatelessWidget {
  /// Creates a [PlaylistDetailScreen] for [playlistId].
  const PlaylistDetailScreen({
    required this.playlistId,
    required this.controller,
    super.key,
  });

  /// Identifier of the playlist or smart list to display.
  final String playlistId;

  /// Shared playback and playlist state controller.
  final MockPlaybackController controller;

  /// Opens the playlist options sheet with Rename and Delete actions.
  void _openPlaylistOptions(BuildContext context, Playlist playlist) {
    final NavigatorState navigator = Navigator.of(context);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);

    showMelodicaBottomSheet<void>(
      context: Navigator.of(context, rootNavigator: true).context,
      title: playlist.name,
      subtitle: 'Custom Playlist',
      builder: (BuildContext sheetContext) {
        final MelodicaColors colors = sheetContext.melodicaColors;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _PlaylistOptionRow(
              icon: Ionicons.pencilOutline,
              label: 'Rename Playlist',
              onTap: () {
                Navigator.of(sheetContext).pop();
                showRenamePlaylistDialog(
                  context: Navigator.of(context, rootNavigator: true).context,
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
            _PlaylistOptionRow(
              icon: Ionicons.trashOutline,
              label: 'Delete Playlist',
              iconColor: colors.error,
              labelColor: colors.error,
              onTap: () {
                Navigator.of(sheetContext).pop();
                showDeletePlaylistDialog(
                  context: Navigator.of(context, rootNavigator: true).context,
                  playlist: playlist,
                  onConfirmDelete: () async {
                    final bool deleted = await controller.catalog
                        .deletePlaylist(playlist.id);
                    if (deleted) {
                      showFloatingLibrarySnackBar(
                        messenger,
                        'Deleted "${playlist.name}"',
                      );
                      if (navigator.canPop()) {
                        navigator.pop();
                      }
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

    return Scaffold(
      backgroundColor: colors.background,
      body: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? child) {
          final Playlist? playlist = controller.catalog.findPlaylistById(
            playlistId,
          );
          if (playlist == null) {
            return const SizedBox.shrink();
          }

          final List<Track> tracks = controller.catalog.tracksForPlaylist(
            playlist,
          );
          final String trackWord = tracks.length == 1 ? 'track' : 'tracks';
          final String? activeTrackId = controller.currentTrack?.id;
          final bool isSmart = playlist.isSmartList;

          final Widget heroSection = Padding(
            padding: const EdgeInsets.fromLTRB(
              MelodicaSpacing.screenHorizontal,
              MelodicaSpacing.xs,
              MelodicaSpacing.screenHorizontal,
              MelodicaSpacing.md,
            ),
            child: _PlaylistHeroCard(
              playlist: playlist,
              tracks: tracks,
              onPlay: tracks.isEmpty
                  ? null
                  : () => controller.playTrack(tracks.first, queue: tracks),
              onShuffle: tracks.isEmpty
                  ? null
                  : () => controller.playShuffled(tracks),
            ),
          );

          return Column(
            children: <Widget>[
              EditorialHeader(
                title: playlist.name,
                subtitle: '${tracks.length} $trackWord',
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
                actions: isSmart
                    ? const <Widget>[]
                    : <Widget>[
                        PressableScale(
                          semanticLabel: 'Playlist options',
                          onTap: () => _openPlaylistOptions(context, playlist),
                          child: Padding(
                            padding: const EdgeInsets.all(MelodicaSpacing.xs),
                            child: Icon(
                              Ionicons.ellipsisVertical,
                              color: colors.textPrimary,
                              size: 20,
                            ),
                          ),
                        ),
                      ],
              ),
              Expanded(
                child: tracks.isEmpty
                    ? ListView(
                        padding: EdgeInsets.only(bottom: bottomInset),
                        children: <Widget>[
                          heroSection,
                          _PlaylistEmptyState(kind: playlist.kind),
                        ],
                      )
                    : isSmart
                        ? _SmartListTrackView(
                            heroSection: heroSection,
                            tracks: tracks,
                            activeTrackId: activeTrackId,
                            bottomInset: bottomInset,
                            controller: controller,
                          )
                        : _UserPlaylistReorderableView(
                            playlist: playlist,
                            heroSection: heroSection,
                            tracks: tracks,
                            activeTrackId: activeTrackId,
                            bottomInset: bottomInset,
                            controller: controller,
                          ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Hero header displaying playlist artwork collage, metadata, and Play/Shuffle
/// actions.
class _PlaylistHeroCard extends StatelessWidget {
  /// Creates a [_PlaylistHeroCard].
  const _PlaylistHeroCard({
    required this.playlist,
    required this.tracks,
    required this.onPlay,
    required this.onShuffle,
  });

  final Playlist playlist;
  final List<Track> tracks;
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
    final String kindLabel =
        playlist.isSmartList ? 'Smart List' : 'Custom Playlist';

    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            PlaylistArtworkCollage(
              playlist: playlist,
              tracks: tracks,
              size: 108,
            ),
            const SizedBox(width: MelodicaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    kindLabel,
                    style: MelodicaTypography.labelSmall.copyWith(
                      color: colors.accent,
                    ),
                  ),
                  const SizedBox(height: MelodicaSpacing.xxs),
                  Text(
                    playlist.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.headline.copyWith(
                      color: colors.textPrimary,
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
                  semanticLabel: 'Play playlist',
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
                          Ionicons.play,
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
                  semanticLabel: 'Shuffle playlist',
                  onTap: onShuffle,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: MelodicaSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: MelodicaRadii.pillRadius,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Icon(
                          Ionicons.shuffle,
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
    );
  }
}

/// Read-only ordered track list for smart lists where order is automatic.
class _SmartListTrackView extends StatelessWidget {
  /// Creates a [_SmartListTrackView].
  const _SmartListTrackView({
    required this.heroSection,
    required this.tracks,
    required this.activeTrackId,
    required this.bottomInset,
    required this.controller,
  });

  final Widget heroSection;
  final List<Track> tracks;
  final String? activeTrackId;
  final double bottomInset;
  final MockPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return CustomScrollView(
      slivers: <Widget>[
        SliverToBoxAdapter(child: heroSection),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            MelodicaSpacing.screenHorizontal,
            0,
            MelodicaSpacing.screenHorizontal,
            bottomInset,
          ),
          sliver: SliverList.separated(
            itemCount: tracks.length,
            separatorBuilder: (BuildContext context, int index) {
              return Divider(
                height: MelodicaSpacing.hairline,
                color: colors.borderHairline,
              );
            },
            itemBuilder: (BuildContext context, int index) {
              final Track track = tracks[index];

              return TrackListTile(
                track: track,
                isCurrent: track.id == activeTrackId,
                onTap: () => controller.playTrack(track, queue: tracks),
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
    );
  }
}

/// Drag-to-reorder track list with per-track removal for user playlists.
class _UserPlaylistReorderableView extends StatelessWidget {
  /// Creates a [_UserPlaylistReorderableView].
  const _UserPlaylistReorderableView({
    required this.playlist,
    required this.heroSection,
    required this.tracks,
    required this.activeTrackId,
    required this.bottomInset,
    required this.controller,
  });

  final Playlist playlist;
  final Widget heroSection;
  final List<Track> tracks;
  final String? activeTrackId;
  final double bottomInset;
  final MockPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);

    return ReorderableListView.builder(
      header: heroSection,
      padding: EdgeInsets.only(bottom: bottomInset),
      buildDefaultDragHandles: false,
      itemCount: tracks.length,
      proxyDecorator: (Widget child, int index, Animation<double> animation) {
        return Material(
          color: colors.surfaceElevated,
          borderRadius: MelodicaRadii.card,
          elevation: 0,
          child: child,
        );
      },
      onReorderItem: (int oldIndex, int newIndex) {
        unawaited(
          controller.catalog.reorderPlaylistTracks(
            playlist.id,
            oldIndex,
            newIndex,
          ),
        );
      },
      itemBuilder: (BuildContext context, int index) {
        final Track track = tracks[index];
        final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);
        final bool isCurrent = track.id == activeTrackId;

        return Column(
          key: ValueKey<String>('playlist_${playlist.id}_track_${track.id}'),
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.screenHorizontal,
                vertical: MelodicaSpacing.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: PressableScale(
                      semanticLabel: 'Play ${track.title}',
                      onTap: () => controller.playTrack(track, queue: tracks),
                      child: Row(
                        children: <Widget>[
                          ArtworkFrame(
                            size: 46,
                            artworkCachePath: track.artworkCachePath,
                            placeholderTint: palette.primaryAccent,
                            placeholderIcon: track.hasArtwork
                                ? Ionicons.musicalNote
                                : Ionicons.discOutline,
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
                                  style:
                                      MelodicaTypography.titleMedium.copyWith(
                                    color: isCurrent
                                        ? colors.accent
                                        : colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${track.artist} - ${track.formattedDuration}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: MelodicaTypography.bodySmall.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: MelodicaSpacing.xs),
                  PressableScale(
                    semanticLabel: 'Remove ${track.title} from playlist',
                    onTap: () async {
                      final bool removed = await controller.catalog
                          .removeTrackFromPlaylist(playlist.id, track.id);
                      if (removed) {
                        showFloatingLibrarySnackBar(
                          messenger,
                          'Removed "${track.title}" from ${playlist.name}',
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(MelodicaSpacing.xs),
                      child: Icon(
                        Ionicons.closeCircleOutline,
                        size: 20,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.all(MelodicaSpacing.xs),
                      child: Icon(
                        Ionicons.reorderTwoOutline,
                        size: 20,
                        color: colors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (index < tracks.length - 1)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.screenHorizontal,
                ),
                child: Divider(
                  height: MelodicaSpacing.hairline,
                  color: colors.borderHairline,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Tailored empty state shown when a playlist or smart list has zero tracks.
class _PlaylistEmptyState extends StatelessWidget {
  /// Creates a [_PlaylistEmptyState].
  const _PlaylistEmptyState({
    required this.kind,
  });

  final PlaylistKind kind;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, String title, String message) = switch (kind) {
      PlaylistKind.favorites => (
          Ionicons.heartOutline,
          'No Favorite Tracks',
          'Tap the heart on any track to collect your favorites here.',
        ),
      PlaylistKind.recentlyAdded => (
          Ionicons.sparklesOutline,
          'Nothing Added Yet',
          'Tracks discovered in Music/Melodica/ will appear here.',
        ),
      PlaylistKind.recentlyPlayed => (
          Ionicons.timeOutline,
          'No Listening History',
          'Tracks you play will appear here in recency order.',
        ),
      PlaylistKind.user => (
          Ionicons.musicalNotesOutline,
          'Empty Playlist',
          'Add songs from Library, Search, or Now Playing to fill this playlist.',
        ),
    };

    return EmptyErrorState(
      icon: icon,
      title: title,
      message: message,
    );
  }
}

/// Option row inside the playlist actions bottom sheet.
class _PlaylistOptionRow extends StatelessWidget {
  /// Creates a [_PlaylistOptionRow].
  const _PlaylistOptionRow({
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
