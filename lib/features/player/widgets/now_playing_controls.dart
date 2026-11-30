import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/playback_state.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../now_playing_atmosphere.dart';

/// Top header bar for the Now Playing sheet with collapse, queue badge, and
/// optional stop-playback button.
class NowPlayingHeader extends StatelessWidget {
  /// Creates a [NowPlayingHeader].
  const NowPlayingHeader({
    required this.atmosphere,
    required this.onClose,
    super.key,
    this.queueLabel,
    this.onStop,
  });

  /// Active atmospheric colors.
  final NowPlayingAtmosphere atmosphere;

  /// Optional queue position label (for example `1 of 5`).
  final String? queueLabel;

  /// Callback invoked when the collapse button is tapped.
  final VoidCallback onClose;

  /// Optional callback invoked when the stop/close playback button is tapped.
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        PressableScale(
          semanticLabel: 'Close Now Playing',
          onTap: onClose,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: atmosphere.controlSurface,
              shape: BoxShape.circle,
              border: Border.all(
                color: atmosphere.controlBorder,
                width: MelodicaSpacing.hairline,
              ),
            ),
            child: Icon(
              Ionicons.chevronDown,
              color: atmosphere.textPrimary,
              size: 24,
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'NOW PLAYING',
                style: MelodicaTypography.labelSmall.copyWith(
                  color: atmosphere.textSecondary,
                  letterSpacing: 0.9,
                ),
              ),
              if (queueLabel != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  queueLabel!,
                  style: MelodicaTypography.timestamp.copyWith(
                    color: atmosphere.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (onStop != null)
          PressableScale(
            key: const ValueKey<String>('now_playing_stop_button'),
            semanticLabel: 'Stop and close Now Playing',
            onTap: onStop,
            child: Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: atmosphere.controlSurface,
                shape: BoxShape.circle,
                border: Border.all(
                  color: atmosphere.controlBorder,
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Icon(
                Ionicons.close,
                color: atmosphere.textPrimary,
                size: 20,
              ),
            ),
          )
        else
          const SizedBox(width: 40),
      ],
    );
  }
}

/// Track title, artist/album subtitle, and Favorite toggle button row.
class NowPlayingTrackMetadata extends StatelessWidget {
  /// Creates a [NowPlayingTrackMetadata] row.
  const NowPlayingTrackMetadata({
    required this.track,
    required this.atmosphere,
    required this.onToggleFavorite,
    super.key,
  });

  /// Currently loaded track, or `null` when idle.
  final Track? track;

  /// Active atmospheric colors.
  final NowPlayingAtmosphere atmosphere;

  /// Callback invoked when the favorite button is tapped.
  final VoidCallback? onToggleFavorite;

  @override
  Widget build(BuildContext context) {
    final bool isFavorite = track?.isFavorite ?? false;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                track?.title ?? 'Nothing Playing',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.displayMedium.copyWith(
                  color: atmosphere.textPrimary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.xxs),
              Text(
                track == null
                    ? 'Select a track from your library'
                    : '${track!.artist} - ${track!.album}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MelodicaTypography.bodyMedium.copyWith(
                  color: atmosphere.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: MelodicaSpacing.sm),
        PressableScale(
          semanticLabel: isFavorite ? 'Unfavorite' : 'Favorite',
          onTap: onToggleFavorite,
          child: Container(
            key: const ValueKey<String>('now_playing_favorite_button'),
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isFavorite
                  ? atmosphere.accentSoft
                  : atmosphere.controlSurface,
              shape: BoxShape.circle,
              border: Border.all(
                color: isFavorite
                    ? atmosphere.accent.withValues(alpha: 0.4)
                    : atmosphere.controlBorder,
                width: MelodicaSpacing.hairline,
              ),
            ),
            child: Icon(
              isFavorite ? Ionicons.heart : Ionicons.heartOutline,
              size: 22,
              color: isFavorite ? atmosphere.accent : atmosphere.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Primary playback controls: Shuffle, Previous, Play/Pause, Next, and Repeat.
class NowPlayingTransportRow extends StatelessWidget {
  /// Creates a [NowPlayingTransportRow].
  const NowPlayingTransportRow({
    required this.atmosphere,
    required this.isPlaying,
    required this.isShuffleEnabled,
    required this.repeatMode,
    required this.onToggleShuffle,
    required this.onPrevious,
    required this.onTogglePlayPause,
    required this.onNext,
    required this.onCycleRepeat,
    super.key,
  });

  /// Active atmospheric colors.
  final NowPlayingAtmosphere atmosphere;

  /// Whether playback is currently active.
  final bool isPlaying;

  /// Whether shuffle mode is enabled.
  final bool isShuffleEnabled;

  /// Active repeat mode.
  final PlaybackRepeatMode repeatMode;

  /// Callback to toggle shuffle mode.
  final VoidCallback onToggleShuffle;

  /// Callback to step to the previous track.
  final VoidCallback onPrevious;

  /// Callback to toggle play/pause.
  final VoidCallback onTogglePlayPause;

  /// Callback to advance to the next track.
  final VoidCallback onNext;

  /// Callback to cycle repeat mode (`Off` -> `All` -> `One`).
  final VoidCallback onCycleRepeat;

  @override
  Widget build(BuildContext context) {
    final bool isRepeatActive = repeatMode != PlaybackRepeatMode.off;
    final IconData repeatIcon = repeatMode == PlaybackRepeatMode.one
        ? Ionicons.repeatSharp
        : Ionicons.repeatOutline;
    final String repeatLabel = switch (repeatMode) {
      PlaybackRepeatMode.off => 'Repeat off',
      PlaybackRepeatMode.all => 'Repeat all',
      PlaybackRepeatMode.one => 'Repeat one',
    };

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        _ModeToggleIconButton(
          buttonKey: const ValueKey<String>('now_playing_shuffle_button'),
          icon: Ionicons.shuffle,
          semanticLabel: isShuffleEnabled ? 'Shuffle on' : 'Shuffle off',
          isActive: isShuffleEnabled,
          atmosphere: atmosphere,
          onTap: onToggleShuffle,
        ),
        PressableScale(
          semanticLabel: 'Previous track',
          onTap: onPrevious,
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            child: Icon(
              Ionicons.playSkipBack,
              size: 32,
              color: atmosphere.textPrimary,
            ),
          ),
        ),
        PressableScale(
          semanticLabel: isPlaying ? 'Pause' : 'Play',
          onTap: onTogglePlayPause,
          child: Container(
            key: const ValueKey<String>('now_playing_play_pause_button'),
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: atmosphere.accent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isPlaying ? Ionicons.pause : Ionicons.play,
              size: 34,
              color: atmosphere.onAccent,
            ),
          ),
        ),
        PressableScale(
          semanticLabel: 'Next track',
          onTap: onNext,
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            child: Icon(
              Ionicons.playSkipForward,
              size: 32,
              color: atmosphere.textPrimary,
            ),
          ),
        ),
        _ModeToggleIconButton(
          buttonKey: const ValueKey<String>('now_playing_repeat_button'),
          icon: repeatIcon,
          semanticLabel: repeatLabel,
          isActive: isRepeatActive,
          atmosphere: atmosphere,
          onTap: onCycleRepeat,
        ),
      ],
    );
  }
}

