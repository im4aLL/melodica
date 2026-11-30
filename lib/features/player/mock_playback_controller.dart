import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/database/track_repository.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/playback_state.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../playlists/playlist_store.dart';

/// Lightweight in-memory playback controller for Phase 1 UI interactions.
///
/// Manages mock queue state, active track selection, play/pause toggling, and
/// next/previous track stepping without real audio output.
class MockPlaybackController extends ChangeNotifier {
  /// Creates a [MockPlaybackController] seeded with [tracks], [playlists], and
  /// [initialState].
  MockPlaybackController({
    List<Track>? tracks,
    List<Playlist>? playlists,
    PlaybackQueueState initialState = MockFixtures.initialPlaybackState,
    this.trackRepository,
  })  : _tracks = List<Track>.of(tracks ?? MockFixtures.tracks),
        _playlistStore = PlaylistStore(initialPlaylists: playlists),
        _state = initialState;

  final List<Track> _tracks;
  final PlaylistStore _playlistStore;
  final TrackRepository? trackRepository;
  PlaybackQueueState _state;

  /// All available mock tracks known to the controller.
  List<Track> get tracks => List<Track>.unmodifiable(_tracks);

  /// Dynamic smart lists derived from [tracks].
  List<Playlist> get smartLists => _playlistStore.buildSmartLists(_tracks);

  /// User-created playlists in display order.
  List<Playlist> get userPlaylists => _playlistStore.userPlaylists;

  /// Combined smart lists and user playlists.
  List<Playlist> get playlists =>
      List<Playlist>.unmodifiable(<Playlist>[...smartLists, ...userPlaylists]);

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

  /// Resolved ordered list of [Track] objects currently in the active queue.
  List<Track> get queueTracks {
    final List<Track> resolved = <Track>[];

    for (final String trackId in _state.queueTrackIds) {
      final Track? track = _findTrackById(trackId);
      if (track != null) {
        resolved.add(track);
      }
    }

    return List<Track>.unmodifiable(resolved);
  }

  /// Zero-based index of [currentTrack] within [PlaybackQueueState.queueTrackIds],
  /// or `-1` when no current track is present in the queue.
  int get currentQueueIndex {
    final String? trackId = _state.currentTrackId;
    if (trackId == null) {
      return -1;
    }

    return _state.queueTrackIds.indexOf(trackId);
  }

  /// Ordered list of upcoming [Track] items strictly after [currentTrack].
  List<Track> get upNextTracks {
    final int currentIndex = currentQueueIndex;

    if (currentIndex < 0 || currentIndex + 1 >= _state.queueTrackIds.length) {
      return const <Track>[];
    }

    final List<Track> upcoming = <Track>[];
    for (int i = currentIndex + 1; i < _state.queueTrackIds.length; i++) {
      final Track? track = _findTrackById(_state.queueTrackIds[i]);
      if (track != null) {
        upcoming.add(track);
      }
    }

    return List<Track>.unmodifiable(upcoming);
  }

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

  /// Stops playback, clears the active track and queue, and hides the
  /// mini-player.
  void stopPlayback() {
    _state = PlaybackQueueState(
      currentTrackId: null,
      queueTrackIds: const <String>[],
      position: Duration.zero,
      isPlaying: false,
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
    _recordTrackPlayback(nextId);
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
    _recordTrackPlayback(previousId);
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
    _recordTrackPlayback(track.id);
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
    _recordTrackPlayback(shuffled.first.id);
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
    if (trackRepository != null) {
      unawaited(
        trackRepository!
            .setFavorite(trackId, isFavorite: updated.isFavorite)
            .catchError((_) => false),
      );
    }
    notifyListeners();
    return updated.isFavorite;
  }

  /// Updates in-memory playback counters and persists to SQLite when wired.
  void _recordTrackPlayback(String trackId) {
    final DateTime now = DateTime.now();
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);
    if (index >= 0) {
      _tracks[index] = _tracks[index].copyWith(
        lastPlayedAt: now,
        playCount: _tracks[index].playCount + 1,
      );
    }
    if (trackRepository != null) {
      unawaited(
        trackRepository!
            .recordPlayback(trackId, playedAt: now)
            .catchError((_) => false),
      );
    }
  }

