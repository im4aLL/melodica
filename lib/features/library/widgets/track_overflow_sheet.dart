import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../player/mock_playback_controller.dart';
import 'delete_track_dialog.dart';
import 'library_feedback.dart';

/// Opens the track overflow bottom sheet with queue, playlist, favorite, and
/// device-delete actions for [track].
Future<void> showTrackOverflowSheet({
  required BuildContext context,
  required Track track,
  required MockPlaybackController controller,
}) {
  final NavigatorState rootNavigator =
      Navigator.of(context, rootNavigator: true);
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);

  return showMelodicaBottomSheet<void>(
    context: rootNavigator.context,
    builder: (BuildContext sheetContext) {
      return _TrackOverflowContent(
        track: track,
        controller: controller,
        onShowMessage: (String message) =>
            showFloatingLibrarySnackBar(messenger, message),
        onOpenPlaylistPicker: () {
          Navigator.of(sheetContext).pop();
          showPlaylistPickerSheet(
            context: rootNavigator.context,
            track: track,
            onSelected: (Playlist playlist) {
              showFloatingLibrarySnackBar(
                messenger,
                'Added "${track.title}" to ${playlist.name}',
              );
            },
          );
        },
        onRequestDelete: () {
          Navigator.of(sheetContext).pop();
          showDeleteTrackDialog(
            context: rootNavigator.context,
            track: track,
            onConfirmDelete: () {
              controller.removeTrack(track.id);
              showFloatingLibrarySnackBar(
                messenger,
                'Removed "${track.title}" from mock library',
              );
            },
          );
        },
      );
    },
  );
}

/// Opens a mock playlist picker bottom sheet for adding [track].
Future<void> showPlaylistPickerSheet({
  required BuildContext context,
  required Track track,
  required ValueChanged<Playlist> onSelected,
}) {
  final List<Playlist> userPlaylists = MockFixtures.playlists
      .where((Playlist item) => item.kind == PlaylistKind.user)
      .toList(growable: false);

  return showMelodicaBottomSheet<void>(
    context: context,
    title: 'Add to Playlist',
    subtitle: track.title,
    builder: (BuildContext sheetContext) {
      final MelodicaColors colors = sheetContext.melodicaColors;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: userPlaylists.map((Playlist playlist) {
          return Padding(
            padding: const EdgeInsets.only(bottom: MelodicaSpacing.xs),
            child: PressableScale(
              semanticLabel: 'Add to ${playlist.name}',
              onTap: () {
                Navigator.of(sheetContext).pop();
                onSelected(playlist);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.md,
                  vertical: MelodicaSpacing.sm,
                ),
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
                    Icon(
                      Icons.queue_music_rounded,
                      size: 20,
                      color: colors.accent,
                    ),
                    const SizedBox(width: MelodicaSpacing.sm),
                    Expanded(
                      child: Text(
                        playlist.name,
                        style: MelodicaTypography.titleMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${playlist.trackIds.length} tracks',
                      style: MelodicaTypography.bodySmall.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(growable: false),
      );
    },
  );
}

/// Sheet body containing track summary and overflow action items.
class _TrackOverflowContent extends StatelessWidget {
  /// Creates a [_TrackOverflowContent].
  const _TrackOverflowContent({
    required this.track,
    required this.controller,
    required this.onShowMessage,
    required this.onOpenPlaylistPicker,
    required this.onRequestDelete,
  });

  final Track track;
  final MockPlaybackController controller;
  final ValueChanged<String> onShowMessage;
  final VoidCallback onOpenPlaylistPicker;
  final VoidCallback onRequestDelete;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);
    final Track latestTrack = controller.tracks.firstWhere(
      (Track item) => item.id == track.id,
      orElse: () => track,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            ArtworkFrame(
              size: 48,
              placeholderTint: palette.primaryAccent,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    latestTrack.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${latestTrack.artist} - ${latestTrack.album}',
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
        const SizedBox(height: MelodicaSpacing.md),
        Divider(
          height: MelodicaSpacing.hairline,
          color: colors.borderHairline,
        ),
        const SizedBox(height: MelodicaSpacing.xs),
        _OverflowActionTile(
          icon: Icons.playlist_play_rounded,
          label: 'Play Next',
          onTap: () {
            controller.playNext(latestTrack);
            Navigator.of(context).pop();
            onShowMessage('Playing "${latestTrack.title}" next');
          },
        ),
        _OverflowActionTile(
          icon: Icons.queue_music_rounded,
          label: 'Add to Queue',
          onTap: () {
            controller.addToQueue(latestTrack);
            Navigator.of(context).pop();
            onShowMessage('Added "${latestTrack.title}" to queue');
          },
        ),
        _OverflowActionTile(
          icon: Icons.playlist_add_rounded,
          label: 'Add to Playlist',
          onTap: onOpenPlaylistPicker,
        ),
        _OverflowActionTile(
          icon: latestTrack.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: latestTrack.isFavorite ? 'Unfavorite' : 'Favorite',
          iconColor: latestTrack.isFavorite ? colors.accent : null,
          onTap: () {
            final bool nowFavorite = controller.toggleFavorite(latestTrack.id);
            Navigator.of(context).pop();
            onShowMessage(
              nowFavorite
                  ? 'Added "${latestTrack.title}" to Favorites'
                  : 'Removed "${latestTrack.title}" from Favorites',
            );
          },
        ),
        _OverflowActionTile(
          icon: Icons.delete_outline_rounded,
          label: 'Delete from Device',
          isDestructive: true,
          onTap: onRequestDelete,
        ),
      ],
    );
  }
}

/// Single interactive action row inside [_TrackOverflowContent].
class _OverflowActionTile extends StatelessWidget {
  /// Creates an [_OverflowActionTile].
  const _OverflowActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final Color foreground =
        isDestructive ? colors.error : (iconColor ?? colors.textPrimary);

    return PressableScale(
      semanticLabel: label,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: MelodicaSpacing.sm,
          horizontal: MelodicaSpacing.xs,
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 20,
              color: foreground,
            ),
            const SizedBox(width: MelodicaSpacing.md),
            Expanded(
              child: Text(
                label,
                style: MelodicaTypography.bodyLarge.copyWith(
                  color: isDestructive ? colors.error : colors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
