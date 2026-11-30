import 'package:flutter/material.dart';

import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/track.dart';
import '../now_playing_atmosphere.dart';

/// Custom interactive seek bar with live scrubbing preview and tabular
/// elapsed/total timestamps for the Now Playing sheet.
class NowPlayingSeekBar extends StatefulWidget {
  /// Creates a [NowPlayingSeekBar].
  const NowPlayingSeekBar({
    required this.position,
    required this.duration,
    required this.atmosphere,
    required this.onSeek,
    super.key,
    this.enabled = true,
  });

  /// Current committed playback position.
  final Duration position;

  /// Total track duration.
  final Duration duration;

  /// Active atmospheric colors for track fill, thumb, and timestamps.
  final NowPlayingAtmosphere atmosphere;

  /// Callback invoked when the user taps or releases a scrub gesture.
  final ValueChanged<Duration> onSeek;

  /// Whether seeking interactions are enabled.
  final bool enabled;

  @override
  State<NowPlayingSeekBar> createState() => _NowPlayingSeekBarState();
}

/// Manages local scrubbing progress so dragging previews smoothly without
/// jitter before committing to playback state.
class _NowPlayingSeekBarState extends State<NowPlayingSeekBar> {
  double? _scrubProgress;

  /// Whether the user is actively dragging the scrubber.
  bool get _isScrubbing => _scrubProgress != null;

  /// Returns the normalized progress (`0.0` to `1.0`) currently displayed.
  double get _displayProgress {
    if (_scrubProgress != null) {
      return _scrubProgress!;
    }

    final int totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) {
      return 0.0;
    }

    return (widget.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  /// Returns the [Duration] corresponding to [_displayProgress].
  Duration get _displayPosition {
    if (_scrubProgress == null) {
      return widget.position;
    }

    return _durationForProgress(_scrubProgress!);
  }

  /// Converts a normalized [progress] (`0.0` to `1.0`) into a [Duration].
  Duration _durationForProgress(double progress) {
    final int totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) {
      return Duration.zero;
    }

    final int targetMs = (progress.clamp(0.0, 1.0) * totalMs).round();
    return Duration(milliseconds: targetMs);
  }

  /// Maps a horizontal pointer position [localX] inside [trackWidth] to
  /// normalized progress (`0.0` to `1.0`).
  double _progressFromLocalX(double localX, double trackWidth) {
    if (trackWidth <= 0) {
      return 0.0;
    }

    return (localX / trackWidth).clamp(0.0, 1.0);
  }

  /// Commits a direct tap on the seek bar track.
  void _handleTapDown(TapDownDetails details, double trackWidth) {
    if (!widget.enabled || widget.duration.inMilliseconds <= 0) {
      return;
    }

    final double nextProgress = _progressFromLocalX(
      details.localPosition.dx,
      trackWidth,
    );
    widget.onSeek(_durationForProgress(nextProgress));
  }

  /// Begins live scrubbing at the touch location.
  void _handleDragStart(DragStartDetails details, double trackWidth) {
    if (!widget.enabled || widget.duration.inMilliseconds <= 0) {
      return;
    }

    setState(() {
      _scrubProgress = _progressFromLocalX(
        details.localPosition.dx,
        trackWidth,
      );
    });
  }

  /// Updates the live scrubbing preview while dragging horizontally.
  void _handleDragUpdate(DragUpdateDetails details, double trackWidth) {
    if (!widget.enabled || widget.duration.inMilliseconds <= 0) {
      return;
    }

    setState(() {
      _scrubProgress = _progressFromLocalX(
        details.localPosition.dx,
        trackWidth,
      );
    });
  }

  /// Commits the final scrubbed duration and exits scrubbing mode.
  void _handleDragEnd(DragEndDetails details) {
    final double? pending = _scrubProgress;
    if (pending == null) {
      return;
    }

    setState(() {
      _scrubProgress = null;
    });
    widget.onSeek(_durationForProgress(pending));
  }