  /// Replaces the controller's in-memory tracks (and optionally [playlists])
  /// after a SQLite load or MediaStore sync, pruning any removed track IDs from
  /// the active queue.
  void replaceLibrary({
    required List<Track> tracks,
    List<Playlist>? playlists,
  }) {
    _tracks
      ..clear()
      ..addAll(tracks);

    if (playlists != null) {
      _playlistStore.replaceAll(playlists);
    }

    final Set<String> validIds = _tracks.map((Track t) => t.id).toSet();
    final List<String> nextQueue = _state.queueTrackIds
        .where(validIds.contains)
        .toList(growable: false);

    String? nextCurrentId = _state.currentTrackId;
    Duration nextPosition = _state.position;
    bool nextPlaying = _state.isPlaying;

    if (nextCurrentId != null && !validIds.contains(nextCurrentId)) {
      nextPosition = Duration.zero;
      if (nextQueue.isNotEmpty) {
        nextCurrentId = nextQueue.first;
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

  /// Removes [trackId] from the in-memory mock library and active queue.
  void removeTrack(String trackId) {
    final int previousLength = _tracks.length;
    _tracks.removeWhere((Track item) => item.id == trackId);

    if (_tracks.length == previousLength) {
      return;
    }

    _playlistStore.removeTrackFromAll(trackId);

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

  /// Toggles shuffle mode on or off in mock playback state.
  void toggleShuffle() {
    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: !_state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    notifyListeners();
  }

  /// Cycles repeat mode through [PlaybackRepeatMode.off],
  /// [PlaybackRepeatMode.all], and [PlaybackRepeatMode.one].
  void cycleRepeatMode() {
    final PlaybackRepeatMode nextMode = switch (_state.repeatMode) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: nextMode,
    );
    notifyListeners();
  }

  /// Reorders an item inside [upNextTracks] from [oldIndex] to [newIndex].
  ///
  /// Both [oldIndex] and [newIndex] are zero-based indices into [upNextTracks],
  /// matching Flutter's `ReorderableListView.onReorderItem` contract.
  void reorderUpNext(int oldIndex, int newIndex) {
    final int currentIndex = currentQueueIndex;
    if (currentIndex < 0) {
      return;
    }

    final int upNextStart = currentIndex + 1;
    final int upNextCount = _state.queueTrackIds.length - upNextStart;

    if (oldIndex < 0 ||
        oldIndex >= upNextCount ||
        newIndex < 0 ||
        newIndex >= upNextCount ||
        oldIndex == newIndex) {
      return;
    }

    final List<String> updated = List<String>.of(_state.queueTrackIds);
    final String movedId = updated.removeAt(upNextStart + oldIndex);
    updated.insert(upNextStart + newIndex, movedId);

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

  /// Removes the track at [upNextIndex] from [upNextTracks] without deleting
  /// it from the mock library.
  void removeUpNextAt(int upNextIndex) {
    final int currentIndex = currentQueueIndex;
    if (currentIndex < 0) {
      return;
    }

    final int queueIndex = currentIndex + 1 + upNextIndex;
    if (upNextIndex < 0 || queueIndex >= _state.queueTrackIds.length) {
      return;
    }

    final List<String> updated = List<String>.of(_state.queueTrackIds);
    updated.removeAt(queueIndex);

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

  /// Removes all tracks scheduled after [currentTrack] from the active queue.
  void clearUpNext() {
    final int currentIndex = currentQueueIndex;
    if (currentIndex < 0 || currentIndex + 1 >= _state.queueTrackIds.length) {
      return;
    }

    final List<String> updated = _state.queueTrackIds.sublist(
      0,
      currentIndex + 1,
    );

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

  /// Resolves the live [Playlist] snapshot for [playlistId], or `null` if
  /// not found.
  Playlist? findPlaylistById(String playlistId) {
    return _playlistStore.findById(playlistId, _tracks);
  }

  /// Resolves the ordered [Track] instances belonging to [playlist].
  List<Track> tracksForPlaylist(Playlist playlist) {
    return _playlistStore.tracksForPlaylist(playlist, _tracks);
  }

  /// Creates a new user playlist named [name] and notifies listeners.
  Playlist createPlaylist(
    String name, {
    List<String> initialTrackIds = const <String>[],
  }) {
    final Playlist created = _playlistStore.createPlaylist(
      name,
      initialTrackIds: initialTrackIds,
    );
    notifyListeners();
    return created;
  }

  /// Renames user playlist [playlistId] to [newName] and notifies listeners.
  void renamePlaylist(String playlistId, String newName) {
    if (_playlistStore.renamePlaylist(playlistId, newName)) {
      notifyListeners();
    }
  }

  /// Deletes user playlist [playlistId] and notifies listeners.
  void deletePlaylist(String playlistId) {
    if (_playlistStore.deletePlaylist(playlistId)) {
      notifyListeners();
    }
  }

  /// Reorders a track inside user playlist [playlistId] from [oldIndex] to
  /// [newIndex] and notifies listeners.
  void reorderPlaylistTracks(String playlistId, int oldIndex, int newIndex) {
    if (_playlistStore.reorderTracks(playlistId, oldIndex, newIndex)) {
      notifyListeners();
    }
  }

  /// Removes [trackId] from user playlist [playlistId] and notifies listeners.
  void removeTrackFromPlaylist(String playlistId, String trackId) {
    if (_playlistStore.removeTrackFromPlaylist(playlistId, trackId)) {
      notifyListeners();
    }
  }

  /// Updates [trackId] membership across all user playlists to match
  /// [selectedPlaylistIds] and notifies listeners.
  void setTrackPlaylists(String trackId, Set<String> selectedPlaylistIds) {
    if (_playlistStore.setTrackPlaylists(trackId, selectedPlaylistIds)) {
      notifyListeners();
    }
  }

  /// Returns the [Track] matching [trackId], or `null` if not found.
  Track? _findTrackById(String trackId) {
    for (final Track track in _tracks) {
      if (track.id == trackId) {
        return track;
      }
    }

    return null;
  }

  /// Returns the active queue IDs, falling back to all known tracks if empty.
  List<String> _resolvedQueueIds() {
    if (_state.queueTrackIds.isNotEmpty) {
      return _state.queueTrackIds;
    }

    return _tracks.map((Track track) => track.id).toList(growable: false);
  }
}
