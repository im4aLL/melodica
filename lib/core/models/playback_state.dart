import 'package:flutter/foundation.dart';

/// Repeat behavior for the audio playback queue.
enum PlaybackRepeatMode {
  /// Playback stops at the end of the queue.
  off,

  /// Queue loops back to the first track after the last track.
  all,

  /// Current track repeats indefinitely.
  one,
}

/// Snapshot of the active playback queue and transport state.
@immutable
class PlaybackQueueState {
  /// Creates an immutable [PlaybackQueueState].
  const PlaybackQueueState({
    required this.currentTrackId,
    required this.queueTrackIds,
    required this.position,
    required this.isPlaying,
    required this.isShuffleEnabled,
    required this.repeatMode,
  });

  /// ID of the currently loaded track, or null when idle.
  final String? currentTrackId;

  /// Ordered list of track IDs in the active queue.
  final List<String> queueTrackIds;

  /// Current playback position within [currentTrackId].
  final Duration position;

  /// Whether audio is actively playing.
  final bool isPlaying;

  /// Whether shuffle mode is active.
  final bool isShuffleEnabled;

  /// Current repeat mode.
  final PlaybackRepeatMode repeatMode;
}

/// Durable snapshot of the playback queue and transport settings persisted
/// across app restarts and car auto-resume sessions.
@immutable
class PersistedPlaybackState {
  /// Creates an immutable [PersistedPlaybackState].
  const PersistedPlaybackState({
    required this.currentTrackId,
    required this.queueTrackIds,
    required this.position,
    required this.isShuffleEnabled,
    required this.repeatMode,
    required this.updatedAt,
  });

  /// Creates a [PersistedPlaybackState] from a live [PlaybackQueueState].
  factory PersistedPlaybackState.fromQueueState(
    PlaybackQueueState state, {
    DateTime? updatedAt,
  }) {
    return PersistedPlaybackState(
      currentTrackId: state.currentTrackId,
      queueTrackIds: List<String>.unmodifiable(state.queueTrackIds),
      position: state.position.isNegative ? Duration.zero : state.position,
      isShuffleEnabled: state.isShuffleEnabled,
      repeatMode: state.repeatMode,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  /// ID of the active track when state was persisted, or `null` when idle.
  final String? currentTrackId;

  /// Ordered list of track IDs in the persisted queue.
  final List<String> queueTrackIds;

  /// Playback position within [currentTrackId].
  final Duration position;

  /// Whether shuffle mode was enabled.
  final bool isShuffleEnabled;

  /// Active repeat mode when state was persisted.
  final PlaybackRepeatMode repeatMode;

  /// Timestamp when this state snapshot was saved.
  final DateTime updatedAt;

  /// Converts this snapshot back into a live [PlaybackQueueState].
  PlaybackQueueState toQueueState({bool isPlaying = false}) {
    return PlaybackQueueState(
      currentTrackId: currentTrackId,
      queueTrackIds: List<String>.unmodifiable(queueTrackIds),
      position: position,
      isPlaying: isPlaying,
      isShuffleEnabled: isShuffleEnabled,
      repeatMode: repeatMode,
    );
  }
}
