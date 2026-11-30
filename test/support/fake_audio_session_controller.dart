import 'dart:async';
import 'dart:math' as math;

import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/audio_session_controller.dart';

/// Deterministic in-memory [AudioSessionController] for playback wiring tests.
///
/// The fake owns an engine-authoritative queue in playlist order, an active
/// playlist index, an optional effective (shuffle) index order, a position, and
/// repeat mode. Every command mutates that state and emits a fresh
/// [PlaybackQueueState], so the playback controller and engine bridge always
/// observe native-side truth exactly like a real audio session.
///
/// Streams are synchronous broadcasts, which keeps assertions immediately after
/// each command deterministic. Set [commandGate] to hold every mutating command
/// open and observe the intermediate controller state while an engine round
/// trip is still pending.
class FakeAudioSessionController implements AudioSessionController {
  /// Creates an idle fake session with empty queue state.
  ///
  /// [shuffleRandom] drives deterministic reshuffling; it defaults to a fixed
  /// seed so shuffle orders are reproducible across runs.
  FakeAudioSessionController({math.Random? shuffleRandom})
    : _shuffleRandom = shuffleRandom ?? math.Random(20260101);

  final math.Random _shuffleRandom;

  final StreamController<PlaybackQueueState> _stateController =
      StreamController<PlaybackQueueState>.broadcast(sync: true);
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast(sync: true);
  final StreamController<AudioPlaybackFailure> _failureController =
      StreamController<AudioPlaybackFailure>.broadcast(sync: true);

  /// Ordered log of every command received from the playback layer.
  final List<String> calls = <String>[];

  /// When non-null, every mutating command awaits this gate before mutating
  /// engine state or emitting. Commands still log their call first.
  Completer<void>? commandGate;

  /// Completes when [removeQueueItemAt] has logged its call and is about to
  /// await [commandGate], letting tests observe the pending removal window
  /// without polling.
  Completer<void>? removeQueueItemAtStarted;

  /// Tracks currently loaded in the simulated engine queue in playlist order.
  List<Track> queue = <Track>[];

  /// Active playlist index inside [queue], or `-1` when the queue is empty.
  int currentIndex = -1;

  /// Current playback position reported by the simulated engine.
  Duration position = Duration.zero;

  /// Whether the simulated engine is actively playing.
  bool isPlaying = false;

  /// Whether the simulated engine reports shuffle as enabled.
  bool isShuffleEnabled = false;

  /// Repeat mode reported by the simulated engine.
  PlaybackRepeatMode repeatMode = PlaybackRepeatMode.off;

  /// Effective (shuffle) order as playlist indices, or `null` when the engine
  /// has no explicit shuffle order.
  List<int>? effectiveIndices;

  /// Number of [loadQueue] invocations.
  int loadQueueCount = 0;

  /// Initial index from the most recent [loadQueue] call.
  int? lastLoadInitialIndex;

  /// Initial position from the most recent [loadQueue] call.
  Duration? lastLoadInitialPosition;

  /// `autoPlay` flag from the most recent [loadQueue] call.
  bool? lastLoadAutoPlay;

  /// When non-null, [play] throws this error instead of reporting playback.
  Object? playError;

  /// When non-null, [removeQueueItemAt] throws this error after logging the
  /// call and passing [commandGate], before mutating state or emitting.
  Object? removeQueueItemAtError;

  /// Track currently resolved at [currentIndex], or `null` when idle.
  Track? get activeTrack {
    if (currentIndex < 0 || currentIndex >= queue.length) {
      return null;
    }

    return queue[currentIndex];
  }

  /// Queue track IDs in effective playback order.
  ///
  /// Returns the shuffle order when shuffle is enabled and a valid effective
  /// order exists, otherwise the playlist order, matching
  /// `AudioServiceStateMapper.toQueueState`.
  List<String> get queueTrackIds {
    return _effectiveOrder()
        .map((int index) => queue[index].id)
        .toList(growable: false);
  }

  bool _isDisposed = false;

  @override
  PlaybackQueueState get currentState => _snapshot();

  @override
  Stream<PlaybackQueueState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<AudioPlaybackFailure> get playbackFailureStream =>
      _failureController.stream;

