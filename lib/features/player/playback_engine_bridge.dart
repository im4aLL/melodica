import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../core/models/playback_state.dart';
import '../../core/models/track.dart';
import '../../core/platform/audio_engine/audio_engine_models.dart';
import '../../core/platform/audio_engine/audio_session_controller.dart';

/// Coordinates command forwarding and live state/position streaming between
/// Melodica's UI playback controller and an [AudioSessionController].
///
/// Treats the underlying [AudioSessionController] as the single source of truth
/// for transport and queue state so UI controls never diverge from native audio
/// output.
class PlaybackEngineBridge {
  /// Creates a [PlaybackEngineBridge] and attaches live stream listeners.
  PlaybackEngineBridge({
    required this.session,
    required this._onStateChanged,
    required this._onPositionChanged,
    required this._onTrackPlaybackStarted,
  }) {
    _stateSub = session.stateStream.listen(_handleStateEvent);
    _positionSub = session.positionStream.listen(_onPositionChanged);
    _failureSub = session.playbackFailureStream.listen(_emitFailure);
  }

  /// Live audio session controller backing playback.
  final AudioSessionController session;

  final void Function(PlaybackQueueState state) _onStateChanged;
  final void Function(Duration position) _onPositionChanged;
  final void Function(String trackId) _onTrackPlaybackStarted;

  final StreamController<AudioPlaybackFailure> _failureController =
      StreamController<AudioPlaybackFailure>.broadcast(sync: true);

  StreamSubscription<PlaybackQueueState>? _stateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<AudioPlaybackFailure>? _failureSub;
  Future<void>? _activeMutation;
  String? _lastRecordedTrackId;
  bool _isDisposed = false;

  /// Stream of recoverable playback and command failures from [session].
  Stream<AudioPlaybackFailure> get playbackFailureStream =>
      _failureController.stream;

  /// Toggles play/pause on the engine, or loads [fallbackTracks] when idle.
  void togglePlayPause({
    required PlaybackQueueState currentState,
    required List<Track> fallbackTracks,
  }) {
    if (currentState.currentTrackId == null) {
      if (fallbackTracks.isNotEmpty) {
        playTrack(
          fallbackTracks.first,
          queue: fallbackTracks,
          currentState: currentState,
          resolveTracks: (_) => fallbackTracks,
        );
      }

      return;
    }

    _guard(
      () => currentState.isPlaying ? session.pause() : session.play(),
      trackId: currentState.currentTrackId ?? '',
    );
  }

  /// Pauses playback when the engine is currently playing.
  void pausePlayback({required PlaybackQueueState currentState}) {
    if (!currentState.isPlaying) {
      return;
    }

    _guard(session.pause, trackId: currentState.currentTrackId ?? '');
  }

  /// Stops playback and clears the active engine queue.
  void stopPlayback() {
    _lastRecordedTrackId = null;
    _guard(session.stop);
  }

  /// Advances to the next track in the engine queue.
  void nextTrack({
    required PlaybackQueueState currentState,
    required List<Track> fallbackTracks,
  }) {
    if (currentState.queueTrackIds.isEmpty && fallbackTracks.isNotEmpty) {
      playTrack(
        fallbackTracks.first,
        queue: fallbackTracks,
        currentState: currentState,
        resolveTracks: (_) => fallbackTracks,
      );
      return;
    }

    _guard(session.skipToNext, trackId: currentState.currentTrackId ?? '');
  }

  /// Restarts the active track (> 3s) or steps to the previous track.
  void previousTrack({
    required PlaybackQueueState currentState,
    required List<Track> fallbackTracks,
  }) {
    if (currentState.queueTrackIds.isEmpty && fallbackTracks.isNotEmpty) {
      playTrack(
        fallbackTracks.last,
        queue: fallbackTracks,
        currentState: currentState,
        resolveTracks: (_) => fallbackTracks,
      );
      return;
    }

    _guard(session.skipToPrevious, trackId: currentState.currentTrackId ?? '');
  }

  /// Loads [track] (and optional contextual [queue]) into the engine, or jumps
  /// directly when [track] is already in the active queue.
  void playTrack(
    Track track, {
    required PlaybackQueueState currentState,
    required List<Track> Function(List<String> ids) resolveTracks,
    List<Track>? queue,
  }) {
    if (queue != null) {
      final int initialIndex = queue.indexWhere(
        (Track item) => item.id == track.id,
      );
      _guard(
        () => session.loadQueue(
          queue,
          initialIndex: initialIndex < 0 ? 0 : initialIndex,
          autoPlay: true,
        ),
        trackId: track.id,
      );
      return;
    }

    final int existingIndex = currentState.queueTrackIds.indexOf(track.id);

    if (existingIndex >= 0) {
      _guard(() => session.skipToQueueIndex(existingIndex), trackId: track.id);
      return;
    }

    final List<Track> resolved = resolveTracks(<String>[
      track.id,
      ...currentState.queueTrackIds,
    ]);
    _guard(
      () => session.loadQueue(
        resolved.isEmpty ? <Track>[track] : resolved,
        initialIndex: 0,
        autoPlay: true,
      ),
      trackId: track.id,
    );
  }

