import 'package:flutter/foundation.dart';

import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/playback_state.dart';
import '../../core/models/track.dart';

/// Lightweight in-memory playback controller for Phase 1 UI interactions.
///
/// Manages mock queue state, active track selection, play/pause toggling, and
/// next/previous track stepping without real audio output.
class MockPlaybackController extends ChangeNotifier {
  /// Creates a [MockPlaybackController] seeded with [tracks] and [initialState].
  MockPlaybackController({
    List<Track>? tracks,
    PlaybackQueueState initialState = MockFixtures.initialPlaybackState,
  })  : _tracks = List<Track>.unmodifiable(tracks ?? MockFixtures.tracks),
        _state = initialState;

  final List<Track> _tracks;
  PlaybackQueueState _state;

  /// All available mock tracks known to the controller.
  List<Track> get tracks => _tracks;

  /// Current immutable snapshot of the playback queue and transport state.
  PlaybackQueueState get state => _state;

  /// Returns the currently loaded [Track], or `null` if none is selected.
  Track? get currentTrack {
    final String? trackId = _state.currentTrackId;

    if (trackId == null) {
      return null;
    }

    for (final Track track in _tracks) {
      if (track.id == trackId) {
        return track;
      }
    }

    return null;
  }

  /// Returns the [AlbumPalette] associated with [currentTrack], falling back
  /// to the default palette when idle or unmapped.
  AlbumPalette get currentPalette =>
      MockFixtures.paletteById(currentTrack?.paletteId);

  /// Normalized playback progress in the range `0.0` to `1.0`.
  double get progress {
    final Track? track = currentTrack;

    if (track == null || track.duration.inMilliseconds <= 0) {
      return 0.0;
    }

    final double ratio =
        _state.position.inMilliseconds / track.duration.inMilliseconds;

    return ratio.clamp(0.0, 1.0);
  }

  /// Toggles between playing and paused states.
  void togglePlayPause() {
    if (currentTrack == null) {
      if (_tracks.isNotEmpty) {
        playTrack(_tracks.first);
      }

      return;
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: !_state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Advances to the next track in the active queue, wrapping to the start.
  void nextTrack() {
    final List<String> queue = _resolvedQueueIds();

    if (queue.isEmpty) {
      return;
    }

    final int currentIndex = queue.indexOf(_state.currentTrackId ?? '');
    final int nextIndex =
        currentIndex < 0 ? 0 : (currentIndex + 1) % queue.length;
    final String nextId = queue[nextIndex];

    _state = PlaybackQueueState(
      currentTrackId: nextId,
      queueTrackIds: queue,
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Steps back to the previous track in the active queue, wrapping to the end.
  void previousTrack() {
    final List<String> queue = _resolvedQueueIds();

    if (queue.isEmpty) {
      return;
    }

    final int currentIndex = queue.indexOf(_state.currentTrackId ?? '');
    final int previousIndex = currentIndex <= 0
        ? queue.length - 1
        : currentIndex - 1;
    final String previousId = queue[previousIndex];

    _state = PlaybackQueueState(
      currentTrackId: previousId,
      queueTrackIds: queue,
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Loads [track] as the active track and starts mock playback.
  ///
  /// When [queue] is provided, replaces the active queue with its track IDs.
  void playTrack(Track track, {List<Track>? queue}) {
    final List<String> nextQueue = queue != null
        ? queue.map((Track item) => item.id).toList(growable: false)
        : (_state.queueTrackIds.contains(track.id)
            ? _state.queueTrackIds
            : <String>[track.id, ..._state.queueTrackIds]);

    _state = PlaybackQueueState(
      currentTrackId: track.id,
      queueTrackIds: nextQueue,
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Updates the current playback [position], clamped to the active track's
  /// duration when available.
  void seekTo(Duration position) {
    final Track? track = currentTrack;
    Duration clamped = position.isNegative ? Duration.zero : position;

    if (track != null && clamped > track.duration) {
      clamped = track.duration;
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: clamped,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Returns the active queue IDs, falling back to all known tracks if empty.
  List<String> _resolvedQueueIds() {
    if (_state.queueTrackIds.isNotEmpty) {
      return _state.queueTrackIds;
    }

    return _tracks.map((Track track) => track.id).toList(growable: false);
  }
}
