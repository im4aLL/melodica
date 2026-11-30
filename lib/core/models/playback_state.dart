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
