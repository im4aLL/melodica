import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/database/playback_state_repository.dart';
import '../../core/database/track_repository.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/playback_state.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/platform/audio_engine/audio_engine_models.dart';
import '../../core/platform/audio_engine/audio_session_controller.dart';
import '../../core/platform/audio_engine/melodica_audio_handler.dart';
import '../playlists/playlist_store.dart';
import 'playback_engine_bridge.dart';
import 'playback_restore_planner.dart';
import 'playback_state_persistence_coordinator.dart';

/// Playback and library state controller for Melodica's player UI.
///
/// Use [MockPlaybackController.live] in production to bind an
/// [AudioSessionController] with empty initial state (no fixture defaults).
/// The default constructor remains available for in-memory Phase 1 UI tests.
///
/// Architectural note: this class intentionally retains both the Phase 1
/// in-memory fallback and the Phase 2 live [PlaybackEngineBridge] wiring until
/// a dedicated post-Phase-2 cleanup replaces the in-memory branch with an
/// in-memory [AudioSessionController] implementation.
class MockPlaybackController extends ChangeNotifier {
  /// Creates a [MockPlaybackController] seeded with [tracks], [playlists], and
  /// [initialState] for tests or explicit state injection.
  MockPlaybackController({
    List<Track>? tracks,
    List<Playlist>? playlists,
    PlaybackQueueState initialState = MockFixtures.initialPlaybackState,
    this._trackRepository,
    PlaybackStateRepository? playbackStateRepository,
    this._audioSessionController,
    Duration positionSaveInterval =
        PlaybackStatePersistenceCoordinator.defaultPositionSaveInterval,
    DateTime Function()? clock,
  }) : _tracks = List<Track>.of(tracks ?? MockFixtures.tracks),
       _playlistStore = PlaylistStore(initialPlaylists: playlists),
       _clock = clock ?? DateTime.now,
       _state = initialState,
       _persistenceCoordinator = playbackStateRepository != null
           ? PlaybackStatePersistenceCoordinator(
               repository: playbackStateRepository,
               positionSaveInterval: positionSaveInterval,
               clock: clock,
             )
           : null {
    _initEngineBridge();
  }

  /// Creates a production playback controller bound to a live
  /// [audioSessionController] with empty initial library/queue state and no
  /// fixture defaults.
  MockPlaybackController.live({
    required AudioSessionController this._audioSessionController,
    required TrackRepository this._trackRepository,
    PlaybackStateRepository? playbackStateRepository,
    List<Track> tracks = const <Track>[],
    List<Playlist> playlists = const <Playlist>[],
    Duration positionSaveInterval =
        PlaybackStatePersistenceCoordinator.defaultPositionSaveInterval,
    DateTime Function()? clock,
  }) : _tracks = List<Track>.of(tracks),
       _playlistStore = PlaylistStore(initialPlaylists: playlists),
       _clock = clock ?? DateTime.now,
       _state = const PlaybackQueueState(
         currentTrackId: null,
         queueTrackIds: <String>[],
         position: Duration.zero,
         isPlaying: false,
         isShuffleEnabled: false,
         repeatMode: PlaybackRepeatMode.off,
       ),
       _persistenceCoordinator = playbackStateRepository != null
           ? PlaybackStatePersistenceCoordinator(
               repository: playbackStateRepository,
               positionSaveInterval: positionSaveInterval,
               clock: clock,
             )
           : null {
    _initEngineBridge();
  }

  final List<Track> _tracks;
  final PlaylistStore _playlistStore;
  final TrackRepository? _trackRepository;
  final AudioSessionController? _audioSessionController;
  final DateTime Function() _clock;
  final Set<String> _pendingRemovalIds = <String>{};
  PlaybackQueueState _state;
  PlaybackEngineBridge? _engineBridge;
  final PlaybackStatePersistenceCoordinator? _persistenceCoordinator;
  Future<void> _historyWriteChain = Future<void>.value();