  /// Loads [tracks] into the engine starting at a randomly selected track and
  /// enables engine-owned shuffle order so UI queue order and engine playback
  /// order stay identical.
  void playShuffled(List<Track> tracks, {math.Random? random}) {
    if (tracks.isEmpty) {
      return;
    }

    final int initialIndex = (random ?? math.Random()).nextInt(tracks.length);
    _guard(() => _startEngineShuffled(tracks, initialIndex: initialIndex));
  }

  /// Inserts [track] immediately after the currently playing track.
  void playNext(Track track) {
    _guard(() => session.playNext(track), trackId: track.id);
  }

  /// Appends [track] to the end of the active queue.
  void addToQueue(Track track) {
    _guard(() => session.addToQueue(track), trackId: track.id);
  }

  /// Seeks within the active track to [position].
  void seekTo(Duration position) {
    _guard(() => session.seekTo(position));
  }

  /// Toggles shuffle mode on the engine.
  void setShuffleEnabled(bool enabled) {
    _guard(() => session.setShuffleEnabled(enabled));
  }

  /// Updates repeat mode on the engine.
  void setRepeatMode(PlaybackRepeatMode repeatMode) {
    _guard(() => session.setRepeatMode(repeatMode));
  }

  /// Reorders an item in the active queue without interrupting playback.
  Future<bool> reorderQueueItem(int oldIndex, int newIndex) {
    return _enqueueMutation(
      () => _runGuarded(() => session.reorderQueueItem(oldIndex, newIndex)),
    );
  }

  /// Reorders [movedTrackId] to the live queue position of [targetTrackId],
  /// resolving both indices from [AudioSessionController.currentState] inside
  /// the serialized mutation chain so overlapping edits stay coherent.
  Future<bool> reorderQueueTracksById(
    String movedTrackId,
    String targetTrackId,
  ) {
    return _enqueueMutation(() async {
      final List<String> liveIds = session.currentState.queueTrackIds;
      final int oldIndex = liveIds.indexOf(movedTrackId);
      final int newIndex = liveIds.indexOf(targetTrackId);

      if (oldIndex < 0 || newIndex < 0 || oldIndex == newIndex) {
        return false;
      }

      return _runGuarded(
        () => session.reorderQueueItem(oldIndex, newIndex),
        trackId: movedTrackId,
      );
    });
  }

  /// Removes a single queued item at [queueIndex] and returns `true` when the
  /// engine command succeeds.
  Future<bool> removeQueueItemAt(int queueIndex) {
    return _enqueueMutation(
      () => _runGuarded(() => session.removeQueueItemAt(queueIndex)),
    );
  }

  /// Removes [trackId] from the active queue by resolving its fresh index from
  /// [AudioSessionController.currentState] inside the serialized mutation
  /// chain, returning `true` when the engine removal succeeds.
  Future<bool> removeQueueTrackById(String trackId) {
    return _enqueueMutation(() async {
      final int liveIndex = session.currentState.queueTrackIds.indexOf(trackId);

      if (liveIndex < 0) {
        return false;
      }

      return _runGuarded(
        () => session.removeQueueItemAt(liveIndex),
        trackId: trackId,
      );
    });
  }

  /// Removes every track ID in [trackIds] from the active queue by resolving
  /// fresh descending indices from [AudioSessionController.currentState]
  /// inside the serialized mutation chain.
  Future<bool> removeQueueTracksByIds(Iterable<String> trackIds) {
    final Set<String> targetIds = trackIds.toSet();

    if (targetIds.isEmpty) {
      return Future<bool>.value(true);
    }

    return _enqueueMutation(() async {
      final List<String> liveIds = session.currentState.queueTrackIds;
      final List<int> descending = <int>[];

      for (int i = liveIds.length - 1; i >= 0; i--) {
        if (targetIds.contains(liveIds[i])) {
          descending.add(i);
        }
      }

      if (descending.isEmpty) {
        return true;
      }

      return _runGuarded(() => _removeIndicesDescending(descending));
    });
  }

