import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/empty_error_state.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../mock_playback_controller.dart';

/// Opens the Up Next Queue modal bottom sheet bound to [controller].
Future<void> showUpNextQueueSheet({
  required BuildContext context,
  required MockPlaybackController controller,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (BuildContext sheetContext) {
      return UpNextQueueSheet(controller: controller);
    },
  );
}

/// Modal bottom sheet displaying the currently playing track highlighted above
/// a live-reorderable Up Next queue list with removal and empty-state support.
class UpNextQueueSheet extends StatefulWidget {
  /// Creates an [UpNextQueueSheet].
  const UpNextQueueSheet({
    required this.controller,
    super.key,
  });

  /// Playback controller supplying the active track and live playback queue.
  final MockPlaybackController controller;

  @override
  State<UpNextQueueSheet> createState() => _UpNextQueueSheetState();
}

/// Manages optimistic local dismissal state for [UpNextQueueSheet] so
/// [Dismissible] rows leave the widget tree synchronously even while live
/// audio engine removals complete asynchronously.
class _UpNextQueueSheetState extends State<UpNextQueueSheet> {
  final Set<String> _locallyDismissedIds = <String>{};

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_reconcileDismissedIds);
  }

  @override
  void didUpdateWidget(covariant UpNextQueueSheet oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_reconcileDismissedIds);
      _locallyDismissedIds.clear();
      widget.controller.addListener(_reconcileDismissedIds);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_reconcileDismissedIds);
    super.dispose();
  }

  /// Drops IDs from [_locallyDismissedIds] once the live queue no longer
  /// contains them.
  void _reconcileDismissedIds() {
    if (_locallyDismissedIds.isEmpty) {
      return;
    }

    final Set<String> liveIds = widget.controller.upNextTracks
        .map((Track track) => track.id)
        .toSet();
    _locallyDismissedIds.removeWhere((String id) => !liveIds.contains(id));
  }

  /// Optimistically hides [trackId], dispatches removal at [upNextIndex], and
  /// rolls back the local hide if the removal fails or is a no-op.
  Future<void> _handleRemove(String trackId, int upNextIndex) async {
    setState(() {
      _locallyDismissedIds.add(trackId);
    });

    final bool removed = await widget.controller.removeUpNextAt(upNextIndex);

    if (!removed && mounted) {
      // Let the optimistic removal commit for one frame before restoring the
      // row, otherwise a completed Dismissible would still be in the tree.
      await WidgetsBinding.instance.endOfFrame;

      if (mounted) {
        setState(() {
          _locallyDismissedIds.remove(trackId);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final double sheetHeight =
        (MediaQuery.sizeOf(context).height * 0.78).clamp(360.0, 760.0);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final MelodicaColors baseColors = context.melodicaColors;
        final AlbumPalette activePalette = widget.controller.currentPalette;
        final MelodicaColors tintedColors =
            baseColors.withAccent(activePalette.primaryAccent);
        final Track? currentTrack = widget.controller.currentTrack;
        final List<Track> rawUpNext = widget.controller.upNextTracks;
        final List<({int upNextIndex, Track track})> visibleUpNext =
            <({int upNextIndex, Track track})>[
              for (int i = 0; i < rawUpNext.length; i++)
                if (!_locallyDismissedIds.contains(rawUpNext[i].id))
                  (upNextIndex: i, track: rawUpNext[i]),
            ];
        final bool isPlaying = widget.controller.state.isPlaying;

        final String subtitle = visibleUpNext.isEmpty
            ? 'No tracks queued after this'
            : '${visibleUpNext.length} ${visibleUpNext.length == 1 ? 'track' : 'tracks'} up next';

        return Container(
          height: sheetHeight,
          decoration: BoxDecoration(
            color: baseColors.surfaceElevated,
            borderRadius: MelodicaRadii.sheet,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    MelodicaSpacing.screenHorizontal,
                    MelodicaSpacing.sm,
                    MelodicaSpacing.screenHorizontal,
                    MelodicaSpacing.sm,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: baseColors.borderStrong,
                            borderRadius: MelodicaRadii.pillRadius,
                          ),
                        ),
                      ),
                      const SizedBox(height: MelodicaSpacing.md),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Up Next',
                                  style: MelodicaTypography.headline.copyWith(
                                    color: baseColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subtitle,
                                  style: MelodicaTypography.bodySmall.copyWith(
                                    color: baseColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (visibleUpNext.isNotEmpty)
                            PressableScale(
                              semanticLabel: 'Clear Up Next queue',
                              onTap: widget.controller.clearUpNext,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: MelodicaSpacing.sm,
                                  vertical: MelodicaSpacing.xs,
                                ),
                                decoration: BoxDecoration(
                                  color: baseColors.surface,
                                  borderRadius: MelodicaRadii.pillRadius,
                                  border: Border.all(
                                    color: baseColors.borderHairline,
                                    width: MelodicaSpacing.hairline,
                                  ),
                                ),
                                child: Text(
                                  'Clear',
                                  style: MelodicaTypography.labelSmall.copyWith(
                                    color: baseColors.textSecondary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (currentTrack != null) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: MelodicaSpacing.screenHorizontal,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'NOW PLAYING',
                          style: MelodicaTypography.labelSmall.copyWith(
                            color: baseColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: MelodicaSpacing.xs),
                        _CurrentQueueTrackCard(
                          track: currentTrack,
                          palette: activePalette,
                          colors: tintedColors,
                          isPlaying: isPlaying,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: MelodicaSpacing.md),
                ],
                Divider(
                  height: MelodicaSpacing.hairline,
                  color: baseColors.borderHairline,
                ),
                if (visibleUpNext.isEmpty)
                  Expanded(
                    child: SingleChildScrollView(
                      child: EmptyErrorState(
                        key: const ValueKey<String>('up_next_empty_state'),
                        icon: Ionicons.listOutline,
                        title: currentTrack == null
                            ? 'Queue Is Empty'
                            : 'No Tracks Up Next',
                        message:
                            'Add songs from your library or play an album to keep the music going.',
                      ),
                    ),
                  )
                else ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MelodicaSpacing.screenHorizontal,
                      MelodicaSpacing.sm,
                      MelodicaSpacing.screenHorizontal,
                      MelodicaSpacing.xs,
                    ),
                    child: Text(
                      'NEXT IN QUEUE',
                      style: MelodicaTypography.labelSmall.copyWith(
                        color: baseColors.textMuted,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ReorderableListView.builder(
                      key: const ValueKey<String>('up_next_reorderable_list'),
                      padding: const EdgeInsets.fromLTRB(
                        MelodicaSpacing.sm,
                        0,
                        MelodicaSpacing.sm,
                        MelodicaSpacing.lg,
                      ),
                      buildDefaultDragHandles: false,
                      itemCount: visibleUpNext.length,
                      onReorderItem: (int oldVisibleIndex, int newVisibleIndex) {
                        if (oldVisibleIndex < 0 ||
                            oldVisibleIndex >= visibleUpNext.length ||
                            newVisibleIndex < 0 ||
                            newVisibleIndex >= visibleUpNext.length) {
                          return;
                        }

                        widget.controller.reorderUpNext(
                          visibleUpNext[oldVisibleIndex].upNextIndex,
                          visibleUpNext[newVisibleIndex].upNextIndex,
                        );
                      },
                      proxyDecorator: (
                        Widget proxyChild,
                        int index,
                        Animation<double> animation,
                      ) {
                        return Material(
                          color: baseColors.surface,
                          elevation: 4,
                          borderRadius: MelodicaRadii.card,
                          child: proxyChild,
                        );
                      },
                      itemBuilder: (BuildContext itemContext, int index) {
                        final ({int upNextIndex, Track track}) entry =
                            visibleUpNext[index];
                        final Track track = entry.track;
                        final AlbumPalette trackPalette =
                            MockFixtures.paletteById(track.paletteId);

                        return _UpNextTrackRow(
                          key: ValueKey<String>('up_next_item_${track.id}'),
                          index: index,
                          track: track,
                          palette: trackPalette,
                          onPlay: () => widget.controller.playTrack(track),
                          onRemove: () =>
                              _handleRemove(track.id, entry.upNextIndex),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Highlighted card for the currently active track at the top of the queue.
class _CurrentQueueTrackCard extends StatelessWidget {
  /// Creates a [_CurrentQueueTrackCard].
  const _CurrentQueueTrackCard({
    required this.track,
    required this.palette,
    required this.colors,
    required this.isPlaying,
  });

  final Track track;
  final AlbumPalette palette;
  final MelodicaColors colors;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('up_next_current_track'),
      padding: const EdgeInsets.all(MelodicaSpacing.sm),
      decoration: BoxDecoration(
        color: colors.accentSoft,
        borderRadius: MelodicaRadii.card,
        border: Border.all(
          color: colors.accent.withValues(alpha: 0.35),
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: Row(
        children: <Widget>[
          ArtworkFrame(
            size: 44,
            artworkCachePath: track.artworkCachePath,
            borderRadius: MelodicaRadii.artwork,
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
                    color: colors.accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${track.artist} - ${track.album}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MelodicaTypography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: MelodicaSpacing.xs),
          Icon(
            isPlaying ? Ionicons.pulse : Ionicons.pause,
            size: 18,
            color: colors.accent,
          ),
        ],
      ),
    );
  }
}

/// Single reorderable and removable upcoming track row inside [UpNextQueueSheet].
class _UpNextTrackRow extends StatelessWidget {
  /// Creates an [_UpNextTrackRow].
  const _UpNextTrackRow({
    required this.index,
    required this.track,
    required this.palette,
    required this.onPlay,
    required this.onRemove,
    super.key,
  });

  final int index;
  final Track track;
  final AlbumPalette palette;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Dismissible(
        key: ValueKey<String>('up_next_dismiss_${track.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (DismissDirection direction) => onRemove(),
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: MelodicaSpacing.md),
          decoration: BoxDecoration(
            color: colors.error.withValues(alpha: 0.16),
            borderRadius: MelodicaRadii.card,
          ),
          child: Icon(
            Ionicons.trashOutline,
            color: colors.error,
            size: 20,
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colors.surfaceElevated,
            borderRadius: MelodicaRadii.card,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: MelodicaSpacing.xs,
            vertical: MelodicaSpacing.xs,
          ),
          child: Row(
            children: <Widget>[
              ReorderableDragStartListener(
                index: index,
                child: Semantics(
                  label: 'Reorder ${track.title}',
                  child: Container(
                    key: ValueKey<String>('up_next_drag_handle_${track.id}'),
                    width: 36,
                    height: 40,
                    alignment: Alignment.center,
                    child: Icon(
                      Ionicons.reorderTwo,
                      size: 20,
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onPlay,
                  child: Row(
                    children: <Widget>[
                      ArtworkFrame(
                        size: 42,
                        artworkCachePath: track.artworkCachePath,
                        borderRadius: MelodicaRadii.artwork,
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
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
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
                      const SizedBox(width: MelodicaSpacing.xs),
                      Text(
                        track.formattedDuration,
                        style: MelodicaTypography.timestamp.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: MelodicaSpacing.xxs),
              PressableScale(
                semanticLabel: 'Remove ${track.title} from queue',
                onTap: onRemove,
                child: Container(
                  key: ValueKey<String>('up_next_remove_${track.id}'),
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  child: Icon(
                    Ionicons.close,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