  /// Emits [state] directly as if the native engine produced an external update
  /// (headset button, gapless advance, or lock-screen action).
  ///
  /// Reconciles [currentIndex] from `state.currentTrackId` when that ID is
  /// present in the loaded queue.
  void emitState(PlaybackQueueState state) {
    final String? trackId = state.currentTrackId;

    if (trackId != null) {
      final int resolvedIndex = queue.indexWhere(
        (Track track) => track.id == trackId,
      );

      if (resolvedIndex >= 0) {
        currentIndex = resolvedIndex;
      }
    }

    position = state.position;
    isPlaying = state.isPlaying;
    isShuffleEnabled = state.isShuffleEnabled;
    repeatMode = state.repeatMode;

    if (!_isDisposed) {
      _stateController.add(state);
    }
  }

  /// Emits a live position update without changing the transport state.
  void emitPosition(Duration value) {
    position = value;

    if (!_isDisposed) {
      _positionController.add(value);
    }
  }

  /// Emits a recoverable playback failure from the simulated engine.
  void emitFailure(AudioPlaybackFailure failure) {
    if (!_isDisposed) {
      _failureController.add(failure);
    }
  }

  @override
  Future<void> initialize({MediaBrowseCatalogDelegate? browseDelegate}) async {
    calls.add('initialize');
  }

  @override
  Future<void> loadQueue(
    List<Track> queue, {
    int initialIndex = 0,
    Duration initialPosition = Duration.zero,
    bool autoPlay = true,
    bool preserveShuffleOrder = false,
  }) async {
    calls.add(
      'loadQueue:${queue.map((Track track) => track.id).join(',')}:'
      '$initialIndex:$autoPlay',
    );
    loadQueueCount++;
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    lastLoadInitialIndex = initialIndex;
    lastLoadInitialPosition = initialPosition;
    lastLoadAutoPlay = autoPlay;

    this.queue = List<Track>.of(queue);
    currentIndex = queue.isEmpty ? -1 : initialIndex.clamp(0, queue.length - 1);
    position = initialPosition.isNegative ? Duration.zero : initialPosition;
    isPlaying = autoPlay && currentIndex >= 0;
    effectiveIndices = preserveShuffleOrder
        ? List<int>.generate(queue.length, (int index) => index)
        : null;
    _emitState();
  }