/// Secondary transport mode toggle button (Shuffle / Repeat) with an active
/// indicator dot when enabled.
class _ModeToggleIconButton extends StatelessWidget {
  /// Creates a [_ModeToggleIconButton].
  const _ModeToggleIconButton({
    required this.buttonKey,
    required this.icon,
    required this.semanticLabel,
    required this.isActive,
    required this.atmosphere,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String semanticLabel;
  final bool isActive;
  final NowPlayingAtmosphere atmosphere;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      semanticLabel: semanticLabel,
      onTap: onTap,
      child: SizedBox(
        key: buttonKey,
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Icon(
              icon,
              size: 22,
              color: isActive ? atmosphere.accent : atmosphere.textSecondary,
            ),
            Positioned(
              bottom: 4,
              child: AnimatedOpacity(
                opacity: isActive ? 1.0 : 0.0,
                duration: MelodicaMotion.fast,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: atmosphere.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom action bar providing Add to Playlist and Up Next queue triggers.
class NowPlayingFooterActions extends StatelessWidget {
  /// Creates a [NowPlayingFooterActions] bar.
  const NowPlayingFooterActions({
    required this.atmosphere,
    required this.upNextCount,
    required this.canAddToPlaylist,
    required this.onAddToPlaylist,
    required this.onOpenUpNext,
    super.key,
  });

  /// Active atmospheric colors.
  final NowPlayingAtmosphere atmosphere;

  /// Number of upcoming tracks in the queue.
  final int upNextCount;

  /// Whether a track is loaded and eligible to be added to a playlist.
  final bool canAddToPlaylist;

  /// Callback to open the playlist picker sheet.
  final VoidCallback onAddToPlaylist;

  /// Callback to open the Up Next queue bottom sheet.
  final VoidCallback onOpenUpNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: PressableScale(
            semanticLabel: 'Add to Playlist',
            onTap: canAddToPlaylist ? onAddToPlaylist : null,
            child: Container(
              key: const ValueKey<String>('now_playing_add_to_playlist_button'),
              height: 44,
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: atmosphere.controlSurface,
                borderRadius: MelodicaRadii.pillRadius,
                border: Border.all(
                  color: atmosphere.controlBorder,
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Ionicons.addCircleOutline,
                    size: 18,
                    color: canAddToPlaylist
                        ? atmosphere.textPrimary
                        : atmosphere.textMuted,
                  ),
                  const SizedBox(width: MelodicaSpacing.xs),
                  Flexible(
                    child: Text(
                      'Add to Playlist',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: canAddToPlaylist
                            ? atmosphere.textPrimary
                            : atmosphere.textMuted,
                      ),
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
            semanticLabel: 'Up Next',
            onTap: onOpenUpNext,
            child: Container(
              key: const ValueKey<String>('now_playing_up_next_button'),
              height: 44,
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: atmosphere.controlSurface,
                borderRadius: MelodicaRadii.pillRadius,
                border: Border.all(
                  color: atmosphere.controlBorder,
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    Ionicons.listOutline,
                    size: 18,
                    color: atmosphere.textPrimary,
                  ),
                  const SizedBox(width: MelodicaSpacing.xs),
                  Flexible(
                    child: Text(
                      'Up Next',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: atmosphere.textPrimary,
                      ),
                    ),
                  ),
                  if (upNextCount > 0) ...<Widget>[
                    const SizedBox(width: MelodicaSpacing.xs),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: atmosphere.accentSoft,
                        borderRadius: MelodicaRadii.pillRadius,
                      ),
                      child: Text(
                        '$upNextCount',
                        style: MelodicaTypography.timestamp.copyWith(
                          color: atmosphere.accent,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
