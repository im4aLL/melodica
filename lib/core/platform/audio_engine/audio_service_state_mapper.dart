import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/playback_state.dart';
import '../../models/track.dart';

/// Pure mapper translating between `just_audio` player state, `audio_service`
/// [PlaybackState], and Melodica's [PlaybackQueueState].
class AudioServiceStateMapper {
  /// Creates an [AudioServiceStateMapper].
  const AudioServiceStateMapper();

  /// Builds an `audio_service` [PlaybackState] with media notification and
  /// lock-screen controls reflecting the current player state.
  PlaybackState toAudioServicePlaybackState({
    required PlaybackState current,
    required bool playing,
    required ProcessingState processingState,
    required LoopMode loopMode,
    required bool shuffleModeEnabled,
    required Duration position,
    required Duration bufferedPosition,
    required double speed,
    required int? queueIndex,
  }) {
    final AudioProcessingState serviceProcessingState =
        switch (processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        };

    final AudioServiceRepeatMode repeatMode = switch (loopMode) {
      LoopMode.off => AudioServiceRepeatMode.none,
      LoopMode.one => AudioServiceRepeatMode.one,
      LoopMode.all => AudioServiceRepeatMode.all,
    };

    final AudioServiceShuffleMode shuffleMode = shuffleModeEnabled
        ? AudioServiceShuffleMode.all
        : AudioServiceShuffleMode.none;

    return current.copyWith(
      controls: <MediaControl>[
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const <MediaAction>{
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const <int>[0, 1, 2],
      processingState: serviceProcessingState,
      playing: playing,
      updatePosition: position,
      bufferedPosition: bufferedPosition,
      speed: speed,
      queueIndex: queueIndex,
      repeatMode: repeatMode,
      shuffleMode: shuffleMode,
    );
  }

  /// Builds an idle `audio_service` [PlaybackState] clearing controls and
  /// active queue position when playback stops.
  PlaybackState toIdlePlaybackState(PlaybackState current) {
    return current.copyWith(
      controls: const <MediaControl>[],
      processingState: AudioProcessingState.idle,
      playing: false,
      queueIndex: null,
      updatePosition: Duration.zero,
      bufferedPosition: Duration.zero,
    );
  }

  /// Computes the effective playback index order for [trackCount] items,
  /// using [effectiveIndices] when valid and falling back to sequential order.
  List<int> resolveEffectiveOrder({
    required int trackCount,
    required List<int>? effectiveIndices,
    required bool isShuffleEnabled,
  }) {
    if (isShuffleEnabled &&
        effectiveIndices != null &&
        effectiveIndices.length == trackCount) {
      final bool isValid = effectiveIndices.every(
        (int idx) => idx >= 0 && idx < trackCount,
      );

      if (isValid) {
        return List<int>.unmodifiable(effectiveIndices);
      }
    }

    return List<int>.unmodifiable(
      List<int>.generate(trackCount, (int index) => index),
    );
  }

  /// Builds Melodica's [PlaybackQueueState] in effective playback order so the
  /// UI queue matches the engine's actual next/previous sequence.
  PlaybackQueueState toQueueState({
    required List<Track> tracks,
    required int currentIndex,
    required List<int>? effectiveIndices,
    required Duration position,
    required bool isPlaying,
    required bool isShuffleEnabled,
    required LoopMode loopMode,
  }) {
    final List<int> order = resolveEffectiveOrder(
      trackCount: tracks.length,
      effectiveIndices: effectiveIndices,
      isShuffleEnabled: isShuffleEnabled,
    );
    final String? trackId = currentIndex >= 0 && currentIndex < tracks.length
        ? tracks[currentIndex].id
        : null;

    return PlaybackQueueState(
      currentTrackId: trackId,
      queueTrackIds: order
          .map((int index) => tracks[index].id)
          .toList(growable: false),
      position: position,
      isPlaying: isPlaying,
      isShuffleEnabled: isShuffleEnabled,
      repeatMode: toRepeatMode(loopMode),
    );
  }

  /// Maps `just_audio`'s [LoopMode] to Melodica's [PlaybackRepeatMode].
  PlaybackRepeatMode toRepeatMode(LoopMode loopMode) {
    return switch (loopMode) {
      LoopMode.off => PlaybackRepeatMode.off,
      LoopMode.all => PlaybackRepeatMode.all,
      LoopMode.one => PlaybackRepeatMode.one,
    };
  }

  /// Maps `audio_service`'s [AudioServiceRepeatMode] to `just_audio`'s
  /// [LoopMode].
  LoopMode toLoopMode(AudioServiceRepeatMode repeatMode) {
    return switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => LoopMode.all,
    };
  }

  /// Maps Melodica's [PlaybackRepeatMode] to `audio_service`'s
  /// [AudioServiceRepeatMode].
  AudioServiceRepeatMode toServiceRepeatMode(PlaybackRepeatMode repeatMode) {
    return switch (repeatMode) {
      PlaybackRepeatMode.off => AudioServiceRepeatMode.none,
      PlaybackRepeatMode.all => AudioServiceRepeatMode.all,
      PlaybackRepeatMode.one => AudioServiceRepeatMode.one,
    };
  }
}