  @override
  Future<void> play() async {
    calls.add('play');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    final Object? error = playError;

    if (error != null) {
      throw error;
    }

    if (queue.isEmpty || currentIndex < 0) {
      _emitState();
      return;
    }

    isPlaying = true;
    _emitState();
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }
    isPlaying = false;
    _emitState();
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }
    queue = <Track>[];
    currentIndex = -1;
    position = Duration.zero;
    isPlaying = false;
    effectiveIndices = null;
    _emitState();
  }

  @override
  Future<void> seekTo(Duration position) async {
    calls.add('seekTo:${position.inMilliseconds}');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }
    this.position = position.isNegative ? Duration.zero : position;
    _emitState();
    _emitPosition();
  }

  @override
  Future<void> skipToNext() async {
    calls.add('skipToNext');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    if (queue.isEmpty) {
      _emitState();
      return;
    }

    final List<int> order = _effectiveOrder();
    final int positionInOrder = order.indexOf(currentIndex);

    if (positionInOrder < 0) {
      currentIndex = order.first;
    } else if (positionInOrder + 1 < order.length) {
      currentIndex = order[positionInOrder + 1];
    } else if (repeatMode == PlaybackRepeatMode.all) {
      currentIndex = order.first;
    } else {
      return;
    }

    position = Duration.zero;
    isPlaying = true;
    _emitState();
  }

  @override
  Future<void> skipToPrevious() async {
    calls.add('skipToPrevious');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    if (queue.isEmpty) {
      _emitState();
      return;
    }

    if (position > const Duration(seconds: 3)) {
      position = Duration.zero;
      _emitState();
      return;
    }

    final List<int> order = _effectiveOrder();
    final int positionInOrder = order.indexOf(currentIndex);

    if (positionInOrder > 0) {
      currentIndex = order[positionInOrder - 1];
    } else if (repeatMode == PlaybackRepeatMode.all) {
      currentIndex = order.last;
    } else {
      position = Duration.zero;
      _emitState();
      return;
    }

    position = Duration.zero;
    isPlaying = true;
    _emitState();
  }

  @override
  Future<void> skipToQueueIndex(int index) async {
    calls.add('skipToQueueIndex:$index');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    final List<int> order = _effectiveOrder();

    if (index < 0 || index >= order.length) {
      return;
    }

    currentIndex = order[index];
    position = Duration.zero;
    isPlaying = true;
    _emitState();
  }

  @override
  Future<void> setShuffleEnabled(bool enabled, {bool reshuffle = true}) async {
    calls.add('setShuffleEnabled:$enabled');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    isShuffleEnabled = enabled;

    if (!enabled) {
      effectiveIndices = null;
      _emitState();
      return;
    }

    if (reshuffle) {
      final int length = queue.length;

      if (length == 0) {
        effectiveIndices = <int>[];
      } else {
        final int anchor = currentIndex >= 0 && currentIndex < length
            ? currentIndex
            : 0;
        final List<int> remaining = <int>[
          for (int i = 0; i < length; i++)
            if (i != anchor) i,
        ];
        remaining.shuffle(_shuffleRandom);
        effectiveIndices = <int>[anchor, ...remaining];
      }
    } else {
      effectiveIndices =
          _validEffectiveOrder() ??
          List<int>.generate(queue.length, (int index) => index);
    }

    _emitState();
  }

  @override
  Future<void> setRepeatMode(PlaybackRepeatMode repeatMode) async {
    calls.add('setRepeatMode:${repeatMode.name}');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }
    this.repeatMode = repeatMode;
    _emitState();
  }

  @override
  Future<void> playNext(Track track) async {
    calls.add('playNext:${track.id}');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    final Track? active = activeTrack;

    if (active != null && active.id == track.id) {
      return;
    }

    if (queue.isEmpty) {
      queue = <Track>[track];
      currentIndex = 0;
      position = Duration.zero;
      isPlaying = true;
      effectiveIndices = isShuffleEnabled ? <int>[0] : null;
      _emitState();
      return;
    }

    final String? activeId = active?.id;
    List<int>? order = _effectiveOrderForMutation();
    int activeSourceIndex = activeId == null
        ? -1
        : queue.indexWhere((Track item) => item.id == activeId);
    final int existingIndex = queue.indexWhere(
      (Track item) => item.id == track.id,
    );

    if (existingIndex >= 0) {
      queue.removeAt(existingIndex);

      if (order != null) {
        order = order
            .where((int value) => value != existingIndex)
            .map((int value) => value > existingIndex ? value - 1 : value)
            .toList();
      }

      if (activeSourceIndex > existingIndex) {
        activeSourceIndex -= 1;
      }
    }

    final int insertIndex = activeSourceIndex < 0 ? 0 : activeSourceIndex + 1;
    queue.insert(insertIndex, track);

    if (order != null) {
      final List<int> remapped = order
          .map((int value) => value >= insertIndex ? value + 1 : value)
          .toList();
      final int insertPosition = activeSourceIndex < 0
          ? 0
          : remapped.indexOf(activeSourceIndex) + 1;
      remapped.insert(
        insertPosition.clamp(0, remapped.length),
        insertIndex,
      );
      effectiveIndices = remapped;
    }

    currentIndex = activeSourceIndex < 0 ? 0 : activeSourceIndex;
    _emitState();
  }

  @override
  Future<void> addToQueue(Track track) async {
    calls.add('addToQueue:${track.id}');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    if (queue.isEmpty) {
      queue = <Track>[track];
      currentIndex = 0;
      position = Duration.zero;
      isPlaying = true;
      effectiveIndices = isShuffleEnabled ? <int>[0] : null;
      _emitState();
      return;
    }

    if (queue.any((Track item) => item.id == track.id)) {
      return;
    }

    final List<int>? order = _effectiveOrderForMutation();
    final int newIndex = queue.length;
    queue.add(track);

    if (order != null) {
      order.add(newIndex);
      effectiveIndices = order;
    }

    _emitState();
  }

  @override
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {
    calls.add('reorderQueueItem:$oldIndex:$newIndex');
    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    if (!isShuffleEnabled) {
      if (oldIndex < 0 ||
          oldIndex >= queue.length ||
          newIndex < 0 ||
          newIndex >= queue.length ||
          oldIndex == newIndex) {
        return;
      }

      final String? activeId = activeTrack?.id;
      final Track moved = queue.removeAt(oldIndex);
      queue.insert(newIndex, moved);
      effectiveIndices = null;

      if (activeId != null) {
        currentIndex = queue.indexWhere((Track item) => item.id == activeId);
      }

      _emitState();
      return;
    }

    final List<int> order = _effectiveOrderForMutation()!;

    if (oldIndex < 0 ||
        oldIndex >= order.length ||
        newIndex < 0 ||
        newIndex >= order.length ||
        oldIndex == newIndex) {
      return;
    }

    final int moved = order.removeAt(oldIndex);
    order.insert(newIndex, moved);
    effectiveIndices = order;
    _emitState();
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    calls.add('removeQueueItemAt:$index');
    final Completer<void>? started = removeQueueItemAtStarted;

    if (started != null && !started.isCompleted) {
      started.complete();
    }

    final Future<void>? gate = _commandGateFuture();

    if (gate != null) {
      await gate;
    }

    final Object? error = removeQueueItemAtError;

    if (error != null) {
      throw error;
    }

    final List<int> order = _effectiveOrder();

    if (index < 0 || index >= order.length) {
      return;
    }

    final int sourceIndex = order[index];
    final bool wasActive = sourceIndex == currentIndex;
    final bool wasPlaying = isPlaying;
    final int? rawNextSourceIndex = wasActive && order.length > 1
        ? order[index + 1 < order.length ? index + 1 : 0]
        : null;

    queue.removeAt(sourceIndex);

    List<int>? updatedOrder;

    if (effectiveIndices != null) {
      updatedOrder = <int>[
        for (final int value in effectiveIndices!)
          if (value != sourceIndex) value > sourceIndex ? value - 1 : value,
      ];
    }

    if (queue.isEmpty) {
      currentIndex = -1;
      position = Duration.zero;
      isPlaying = false;
      effectiveIndices = isShuffleEnabled ? <int>[] : null;
      _emitState();
      return;
    }

    if (sourceIndex < currentIndex) {
      currentIndex -= 1;
    }

    if (wasActive) {
      if (rawNextSourceIndex != null) {
        final int nextSourceIndex = rawNextSourceIndex > sourceIndex
            ? rawNextSourceIndex - 1
            : rawNextSourceIndex;
        currentIndex = nextSourceIndex.clamp(0, queue.length - 1);
      } else if (currentIndex >= queue.length) {
        currentIndex = queue.length - 1;
      }

      position = Duration.zero;
      isPlaying = wasPlaying;
    }

    if (isShuffleEnabled) {
      effectiveIndices =
          updatedOrder ?? List<int>.generate(queue.length, (int i) => i);
    } else {
      effectiveIndices = null;
    }

    _emitState();
  }

  @override
  Future<void> notifyBrowseChildrenChanged(String parentNodeId) async {
    calls.add('notifyBrowseChildrenChanged:$parentNodeId');
  }

  @override
  Future<void> dispose() async {
    _isDisposed = true;
    await _stateController.close();
    await _positionController.close();
    await _failureController.close();
  }

  /// Returns the test-held mutation gate future, or `null` when no gate is
  /// installed so commands keep their synchronous emissions.
  Future<void>? _commandGateFuture() => commandGate?.future;

  /// Builds the current immutable engine snapshot in effective play order.
  PlaybackQueueState _snapshot() {
    return PlaybackQueueState(
      currentTrackId: activeTrack?.id,
      queueTrackIds: queueTrackIds,
      position: position,
      isPlaying: isPlaying,
      isShuffleEnabled: isShuffleEnabled,
      repeatMode: repeatMode,
    );
  }

  /// Returns the valid effective order when shuffle is enabled, otherwise the
  /// playlist identity order.
  List<int> _effectiveOrder() {
    return _validEffectiveOrder() ??
        List<int>.generate(queue.length, (int index) => index);
  }

  /// Returns the explicit shuffle order when it is a valid permutation of the
  /// current queue, otherwise `null`.
  List<int>? _validEffectiveOrder() {
    final List<int>? indices = effectiveIndices;

    if (!isShuffleEnabled ||
        indices == null ||
        indices.length != queue.length) {
      return null;
    }

    final Set<int> seen = <int>{};

    for (final int index in indices) {
      if (index < 0 || index >= queue.length || !seen.add(index)) {
        return null;
      }
    }

    return List<int>.of(indices);
  }

  /// Returns an effective order suitable for an insert or reorder mutation.
  ///
  /// Returns `null` when shuffle is disabled so callers only maintain playlist
  /// order, otherwise the explicit order or a fresh identity order.
  List<int>? _effectiveOrderForMutation() {
    if (!isShuffleEnabled) {
      return null;
    }

    return _validEffectiveOrder() ??
        List<int>.generate(queue.length, (int index) => index);
  }

  /// Emits the current engine snapshot onto [stateStream].
  void _emitState() {
    if (_isDisposed) {
      return;
    }

    _stateController.add(_snapshot());
  }

  /// Emits the current engine position onto [positionStream].
  void _emitPosition() {
    if (_isDisposed) {
      return;
    }

    _positionController.add(position);
  }
}
