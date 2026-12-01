import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/shell/melodica_shell_scope.dart';
import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../player/mock_playback_controller.dart';
import '../../playlists/widgets/add_to_playlist_sheet.dart';
import '../library_controller.dart';
import 'delete_track_dialog.dart';
import 'edit_track_info_sheet.dart';
import 'library_feedback.dart';

/// Opens the track overflow bottom sheet with queue, playlist, favorite, and
/// device-delete actions for [track].
Future<void> showTrackOverflowSheet({
  required BuildContext context,
  required Track track,
  required MockPlaybackController controller,
  LibraryController? libraryController,
}) {
  final NavigatorState rootNavigator =
      Navigator.of(context, rootNavigator: true);
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final LibraryController? resolvedLibraryController = libraryController ??
      MelodicaShellScope.maybeOf(context)?.libraryController;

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
          showAddToPlaylistSheet(
            context: rootNavigator.context,
            track: track,
            controller: controller,
            messenger: messenger,
          );
        },
        onEditInfo: (Track latestTrack) {
          Navigator.of(sheetContext).pop();
          showEditTrackInfoSheet(
            context: rootNavigator.context,
            track: latestTrack,
            onSave: ({
              required String title,
              required String artist,
              required String album,
              Uint8List? artworkBytes,
            }) async {
              final Track? updated =
                  await controller.catalog.updateTrackMetadata(
                trackId: latestTrack.id,
                title: title,
                artist: artist,
                album: album,
                artworkBytes: artworkBytes,
              );

              if (updated == null) {
                return 'Could not save song info. Please try again.';
              }

              showFloatingLibrarySnackBar(
                messenger,
                'Updated "${updated.title}"',
              );
              return null;
            },
          );
        },
        onRequestDelete: () {
          Navigator.of(sheetContext).pop();
          showDeleteTrackDialog(
            context: rootNavigator.context,
            track: track,
            onConfirmDelete: () async {
              if (resolvedLibraryController != null) {
                final bool deleted = await resolvedLibraryController
                    .deleteTrackFromDevice(track);

                if (deleted) {
                  showFloatingLibrarySnackBar(
                    messenger,
                    resolvedLibraryController.lastError ??
                        'Deleted "${track.title}" from device',
                  );
                } else {
                  showFloatingLibrarySnackBar(
                    messenger,
                    'Could not delete "${track.title}" from device',
                  );
                }
                return;
              }

              final bool removed = await controller.removeTrack(track.id);
              showFloatingLibrarySnackBar(
                messenger,
                removed
                    ? 'Removed "${track.title}" from library'
                    : 'Could not remove "${track.title}"',
              );
            },
          );
        },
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
    required this.onEditInfo,
    required this.onRequestDelete,
  });

  final Track track;
  final MockPlaybackController controller;
  final ValueChanged<String> onShowMessage;
  final VoidCallback onOpenPlaylistPicker;
  final ValueChanged<Track> onEditInfo;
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
              artworkCachePath: latestTrack.artworkCachePath,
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
          icon: Ionicons.playSkipForward,
          label: 'Play Next',
          onTap: () {
            controller.playNext(latestTrack);
            Navigator.of(context).pop();
            onShowMessage('Playing "${latestTrack.title}" next');
          },
        ),
        _OverflowActionTile(
          icon: Ionicons.listOutline,
          label: 'Add to Queue',
          onTap: () {
            controller.addToQueue(latestTrack);
            Navigator.of(context).pop();
            onShowMessage('Added "${latestTrack.title}" to queue');
          },
        ),
        _OverflowActionTile(
          icon: Ionicons.addCircleOutline,
          label: 'Add to Playlist',
          onTap: onOpenPlaylistPicker,
        ),
        _OverflowActionTile(
          icon: latestTrack.isFavorite ? Ionicons.heart : Ionicons.heartOutline,
          label: latestTrack.isFavorite ? 'Unfavorite' : 'Favorite',
          iconColor: latestTrack.isFavorite ? colors.accent : null,
          onTap: () async {
            final NavigatorState navigator = Navigator.of(context);
            final bool? nowFavorite = await controller.catalog.toggleFavorite(
              latestTrack.id,
            );
            if (navigator.canPop()) {
              navigator.pop();
            }
            if (nowFavorite == null) {
              return;
            }
            onShowMessage(
              nowFavorite
                  ? 'Added "${latestTrack.title}" to Favorites'
                  : 'Removed "${latestTrack.title}" from Favorites',
            );
          },
        ),
        _OverflowActionTile(
          icon: Ionicons.createOutline,
          label: 'Edit Song Info',
          onTap: () => onEditInfo(latestTrack),
        ),
        _OverflowActionTile(
          icon: Ionicons.trashOutline,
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
