import 'dart:async';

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

  /// Loads [tracks] into the engine and enables engine-owned shuffle order so
  /// UI queue order and engine playback order stay identical.
  void playShuffled(List<Track> tracks) {
    if (tracks.isEmpty) {
      return;
    }

    _guard(() => _startEngineShuffled(tracks));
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
  void reorderQueueItem(int oldIndex, int newIndex) {
    _guard(() => session.reorderQueueItem(oldIndex, newIndex));
  }

  /// Removes a single queued item at [queueIndex].
  void removeQueueItemAt(int queueIndex) {
    _guard(() => session.removeQueueItemAt(queueIndex));
  }

  /// Removes all queued items strictly after [currentQueueIndex].
  void clearUpNext({required int currentQueueIndex, required int queueLength}) {
    if (currentQueueIndex < 0 || currentQueueIndex + 1 >= queueLength) {
      return;
    }

    _guard(() => _removeRangeFromEnd(currentQueueIndex + 1, queueLength));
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

  /// Executes an async engine command and forwards thrown errors to
  /// [playbackFailureStream] instead of leaving unhandled async zone errors.
  void _guard(Future<void> Function() action, {String trackId = ''}) {
    unawaited(
      Future<void>.sync(action).catchError((Object error) {
        _emitFailure(
          AudioPlaybackFailure(
            trackId: trackId,
            message: 'Playback command failed: $error',
          ),
        );
      }),
    );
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

  /// Loads [tracks], enables engine shuffle, and starts from effective index 0.
  Future<void> _startEngineShuffled(List<Track> tracks) async {
    await session.loadQueue(tracks, initialIndex: 0, autoPlay: false);
    await session.setShuffleEnabled(true);
    await session.skipToQueueIndex(0);
  }

  /// Removes queue items from the tail down to [startIndex].
  Future<void> _removeRangeFromEnd(int startIndex, int previousLength) async {
    for (int i = previousLength - 1; i >= startIndex; i--) {
      await session.removeQueueItemAt(i);
    }
  }
}