  /// Cancels an active scrub gesture without committing.
  void _handleDragCancel() {
    if (_scrubProgress == null) {
      return;
    }

    setState(() {
      _scrubProgress = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final NowPlayingAtmosphere atmosphere = widget.atmosphere;
    final double progress = _displayProgress;
    final Duration shownPosition = _displayPosition;
    final String elapsedLabel = Track.formatDuration(shownPosition);
    final String totalLabel = Track.formatDuration(widget.duration);
    final double trackHeight = _isScrubbing ? 6.0 : 4.0;
    final double thumbSize = _isScrubbing ? 16.0 : 12.0;

    return Semantics(
      label: 'Seek bar',
      value: '$elapsedLabel of $totalLabel',
      slider: true,
      enabled: widget.enabled,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            height: 24,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double maxWidth = constraints.maxWidth;
                const double pillWidth = 58;
                final double centerX = maxWidth <= pillWidth
                    ? maxWidth / 2
                    : (progress * maxWidth).clamp(
                        pillWidth / 2,
                        maxWidth - pillWidth / 2,
                      );

                return Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned(
                      left: centerX - pillWidth / 2,
                      top: 0,
                      width: pillWidth,
                      child: AnimatedOpacity(
                        opacity: _isScrubbing ? 1.0 : 0.0,
                        duration: MelodicaMotion.instant,
                        child: Container(
                          key: const ValueKey<String>(
                            'now_playing_scrub_preview',
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: MelodicaSpacing.xs,
                            vertical: 3,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: atmosphere.accent,
                            borderRadius: MelodicaRadii.pillRadius,
                          ),
                          child: Text(
                            elapsedLabel,
                            style: MelodicaTypography.timestamp.copyWith(
                              color: atmosphere.onAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double trackWidth = constraints.maxWidth;
              final double fillWidth = (progress * trackWidth).clamp(
                0.0,
                trackWidth,
              );
              final double thumbLeft = trackWidth <= thumbSize
                  ? 0.0
                  : (fillWidth - thumbSize / 2).clamp(
                      0.0,
                      trackWidth - thumbSize,
                    );

              return GestureDetector(
                key: const ValueKey<String>('now_playing_seek_track'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails details) =>
                    _handleTapDown(details, trackWidth),
                onHorizontalDragStart: (DragStartDetails details) =>
                    _handleDragStart(details, trackWidth),
                onHorizontalDragUpdate: (DragUpdateDetails details) =>
                    _handleDragUpdate(details, trackWidth),
                onHorizontalDragEnd: _handleDragEnd,
                onHorizontalDragCancel: _handleDragCancel,
                child: SizedBox(
                  height: 32,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: <Widget>[
                      AnimatedContainer(
                        duration: MelodicaMotion.instant,
                        height: trackHeight,
                        width: trackWidth,
                        decoration: BoxDecoration(
                          color: atmosphere.controlBorder,
                          borderRadius: MelodicaRadii.pillRadius,
                        ),
                      ),
                      AnimatedContainer(
                        duration: _isScrubbing
                            ? Duration.zero
                            : MelodicaMotion.instant,
                        height: trackHeight,
                        width: fillWidth,
                        decoration: BoxDecoration(
                          color: atmosphere.accent,
                          borderRadius: MelodicaRadii.pillRadius,
                        ),
                      ),
                      Positioned(
                        left: thumbLeft,
                        child: AnimatedContainer(
                          duration: MelodicaMotion.instant,
                          width: thumbSize,
                          height: thumbSize,
                          decoration: BoxDecoration(
                            color: atmosphere.accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: atmosphere.onAccent.withValues(alpha: 0.4),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: MelodicaSpacing.xxs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(
                child: Text(
                  elapsedLabel,
                  key: const ValueKey<String>('now_playing_elapsed_time'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (_isScrubbing
                          ? MelodicaTypography.timestampLarge
                          : MelodicaTypography.timestamp)
                      .copyWith(
                    color: _isScrubbing
                        ? atmosphere.accent
                        : atmosphere.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: MelodicaSpacing.xs),
              Flexible(
                child: Text(
                  totalLabel,
                  key: const ValueKey<String>('now_playing_total_time'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MelodicaTypography.timestamp.copyWith(
                    color: atmosphere.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
