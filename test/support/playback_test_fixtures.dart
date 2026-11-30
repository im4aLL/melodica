import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';

/// Deterministic, manually advanced clock for throttle and timestamp tests.
class FakeClock {
  /// Creates a [FakeClock] starting at [start] (or a fixed 2026 timestamp).
  FakeClock([DateTime? start]) : current = start ?? DateTime(2026, 1, 1, 12);

  /// Current simulated instant.
  DateTime current;

  /// Advances the simulated instant by [delta].
  void advance(Duration delta) {
    current = current.add(delta);
  }

  /// Returns [current] so the instance can be passed as a `clock` callback.
  DateTime call() => current;
}

/// Builds a deterministic [Track] fixture for playback persistence tests.
Track buildTestTrack({
  required String id,
  String? title,
  Duration duration = const Duration(minutes: 3, seconds: 20),
  int playCount = 0,
  DateTime? lastPlayedAt,
  bool isFavorite = false,
  String artist = 'Artist',
  String album = 'Album',
}) {
  return Track(
    id: id,
    fileName: '$id.mp3',
    title: title ?? 'Track $id',
    artist: artist,
    album: album,
    duration: duration,
    dateAdded: DateTime(2026, 1, 1),
    playCount: playCount,
    lastPlayedAt: lastPlayedAt,
    isFavorite: isFavorite,
    contentUri: 'content://media/external/audio/media/$id',
  );
}

/// Builds an idle [PlaybackQueueState] with no active track or queue.
PlaybackQueueState idlePlaybackState({
  bool isShuffleEnabled = false,
  PlaybackRepeatMode repeatMode = PlaybackRepeatMode.off,
}) {
  return PlaybackQueueState(
    currentTrackId: null,
    queueTrackIds: const <String>[],
    position: Duration.zero,
    isPlaying: false,
    isShuffleEnabled: isShuffleEnabled,
    repeatMode: repeatMode,
  );
}

/// Builds a [PlaybackQueueState] with explicit transport and queue values.
PlaybackQueueState buildPlaybackState({
  String? currentTrackId,
  List<String> queueTrackIds = const <String>[],
  Duration position = Duration.zero,
  bool isPlaying = true,
  bool isShuffleEnabled = false,
  PlaybackRepeatMode repeatMode = PlaybackRepeatMode.off,
}) {
  return PlaybackQueueState(
    currentTrackId: currentTrackId,
    queueTrackIds: List<String>.unmodifiable(queueTrackIds),
    position: position,
    isPlaying: isPlaying,
    isShuffleEnabled: isShuffleEnabled,
    repeatMode: repeatMode,
  );
}
