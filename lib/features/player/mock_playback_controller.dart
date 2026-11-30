import 'dart:math' as math;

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
  })  : _tracks = List<Track>.of(tracks ?? MockFixtures.tracks),
        _state = initialState;

  final List<Track> _tracks;
  PlaybackQueueState _state;

  /// All available mock tracks known to the controller.
  List<Track> get tracks => List<Track>.unmodifiable(_tracks);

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

  /// Shuffles [tracks] and starts playback from the first shuffled track.
  void playShuffled(List<Track> tracks, {math.Random? random}) {
    if (tracks.isEmpty) {
      return;
    }

    final List<Track> shuffled = List<Track>.of(tracks);
    shuffled.shuffle(random);

    _state = PlaybackQueueState(
      currentTrackId: shuffled.first.id,
      queueTrackIds:
          shuffled.map((Track item) => item.id).toList(growable: false),
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: true,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Inserts [track] immediately after the current track in the active queue.
  void playNext(Track track) {
    if (currentTrack == null) {
      playTrack(track);
      return;
    }

    if (track.id == _state.currentTrackId) {
      return;
    }

    final List<String> updated = List<String>.of(_resolvedQueueIds());
    updated.remove(track.id);
    final int currentIndex = updated.indexOf(_state.currentTrackId!);
    final int insertIndex = currentIndex < 0 ? 0 : currentIndex + 1;
    updated.insert(insertIndex.clamp(0, updated.length), track.id);

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: List<String>.unmodifiable(updated),
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Appends [track] to the end of the active queue if not already queued.
  void addToQueue(Track track) {
    if (currentTrack == null) {
      playTrack(track);
      return;
    }

    final List<String> updated = List<String>.of(_resolvedQueueIds());
    if (!updated.contains(track.id)) {
      updated.add(track.id);
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: List<String>.unmodifiable(updated),
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Toggles the favorite flag for [trackId] in the in-memory track list.
  bool toggleFavorite(String trackId) {
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);
    if (index < 0) {
      return false;
    }

    final Track updated = _tracks[index].copyWith(
      isFavorite: !_tracks[index].isFavorite,
    );
    _tracks[index] = updated;
    notifyListeners();
    return updated.isFavorite;
  }

  /// Removes [trackId] from the in-memory mock library and active queue.
  void removeTrack(String trackId) {
    final int previousLength = _tracks.length;
    _tracks.removeWhere((Track item) => item.id == trackId);

    if (_tracks.length == previousLength) {
      return;
    }

    final int removedQueueIndex = _state.queueTrackIds.indexOf(trackId);
    final List<String> nextQueue = _state.queueTrackIds
        .where((String id) => id != trackId)
        .toList(growable: false);

    String? nextCurrentId = _state.currentTrackId;
    Duration nextPosition = _state.position;
    bool nextPlaying = _state.isPlaying;

    if (nextCurrentId == trackId) {
      nextPosition = Duration.zero;
      if (nextQueue.isNotEmpty) {
        final int targetIndex =
            removedQueueIndex < 0 || removedQueueIndex >= nextQueue.length
                ? 0
                : removedQueueIndex;
        nextCurrentId = nextQueue[targetIndex];
      } else if (_tracks.isNotEmpty) {
        nextCurrentId = _tracks.first.id;
      } else {
        nextCurrentId = null;
        nextPlaying = false;
      }
    }

    _state = PlaybackQueueState(
      currentTrackId: nextCurrentId,
      queueTrackIds: nextQueue,
      position: nextPosition,
      isPlaying: nextPlaying,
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