  /// Removes multiple queued items at [indices] in descending order so earlier
  /// indices remain valid during sequential removal.
  Future<bool> removeQueueIndices(List<int> indices) {
    if (indices.isEmpty) {
      return Future<bool>.value(true);
    }

    final List<int> descending = List<int>.of(indices)
      ..sort((int a, int b) => b.compareTo(a));
    return _enqueueMutation(
      () => _runGuarded(() => _removeIndicesDescending(descending)),
    );
  }

  /// Removes all queued items strictly after [currentQueueIndex].
  Future<bool> clearUpNext({
    required int currentQueueIndex,
    required int queueLength,
  }) {
    if (currentQueueIndex < 0 || currentQueueIndex + 1 >= queueLength) {
      return Future<bool>.value(false);
    }

    return _enqueueMutation(
      () => _runGuarded(
        () => _removeRangeFromEnd(currentQueueIndex + 1, queueLength),
      ),
    );
  }

  /// Cancels stream subscriptions and closes failure streams owned by this
  /// bridge.
  void dispose() {
    _isDisposed = true;
    unawaited(_stateSub?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_failureSub?.cancel());
    unawaited(_failureController.close());
  }

  /// Serializes queue mutations so each operation observes the live queue state
  /// produced by prior mutations, starting immediately when no prior mutation
  /// is in flight.
  Future<bool> _enqueueMutation(Future<bool> Function() action) {
    final Future<void>? prior = _activeMutation;
    final Completer<bool> completer = Completer<bool>();

    late final Future<void> current;

    if (prior == null) {
      current = _runMutation(action, completer);
    } else {
      current = prior.then((_) => _runMutation(action, completer));
    }

    _activeMutation = current;
    unawaited(
      current.whenComplete(() {
        if (identical(_activeMutation, current)) {
          _activeMutation = null;
        }
      }),
    );

    return completer.future;
  }

  /// Executes [action] and completes [completer] with its boolean result.
  Future<void> _runMutation(
    Future<bool> Function() action,
    Completer<bool> completer,
  ) async {
    if (_isDisposed) {
      completer.complete(false);
      return;
    }

    final bool succeeded = await action();
    completer.complete(succeeded);
  }

  /// Executes an async engine command and forwards thrown errors to
  /// [playbackFailureStream] instead of leaving unhandled async zone errors.
  void _guard(Future<void> Function() action, {String trackId = ''}) {
    unawaited(_runGuarded(action, trackId: trackId));
  }

  /// Awaits an async engine command, returning `true` on success or logging
  /// details, emitting a concise user-facing [AudioPlaybackFailure], and
  /// returning `false` on error.
  Future<bool> _runGuarded(
    Future<void> Function() action, {
    String trackId = '',
  }) async {
    try {
      await action();
      return true;
    } catch (error, stackTrace) {
      debugPrint('PlaybackEngineBridge command failed ($trackId): $error');
      debugPrintStack(stackTrace: stackTrace);
      _emitFailure(
        AudioPlaybackFailure(
          trackId: trackId,
          message: 'Unable to update playback. Please try again.',
        ),
      );
      return false;
    }
  }

  /// Emits [failure] onto [_failureController] while the bridge is active.
  void _emitFailure(AudioPlaybackFailure failure) {
    if (!_isDisposed && !_failureController.isClosed) {
      _failureController.add(failure);
    }
  }

  /// Relays engine state snapshots and records playback counts on track change.
  void _handleStateEvent(PlaybackQueueState incoming) {
    final String? trackId = incoming.currentTrackId;

    if (trackId == null) {
      _lastRecordedTrackId = null;
    } else if (trackId != _lastRecordedTrackId && incoming.isPlaying) {
      _lastRecordedTrackId = trackId;
      _onTrackPlaybackStarted(trackId);
    }

    _onStateChanged(incoming);
  }

  /// Loads [tracks] at [initialIndex], enables engine shuffle, and starts from
  /// effective index 0 (which `just_audio` anchors to [initialIndex]).
  Future<void> _startEngineShuffled(
    List<Track> tracks, {
    required int initialIndex,
  }) async {
    await session.loadQueue(
      tracks,
      initialIndex: initialIndex,
      autoPlay: false,
    );
    await session.setShuffleEnabled(true);
    await session.skipToQueueIndex(0);
  }

  /// Removes queue items from the tail down to [startIndex].
  Future<void> _removeRangeFromEnd(int startIndex, int previousLength) async {
    for (int i = previousLength - 1; i >= startIndex; i--) {
      await session.removeQueueItemAt(i);
    }
  }

  /// Removes queue items at each index in [descendingIndices].
  Future<void> _removeIndicesDescending(List<int> descendingIndices) async {
    for (final int index in descendingIndices) {
      await session.removeQueueItemAt(index);
    }
  }
}
