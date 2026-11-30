import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_theme.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/playback_state.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../playlists/widgets/add_to_playlist_sheet.dart';
import '../mock_playback_controller.dart';
import '../now_playing_atmosphere.dart';
import 'now_playing_controls.dart';
import 'now_playing_seek_bar.dart';
import 'up_next_queue_sheet.dart';

/// Shared Hero tag connecting the mini-player thumbnail to the full-screen
/// Now Playing artwork frame.
const String nowPlayingArtworkHeroTag = 'melodica_now_playing_artwork';

/// Opens the full-screen atmospheric [NowPlayingSheet] with a smooth sheet
/// slide and artwork Hero transition from the mini-player.
Future<void> showNowPlayingSheet({
  required BuildContext context,
  required MockPlaybackController controller,
}) {
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: MelodicaMotion.medium,
      reverseTransitionDuration: MelodicaMotion.medium,
      pageBuilder: (
        BuildContext routeContext,
        Animation<double> animation,
        Animation<double> secondaryAnimation,
      ) {
        return NowPlayingSheet(controller: controller);
      },
      transitionsBuilder: (
        BuildContext routeContext,
        Animation<double> animation,
        Animation<double> secondaryAnimation,
        Widget child,
      ) {
        final CurvedAnimation curved = CurvedAnimation(
          parent: animation,
          curve: MelodicaMotion.decelerate,
          reverseCurve: MelodicaMotion.standard,
        );

        return Stack(
          children: <Widget>[
            FadeTransition(
              opacity: curved,
              child: const ColoredBox(color: Color(0x66000000)),
            ),
            SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 1),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          ],
        );
      },
    ),
  );
}

/// Full-screen Now Playing sheet with drag-down-to-dismiss, dynamic artwork
/// atmosphere tinting, custom scrubbing seek bar, transport controls, and
/// playlist/queue actions.
class NowPlayingSheet extends StatefulWidget {
  /// Creates a [NowPlayingSheet] driven by [controller].
  const NowPlayingSheet({
    required this.controller,
    super.key,
  });

  /// Playback controller supplying active track, queue, and transport actions.
  final MockPlaybackController controller;

  @override
  State<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

/// Manages drag-down-to-dismiss physics and snap-back animation for
/// [NowPlayingSheet].
class _NowPlayingSheetState extends State<NowPlayingSheet>
    with SingleTickerProviderStateMixin {
  static const double _dismissDistanceThreshold = 120;
  static const double _dismissVelocityThreshold = 480;

  late final AnimationController _snapBackController;
  late final CurvedAnimation _snapBackCurve;
  double _snapBackStartOffset = 0;
  double _dragOffset = 0;

  @override
  void initState() {
    super.initState();
    _snapBackController = AnimationController(
      vsync: this,
      duration: MelodicaMotion.fast,
    )..addListener(_handleSnapBackTick);
    _snapBackCurve = CurvedAnimation(
      parent: _snapBackController,
      curve: MelodicaMotion.standard,
    );
  }

  @override
  void dispose() {
    _snapBackCurve.dispose();
    _snapBackController.dispose();
    super.dispose();
  }

  /// Updates [_dragOffset] as the snap-back animation interpolates back to `0`.
  void _handleSnapBackTick() {
    if (!mounted) {
      return;
    }

    setState(() {
      _dragOffset = _snapBackStartOffset * (1.0 - _snapBackCurve.value);
    });
  }

  /// Tracks downward drag movement for interactive sheet dismissal.
  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    if (_snapBackController.isAnimating) {
      _snapBackController.stop();
    }

    final double nextOffset = math.max(0.0, _dragOffset + details.delta.dy);
    if (nextOffset != _dragOffset) {
      setState(() {
        _dragOffset = nextOffset;
      });
    }
  }

  /// Dismisses the sheet when dragged past threshold, or springs back to top.
  void _handleVerticalDragEnd(DragEndDetails details) {
    final double velocity = details.primaryVelocity ?? 0;

    if (_dragOffset >= _dismissDistanceThreshold ||
        velocity >= _dismissVelocityThreshold) {
      Navigator.of(context).pop();
      return;
    }

    if (_dragOffset == 0) {
      return;
    }

    _snapBackStartOffset = _dragOffset;
    _snapBackController
      ..reset()
      ..forward();
  }