  /// Stream of recoverable playback failures from the attached audio engine.
  Stream<AudioPlaybackFailure> get playbackFailureStream =>
      _engineBridge?.playbackFailureStream ??
      const Stream<AudioPlaybackFailure>.empty();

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
    final List<({int queueIndex, Track track})> entries =
        _resolvedUpNextEntries();

    if (entries.isEmpty) {
      return const <Track>[];
    }

    return List<Track>.unmodifiable(
      entries.map((({int queueIndex, Track track}) entry) => entry.track),
    );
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
    if (_engineBridge != null) {
      _engineBridge!.togglePlayPause(
        currentState: _state,
        fallbackTracks: _tracks,
      );
      return;
    }

    if (currentTrack == null) {
      if (_tracks.isNotEmpty) {
        playTrack(_tracks.first, queue: _tracks);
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
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Stops playback, clears the active track and queue, and hides the
  /// mini-player.
  void stopPlayback() {
    if (_engineBridge != null) {
      _engineBridge!.stopPlayback();
      return;
    }

    _state = PlaybackQueueState(
      currentTrackId: null,
      queueTrackIds: const <String>[],
      position: Duration.zero,
      isPlaying: false,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Advances to the next track in the active queue, wrapping to the start.
  void nextTrack() {
    if (_engineBridge != null) {
      _engineBridge!.nextTrack(currentState: _state, fallbackTracks: _tracks);
      return;
    }

    final List<String> queue = _resolvedQueueIds();

    if (queue.isEmpty) {
      return;
    }

    final int currentIndex = queue.indexOf(_state.currentTrackId ?? '');
    final int nextIndex = currentIndex < 0
        ? 0
        : (currentIndex + 1) % queue.length;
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
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Restarts the current track when elapsed position exceeds 3 seconds, or
  /// steps back to the previous track in the active queue otherwise.
  void previousTrack() {
    if (_engineBridge != null) {
      _engineBridge!.previousTrack(
        currentState: _state,
        fallbackTracks: _tracks,
      );
      return;
    }

    final List<String> queue = _resolvedQueueIds();

    if (queue.isEmpty) {
      return;
    }

    if (_state.currentTrackId != null &&
        _state.position > MelodicaAudioHandler.previousRestartThreshold) {
      _state = PlaybackQueueState(
        currentTrackId: _state.currentTrackId,
        queueTrackIds: _state.queueTrackIds,
        position: Duration.zero,
        isPlaying: _state.isPlaying,
        isShuffleEnabled: _state.isShuffleEnabled,
        repeatMode: _state.repeatMode,
      );
      _persistenceCoordinator?.onStateChanged(_state);
      notifyListeners();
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
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Loads [track] as the active track and starts playback.
  ///
  /// When [queue] is provided, replaces the active queue with its tracks.
  void playTrack(Track track, {List<Track>? queue}) {
    if (_engineBridge != null) {
      _engineBridge!.playTrack(
        track,
        currentState: _state,
        queue: queue,
        resolveTracks: (List<String> ids) =>
            _tracksForIds(ids, fallback: track),
      );
      return;
    }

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
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Shuffles [tracks] and starts playback from a randomly selected track.
  void playShuffled(List<Track> tracks, {math.Random? random}) {
    if (tracks.isEmpty) {
      return;
    }

    if (_engineBridge != null) {
      _engineBridge!.playShuffled(tracks, random: random);
      return;
    }

    final List<Track> shuffled = List<Track>.of(tracks);
    shuffled.shuffle(random);

    _state = PlaybackQueueState(
      currentTrackId: shuffled.first.id,
      queueTrackIds: shuffled
          .map((Track item) => item.id)
          .toList(growable: false),
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: true,
      repeatMode: _state.repeatMode,
    );
    _recordTrackPlayback(shuffled.first.id);
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Inserts [track] immediately after the current track in the active queue.
  void playNext(Track track) {
    if (_engineBridge != null) {
      _engineBridge!.playNext(track);
      return;
    }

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
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Appends [track] to the end of the active queue if not already queued.
  void addToQueue(Track track) {
    if (_engineBridge != null) {
      _engineBridge!.addToQueue(track);
      return;
    }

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
    _persistenceCoordinator?.onStateChanged(_state);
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
    final TrackRepository? repository = _trackRepository;

    if (repository != null) {
      unawaited(
        repository.setFavorite(trackId, isFavorite: updated.isFavorite).catchError(
          (Object error, StackTrace stackTrace) {
            debugPrint('Failed to persist favorite for $trackId: $error');
            debugPrintStack(stackTrace: stackTrace);
            return false;
          },
        ),
      );
    }

    notifyListeners();
    return updated.isFavorite;
  }

  /// Updates in-memory playback counters and persists to SQLite when wired.
  void _recordTrackPlayback(String trackId) {
    final DateTime now = _clock();
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);

    if (index >= 0) {
      _tracks[index] = _tracks[index].copyWith(
        lastPlayedAt: now,
        playCount: _tracks[index].playCount + 1,
      );
    }

    final TrackRepository? repository = _trackRepository;

    if (repository != null) {
      _historyWriteChain = _historyWriteChain.then((_) async {
        try {
          await repository.recordPlayback(trackId, playedAt: now);
        } catch (error, stackTrace) {
          debugPrint('Failed to persist playback history for $trackId: $error');
          debugPrintStack(stackTrace: stackTrace);
        }
      });
    }
  }

  /// Replaces the controller's in-memory tracks (and optionally [playlists])
  /// after a SQLite load or MediaStore sync, pruning any removed track IDs from
  /// the active queue.
  ///
  /// When [removedTrackIds] is supplied (e.g. from `LibrarySyncResult`), only
  /// those explicitly removed IDs are pruned from the active queue so a
  /// transient/partial scan cannot destructively drop queued tracks.
  void replaceLibrary({
    required List<Track> tracks,
    List<Playlist>? playlists,
    Set<String>? removedTrackIds,
  }) {
    final Track? activeTrackBeforeReplace = currentTrack;

    _tracks
      ..clear()
      ..addAll(tracks);

    if (playlists != null) {
      _playlistStore.replaceAll(playlists);
    }

    final Set<String> validIds = _tracks.map((Track t) => t.id).toSet();

    if (_engineBridge != null) {
      final List<String> missingIds = <String>[];

      for (final String trackId in _state.queueTrackIds) {
        if (_pendingRemovalIds.contains(trackId)) {
          continue;
        }

        final bool shouldPrune = removedTrackIds != null
            ? removedTrackIds.contains(trackId)
            : !validIds.contains(trackId);

        if (shouldPrune && !missingIds.contains(trackId)) {
          missingIds.add(trackId);
        }
      }

      if (missingIds.isNotEmpty) {
        String? retainedActiveId;

        if (activeTrackBeforeReplace != null &&
            missingIds.contains(activeTrackBeforeReplace.id) &&
            !validIds.contains(activeTrackBeforeReplace.id)) {
          _tracks.add(activeTrackBeforeReplace);
          retainedActiveId = activeTrackBeforeReplace.id;
        }

        unawaited(
          _pruneEngineQueue(missingIds, retainedActiveId: retainedActiveId),
        );
      }

      notifyListeners();
      return;
    }

    final List<String> nextQueue = _state.queueTrackIds
        .where((String id) {
          if (removedTrackIds != null) {
            return !removedTrackIds.contains(id);
          }

          return validIds.contains(id);
        })
        .toList(growable: false);

    String? nextCurrentId = _state.currentTrackId;
    Duration nextPosition = _state.position;
    bool nextPlaying = _state.isPlaying;

    if (nextCurrentId != null && !nextQueue.contains(nextCurrentId) &&
        (removedTrackIds == null
            ? !validIds.contains(nextCurrentId)
            : removedTrackIds.contains(nextCurrentId))) {
      nextPosition = Duration.zero;
      if (nextQueue.isNotEmpty) {
        nextCurrentId = nextQueue.first;
      } else {
        nextCurrentId = null;
        nextPlaying = false;
      }
    }

    final bool queueChanged =
        nextCurrentId != _state.currentTrackId ||
        nextQueue.length != _state.queueTrackIds.length;

    _state = PlaybackQueueState(
      currentTrackId: nextCurrentId,
      queueTrackIds: nextQueue,
      position: nextPosition,
      isPlaying: nextPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );

    if (queueChanged) {
      _persistenceCoordinator?.onStateChanged(_state);
    }

    notifyListeners();
  }

  /// Removes [trackId] from the in-memory library and active queue, returning
  /// `true` when the track was removed.
  ///
  /// When bound to a live [AudioSessionController], awaits engine queue removal
  /// before mutating [_tracks] so [currentTrack] never flickers to `null` and
  /// concurrent sync/playlist reloads cannot double-remove another track. If
  /// the engine removal fails, leaves [_tracks] and [_playlistStore] unchanged
  /// and returns `false` so UI state stays coherent with active audio.
  Future<bool> removeTrack(String trackId) async {
    final bool existsInLibrary = _tracks.any((Track item) => item.id == trackId);

    if (!existsInLibrary) {
      return false;
    }

    if (_engineBridge != null) {
      if (_state.queueTrackIds.contains(trackId)) {
        _pendingRemovalIds.add(trackId);
        final bool removedFromEngine;

        try {
          removedFromEngine = await _engineBridge!.removeQueueTrackById(
            trackId,
          );
        } finally {
          _pendingRemovalIds.remove(trackId);
        }

        if (!removedFromEngine) {
          return false;
        }
      }

      _tracks.removeWhere((Track item) => item.id == trackId);
      _playlistStore.removeTrackFromAll(trackId);
      notifyListeners();
      return true;
    }

    _tracks.removeWhere((Track item) => item.id == trackId);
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
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
    return true;
  }

  /// Updates the current playback [position], clamped to the active track's
  /// duration when available.
  void seekTo(Duration position) {
    final Track? track = currentTrack;
    Duration clamped = position.isNegative ? Duration.zero : position;

    if (track != null && clamped > track.duration) {
      clamped = track.duration;
    }

    if (_engineBridge != null) {
      _engineBridge!.seekTo(clamped);

      if (_persistenceCoordinator != null) {
        unawaited(
          _persistenceCoordinator.persistNow(
            PlaybackQueueState(
              currentTrackId: _state.currentTrackId,
              queueTrackIds: _state.queueTrackIds,
              position: clamped,
              isPlaying: _state.isPlaying,
              isShuffleEnabled: _state.isShuffleEnabled,
              repeatMode: _state.repeatMode,
            ),
          ),
        );
      }

      return;
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: clamped,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );

    if (_persistenceCoordinator != null) {
      unawaited(_persistenceCoordinator.persistNow(_state));
    }

    notifyListeners();
  }

  /// Toggles shuffle mode on or off.
  void toggleShuffle() {
    final bool nextShuffle = !_state.isShuffleEnabled;

    if (_engineBridge != null) {
      _engineBridge!.setShuffleEnabled(nextShuffle);
      return;
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: nextShuffle,
      repeatMode: _state.repeatMode,
    );
    _persistenceCoordinator?.onStateChanged(_state);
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

    if (_engineBridge != null) {
      _engineBridge!.setRepeatMode(nextMode);
      return;
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: nextMode,
    );
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Reorders an item inside [upNextTracks] from [oldIndex] to [newIndex].
  ///
  /// Both [oldIndex] and [newIndex] are zero-based indices into [upNextTracks],
  /// mapped directly to their underlying queue positions so any filtered IDs
  /// cannot shift indices.
  void reorderUpNext(int oldIndex, int newIndex) {
    final List<({int queueIndex, Track track})> entries =
        _resolvedUpNextEntries();

    if (oldIndex < 0 ||
        oldIndex >= entries.length ||
        newIndex < 0 ||
        newIndex >= entries.length ||
        oldIndex == newIndex) {
      return;
    }

    final int fromQueueIndex = entries[oldIndex].queueIndex;
    final int toQueueIndex = entries[newIndex].queueIndex;

    if (_engineBridge != null) {
      unawaited(
        _engineBridge!.reorderQueueTracksById(
          entries[oldIndex].track.id,
          entries[newIndex].track.id,
        ),
      );
      return;
    }

    final List<String> updated = List<String>.of(_state.queueTrackIds);
    final String movedId = updated.removeAt(fromQueueIndex);
    updated.insert(toQueueIndex, movedId);

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: List<String>.unmodifiable(updated),
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
  }

  /// Removes the track at [upNextIndex] from [upNextTracks] without deleting
  /// it from the library, returning `true` when the removal succeeded.
  Future<bool> removeUpNextAt(int upNextIndex) async {
    final List<({int queueIndex, Track track})> entries =
        _resolvedUpNextEntries();

    if (upNextIndex < 0 || upNextIndex >= entries.length) {
      return false;
    }

    final ({int queueIndex, Track track}) entry = entries[upNextIndex];

    if (_engineBridge != null) {
      return _engineBridge!.removeQueueTrackById(entry.track.id);
    }

    final List<String> updated = List<String>.of(_state.queueTrackIds);
    updated.removeAt(entry.queueIndex);

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: List<String>.unmodifiable(updated),
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _persistenceCoordinator?.onStateChanged(_state);
    notifyListeners();
    return true;
  }

  /// Removes all tracks scheduled after [currentTrack] from the active queue.
  void clearUpNext() {
    final int currentIndex = currentQueueIndex;
    if (currentIndex < 0 || currentIndex + 1 >= _state.queueTrackIds.length) {
      return;
    }

    if (_engineBridge != null) {
      _engineBridge!.clearUpNext(
        currentQueueIndex: currentIndex,
        queueLength: _state.queueTrackIds.length,
      );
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
    _persistenceCoordinator?.onStateChanged(_state);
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

  /// Restores the last persisted playback snapshot on app cold start when
  /// [playbackStateRepository] is wired, silently dropping any tracks that were
  /// externally deleted from `Music/Melodica/`.
  ///
  /// Returns `true` when a non-empty queue was restored.
  Future<bool> restorePersistedPlaybackState() async {
    final PlaybackStatePersistenceCoordinator? coordinator =
        _persistenceCoordinator;

    if (coordinator == null) {
      return false;
    }

    return coordinator.restore(
      currentState: _state,
      resolveTracks: _resolveTracksForRestore,
      applyRestored: _applyRestoredPlan,
    );
  }

  /// Immediately persists the current playback state to SQLite, bypassing the
  /// periodic position save throttle (e.g. on app lifecycle pause).
  Future<void> persistPlaybackStateNow() {
    final PlaybackStatePersistenceCoordinator? coordinator =
        _persistenceCoordinator;

    if (coordinator == null) {
      return Future<void>.value();
    }

    return coordinator.persistNow(_state);
  }

  /// Waits for all queued playback-state and play-history SQLite writes to
  /// finish.
  Future<void> flushPendingWrites() async {
    await _persistenceCoordinator?.flush();
    await _historyWriteChain;
  }

  @override
  void dispose() {
    _persistenceCoordinator?.dispose();
    _engineBridge?.dispose();
    super.dispose();
  }

  /// Attaches [PlaybackEngineBridge] when an [AudioSessionController] is wired.
  void _initEngineBridge() {
    final AudioSessionController? session = _audioSessionController;

    if (session == null) {
      return;
    }

    _engineBridge = PlaybackEngineBridge(
      session: session,
      onStateChanged: (PlaybackQueueState incoming) {
        _state = incoming;
        _persistenceCoordinator?.onStateChanged(incoming);
        notifyListeners();
      },
      onPositionChanged: (Duration position) {
        if (_state.position == position) {
          return;
        }

        _state = PlaybackQueueState(
          currentTrackId: _state.currentTrackId,
          queueTrackIds: _state.queueTrackIds,
          position: position,
          isPlaying: _state.isPlaying,
          isShuffleEnabled: _state.isShuffleEnabled,
          repeatMode: _state.repeatMode,
        );
        _persistenceCoordinator?.onPositionChanged(_state);
        notifyListeners();
      },
      onTrackPlaybackStarted: _recordTrackPlayback,
    );
  }

  /// Resolves persisted [trackIds] authoritatively from [_trackRepository] when
  /// configured so a partial in-memory track list never destructively prunes
  /// persisted queue entries.
  ///
  /// The `_trackRepository == null` fallback resolves against [_tracks] and is
  /// intended only for in-memory Phase 1 / unit tests constructed without a
  /// SQLite repository.
  Future<List<Track>> _resolveTracksForRestore(List<String> trackIds) async {
    final TrackRepository? repository = _trackRepository;

    if (repository == null) {
      return _tracksForIds(trackIds);
    }

    final List<Track> fetched = await repository.getTracksByIds(trackIds);

    if (fetched.isNotEmpty) {
      final Set<String> existingIds = _tracks
          .map((Track track) => track.id)
          .toSet();

      for (final Track track in fetched) {
        if (existingIds.add(track.id)) {
          _tracks.add(track);
        }
      }
    }

    return fetched;
  }

  /// Prunes [missingIds] from the live engine queue while keeping any
  /// [retainedActiveId] present in [_tracks] until the engine acknowledges so
  /// [currentTrack] does not flicker to `null` mid-flight.
  Future<void> _pruneEngineQueue(
    List<String> missingIds, {
    String? retainedActiveId,
  }) async {
    _pendingRemovalIds.addAll(missingIds);
    final bool pruned;

    try {
      pruned = await _engineBridge!.removeQueueTracksByIds(missingIds);
    } finally {
      _pendingRemovalIds.removeAll(missingIds);
    }

    if (pruned && retainedActiveId != null) {
      _tracks.removeWhere((Track track) => track.id == retainedActiveId);
      notifyListeners();
    }
  }

  /// Applies [plan] to the live [_audioSessionController] or in-memory state
  /// without auto-playing, preserving exact persisted queue order under
  /// shuffle.
  Future<void> _applyRestoredPlan(RestoredPlaybackPlan plan) async {
    final AudioSessionController? session = _audioSessionController;

    if (session != null) {
      await session.loadQueue(
        plan.queue,
        initialIndex: plan.initialIndex,
        initialPosition: plan.initialPosition,
        autoPlay: false,
        preserveShuffleOrder: plan.isShuffleEnabled,
      );
      await session.setRepeatMode(plan.repeatMode);
      await session.setShuffleEnabled(plan.isShuffleEnabled, reshuffle: false);
      return;
    }

    _state = PlaybackQueueState(
      currentTrackId: plan.queue[plan.initialIndex].id,
      queueTrackIds: plan.queue
          .map((Track track) => track.id)
          .toList(growable: false),
      position: plan.initialPosition,
      isPlaying: false,
      isShuffleEnabled: plan.isShuffleEnabled,
      repeatMode: plan.repeatMode,
    );
    notifyListeners();
  }

  /// Resolves all upcoming `(queueIndex, Track)` entries strictly after
  /// [currentQueueIndex] so UI list indices map directly to underlying queue
  /// positions.
  List<({int queueIndex, Track track})> _resolvedUpNextEntries() {
    final int currentIndex = currentQueueIndex;

    if (currentIndex < 0 || currentIndex + 1 >= _state.queueTrackIds.length) {
      return const <({int queueIndex, Track track})>[];
    }

    final List<({int queueIndex, Track track})> entries =
        <({int queueIndex, Track track})>[];

    for (int i = currentIndex + 1; i < _state.queueTrackIds.length; i++) {
      final Track? track = _findTrackById(_state.queueTrackIds[i]);

      if (track != null) {
        entries.add((queueIndex: i, track: track));
      }
    }

    return entries;
  }

  /// Resolves [trackIds] into [Track] objects, ensuring [fallback] is included
  /// when present.
  List<Track> _tracksForIds(List<String> trackIds, {Track? fallback}) {
    final List<Track> resolved = <Track>[];

    for (final String id in trackIds) {
      final Track? found = _findTrackById(id);

      if (found != null) {
        resolved.add(found);
      } else if (fallback != null && fallback.id == id) {
        resolved.add(fallback);
      }
    }

    return resolved;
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
