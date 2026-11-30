import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/translucent_surface.dart';
import '../mock_playback_controller.dart';
import 'now_playing_sheet.dart';

/// Persistent floating mini-player docked directly above the bottom navigation
/// bar.
///
/// Reacts to [controller] updates by displaying the active track's artwork,
/// title, artist, thin progress indicator, and transport controls while
/// subtly tinting its translucent surface from the active artwork palette.
class MiniPlayer extends StatefulWidget {
  /// Creates a [MiniPlayer] bound to [controller].
  const MiniPlayer({
    required this.controller,
    required this.onOpenNowPlaying,
    super.key,
  });

  /// Playback controller providing active track, progress, and transport actions.
  final MockPlaybackController controller;

  /// Callback invoked when the user taps or swipes up on the mini-player.
  final VoidCallback onOpenNowPlaying;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

/// Manages upward swipe gesture tracking for [MiniPlayer].
class _MiniPlayerState extends State<MiniPlayer> {
  static const double _swipeUpVelocityThreshold = -180;
  static const double _swipeUpDistanceThreshold = -28;

  double _verticalDragDelta = 0;

  /// Resets drag distance when a vertical gesture starts.
  void _handleVerticalDragStart(DragStartDetails details) {
    _verticalDragDelta = 0;
  }

  /// Accumulates vertical drag distance for swipe-up detection.
  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    _verticalDragDelta += details.delta.dy;
  }

  /// Triggers [MiniPlayer.onOpenNowPlaying] when swiped upward past threshold.
  void _handleVerticalDragEnd(DragEndDetails details) {
    final double velocity = details.primaryVelocity ?? 0;

    if (velocity < _swipeUpVelocityThreshold ||
        _verticalDragDelta <= _swipeUpDistanceThreshold) {
      widget.onOpenNowPlaying();
    }

    _verticalDragDelta = 0;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final MelodicaColors colors = context.melodicaColors;
        final Track? track = widget.controller.currentTrack;
        if (track == null) {
          return const SizedBox.shrink();
        }

        final AlbumPalette palette = widget.controller.currentPalette;
        final bool isPlaying = widget.controller.state.isPlaying;
        final double progress = widget.controller.progress;

        return Semantics(
          label: 'Now Playing mini-player',
          hint: 'Tap or swipe up to open',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpenNowPlaying,
            onVerticalDragStart: _handleVerticalDragStart,
            onVerticalDragUpdate: _handleVerticalDragUpdate,
            onVerticalDragEnd: _handleVerticalDragEnd,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: palette.primaryAccent),
              duration: MelodicaMotion.slow,
              curve: MelodicaMotion.standard,
              builder:
                  (BuildContext context, Color? animatedTint, Widget? body) {
                return TranslucentSurface(
                  borderRadius: BorderRadius.zero,
                  tintColor: animatedTint ?? palette.primaryAccent,
                  child: body!,
                );
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    height: 2,
                    child: LinearProgressIndicator(
                      value: progress,
                      backgroundColor: colors.borderHairline,
                      valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      MelodicaSpacing.screenHorizontal,
                      MelodicaSpacing.xs + 2,
                      MelodicaSpacing.sm,
                      MelodicaSpacing.xs + 2,
                    ),
                    child: Row(
                      children: <Widget>[
                        Hero(
                          tag: nowPlayingArtworkHeroTag,
                          child: ArtworkFrame(
                            size: 42,
                            artworkCachePath: track.artworkCachePath,
                            borderRadius: MelodicaRadii.artwork,
                            placeholderTint: palette.primaryAccent,
                          ),
                        ),
                        const SizedBox(width: MelodicaSpacing.sm),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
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
                        PressableScale(
                          semanticLabel: isPlaying ? 'Pause' : 'Play',
                          onTap: widget.controller.togglePlayPause,
                          child: Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            child: Icon(
                              isPlaying
                                  ? Ionicons.pause
                                  : Ionicons.play,
                              size: 26,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        PressableScale(
                          semanticLabel: 'Next track',
                          onTap: widget.controller.nextTrack,
                          child: Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            child: Icon(
                              Ionicons.playSkipForward,
                              size: 24,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        PressableScale(
                          key: const ValueKey<String>('mini_player_close_button'),
                          semanticLabel: 'Close Now Playing',
                          onTap: widget.controller.stopPlayback,
                          child: Container(
                            width: 36,
                            height: 40,
                            alignment: Alignment.center,
                            child: Icon(
                              Ionicons.close,
                              size: 20,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