  /// Opens the multi-select playlist picker for [track].
  void _handleAddToPlaylist(BuildContext context, Track? track) {
    if (track == null) {
      return;
    }

    showAddToPlaylistSheet(
      context: context,
      track: track,
      controller: widget.controller,
    );
  }

  /// Opens the Up Next queue bottom sheet.
  void _handleOpenUpNext(BuildContext context) {
    showUpNextQueueSheet(
      context: context,
      controller: widget.controller,
    );
  }

  /// Formats the active queue position label (e.g. `1 of 5`), or `null` when
  /// the queue is empty.
  String? _buildQueuePositionLabel() {
    final int total = widget.controller.queueTracks.length;
    final int current = widget.controller.currentQueueIndex;

    if (total == 0 || current < 0) {
      return null;
    }

    return '${current + 1} of $total';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (BuildContext context, Widget? child) {
        final MelodicaColors baseColors = context.melodicaColors;
        final Track? track = widget.controller.currentTrack;
        final AlbumPalette palette = widget.controller.currentPalette;
        final NowPlayingAtmosphere targetAtmosphere =
            NowPlayingAtmosphere.resolve(
          palette: palette,
          baseColors: baseColors,
        );
        final bool isPlaying = widget.controller.state.isPlaying;
        final bool isShuffle = widget.controller.state.isShuffleEnabled;
        final PlaybackRepeatMode repeatMode = widget.controller.state.repeatMode;
        final int upNextCount = widget.controller.upNextTracks.length;
        final double dragFraction = (_dragOffset / 240).clamp(0.0, 1.0);
        final double topRadius = dragFraction * MelodicaRadii.xl;

        return TweenAnimationBuilder<NowPlayingAtmosphere>(
          tween: _NowPlayingAtmosphereTween(end: targetAtmosphere),
          duration: MelodicaMotion.slow,
          curve: MelodicaMotion.standard,
          builder: (
            BuildContext context,
            NowPlayingAtmosphere atmosphere,
            Widget? staticChild,
          ) {
            return GestureDetector(
              key: const ValueKey<String>('now_playing_drag_surface'),
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: _handleVerticalDragUpdate,
              onVerticalDragEnd: _handleVerticalDragEnd,
              child: Transform.translate(
                offset: Offset(0, _dragOffset),
                child: ClipRRect(
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(topRadius),
                  ),
                  child: ScaffoldMessenger(
                    child: Builder(
                      builder: (BuildContext scaffoldContext) {
                        return AnnotatedRegion<SystemUiOverlayStyle>(
                          value: MelodicaTheme.systemOverlayStyleFor(
                            baseColors.brightness,
                          ),
                          child: Scaffold(
                          backgroundColor: Colors.transparent,
                          body: DecoratedBox(
                            key: const ValueKey<String>(
                              'now_playing_atmosphere_backdrop',
                            ),
                            decoration: BoxDecoration(
                              gradient: atmosphere.backgroundGradient,
                            ),
                            child: SafeArea(
                              child: LayoutBuilder(
                                builder: (
                                  BuildContext context,
                                  BoxConstraints constraints,
                                ) {
                                  final double maxArtworkByHeight =
                                      (constraints.maxHeight - 384)
                                          .clamp(132.0, 320.0);
                                  final double maxArtworkByWidth =
                                      (constraints.maxWidth -
                                              MelodicaSpacing.screenHorizontal *
                                                  2 -
                                              16)
                                          .clamp(132.0, 320.0);
                                  final double artworkSize = math.min(
                                    maxArtworkByHeight,
                                    maxArtworkByWidth,
                                  );

                                  return SingleChildScrollView(
                                    physics: const ClampingScrollPhysics(),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: constraints.maxHeight,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal:
                                              MelodicaSpacing.screenHorizontal,
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: <Widget>[
                                            Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: <Widget>[
                                                const SizedBox(
                                                  height: MelodicaSpacing.xs,
                                                ),
                                                Center(
                                                  child: Container(
                                                    width: 38,
                                                    height: 4,
                                                    decoration: BoxDecoration(
                                                      color: atmosphere
                                                          .controlBorder,
                                                      borderRadius:
                                                          MelodicaRadii
                                                              .pillRadius,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(
                                                  height: MelodicaSpacing.xs,
                                                ),
                                                NowPlayingHeader(
                                                  atmosphere: atmosphere,
                                                  queueLabel:
                                                      _buildQueuePositionLabel(),
                                                  onClose: () =>
                                                      Navigator.of(context)
                                                          .pop(),
                                                  onStop: track == null
                                                      ? null
                                                      : () {
                                                          widget.controller
                                                              .stopPlayback();
                                                          Navigator.of(context)
                                                              .pop();
                                                        },
                                                ),
                                              ],
                                            ),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                vertical: MelodicaSpacing.md,
                                              ),
                                              child: Center(
                                                child: AnimatedScale(
                                                  scale:
                                                      isPlaying ? 1.0 : 0.94,
                                                  duration:
                                                      MelodicaMotion.medium,
                                                  curve:
                                                      MelodicaMotion.standard,
                                                  child: Container(
                                                    decoration: BoxDecoration(
                                                      borderRadius:
                                                          MelodicaRadii
                                                              .artworkLarge,
                                                      boxShadow: <BoxShadow>[
                                                        BoxShadow(
                                                          color: atmosphere
                                                              .artworkGlow,
                                                          blurRadius: 36,
                                                          offset: const Offset(
                                                            0,
                                                            16,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    child: Hero(
                                                      tag:
                                                          nowPlayingArtworkHeroTag,
                                                      child: ArtworkFrame(
                                                        size: artworkSize,
                                                        artworkCachePath: track
                                                            ?.artworkCachePath,
                                                        borderRadius:
                                                            MelodicaRadii
                                                                .artworkLarge,
                                                        placeholderTint: palette
                                                            .primaryAccent,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: <Widget>[
                                                NowPlayingTrackMetadata(
                                                  track: track,
                                                  atmosphere: atmosphere,
                                                  onToggleFavorite:
                                                      track == null
                                                          ? null
                                                          : () => unawaited(
                                                              widget
                                                                  .controller
                                                                  .catalog
                                                                  .toggleFavorite(
                                                                    track.id,
                                                                  ),
                                                            ),
                                                ),
                                                const SizedBox(
                                                  height: MelodicaSpacing.md,
                                                ),
                                                NowPlayingSeekBar(
                                                  position: widget
                                                      .controller
                                                      .state
                                                      .position,
                                                  duration: track?.duration ??
                                                      Duration.zero,
                                                  atmosphere: atmosphere,
                                                  enabled: track != null,
                                                  onSeek:
                                                      widget.controller.seekTo,
                                                ),
                                                const SizedBox(
                                                  height: MelodicaSpacing.md,
                                                ),
                                                NowPlayingTransportRow(
                                                  atmosphere: atmosphere,
                                                  isPlaying: isPlaying,
                                                  isShuffleEnabled: isShuffle,
                                                  repeatMode: repeatMode,
                                                  onToggleShuffle: widget
                                                      .controller.toggleShuffle,
                                                  onPrevious: widget
                                                      .controller.previousTrack,
                                                  onTogglePlayPause: widget
                                                      .controller
                                                      .togglePlayPause,
                                                  onNext: widget
                                                      .controller.nextTrack,
                                                  onCycleRepeat: widget
                                                      .controller
                                                      .cycleRepeatMode,
                                                ),
                                                const SizedBox(
                                                  height: MelodicaSpacing.md,
                                                ),
                                                NowPlayingFooterActions(
                                                  atmosphere: atmosphere,
                                                  upNextCount: upNextCount,
                                                  canAddToPlaylist:
                                                      track != null,
                                                  onAddToPlaylist: () =>
                                                      _handleAddToPlaylist(
                                                    scaffoldContext,
                                                    track,
                                                  ),
                                                  onOpenUpNext: () =>
                                                      _handleOpenUpNext(
                                                    scaffoldContext,
                                                  ),
                                                ),
                                                const SizedBox(
                                                  height: MelodicaSpacing.sm,
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Animates [NowPlayingAtmosphere] color transitions smoothly across track
/// palette changes.
class _NowPlayingAtmosphereTween extends Tween<NowPlayingAtmosphere> {
  /// Creates a [_NowPlayingAtmosphereTween].
  _NowPlayingAtmosphereTween({super.end});

  @override
  NowPlayingAtmosphere lerp(double t) {
    final NowPlayingAtmosphere start = begin ?? end!;
    final NowPlayingAtmosphere finish = end ?? start;

    return NowPlayingAtmosphere.lerp(start, finish, t);
  }
}
