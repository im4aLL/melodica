import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/audio_focus_manager.dart';
import 'package:melodica/core/platform/audio_engine/audio_player_adapter.dart';
import 'package:melodica/core/platform/audio_engine/melodica_audio_handler.dart';

/// Captured arguments from a single [AudioPlayerAdapter.setAudioSources] call.
typedef _SetAudioSourcesCall = ({
  int sourceCount,
  int? initialIndex,
  Duration? initialPosition,
  bool preload,
  ShuffleOrder? shuffleOrder,
});

/// Captured arguments from a single [AudioPlayerAdapter.seek] call.
typedef _SeekCall = ({Duration? position, int? index});

/// Captured arguments from a single [AudioPlayerAdapter.moveAudioSource] call.
typedef _MoveCall = ({int from, int to});

/// In-memory [AudioPlayerAdapter] exposing settable state, ordered call
/// recording, and test-only event emitters.
///
/// Nothing here touches `just_audio`, platform channels, or a real decoder, so
/// handler behavior stays deterministic and independent of wall-clock timing.
class _FakeAudioPlayerAdapter implements AudioPlayerAdapter {
  final StreamController<PlaybackEvent> _playbackEventController =
      StreamController<PlaybackEvent>.broadcast();
  final StreamController<int?> _currentIndexController =
      StreamController<int?>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _shuffleModeController =
      StreamController<bool>.broadcast();
  final StreamController<LoopMode> _loopModeController =
      StreamController<LoopMode>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  /// Ordered log of every transport or mutating call made by the handler.
  final List<String> calls = <String>[];

  /// Captured arguments for every [setAudioSources] invocation.
  final List<_SetAudioSourcesCall> setAudioSourcesCalls =
      <_SetAudioSourcesCall>[];

  /// Captured arguments for every [seek] invocation.
  final List<_SeekCall> seeks = <_SeekCall>[];

  /// Indices passed to [insertAudioSource] in call order.
  final List<int> insertedIndices = <int>[];

  /// Indices passed to [removeAudioSourceAt] in call order.
  final List<int> removedIndices = <int>[];

  /// Source and destination pairs passed to [moveAudioSource] in call order.
  final List<_MoveCall> moves = <_MoveCall>[];

  /// Number of [shuffle] invocations.
  int shuffleCallCount = 0;

  /// When non-null, [setAudioSources] throws this error instead of loading.
  Object? setAudioSourcesError;

  /// When `true`, [removeAudioSourceAt] also reports paused playback so queue
  /// removal resumes exactly like a real player that stops on source removal.
  bool pauseOnRemove = false;

  /// Whether the fake player reports active playback.
  @override
  bool playing = false;

  /// Playback position reported by the fake player.
  @override
  Duration position = Duration.zero;

  /// Buffered position reported by the fake player.
  @override
  Duration bufferedPosition = Duration.zero;

  /// Playback speed reported by the fake player.
  @override
  double speed = 1.0;

  /// Active playlist index reported by the fake player.
  @override
  int? currentIndex;

  /// Processing state reported by the fake player.
  @override
  ProcessingState processingState = ProcessingState.idle;

  /// Loop mode reported by the fake player.
  @override
  LoopMode loopMode = LoopMode.off;

  /// Whether the fake player reports shuffle as enabled.
  @override
  bool shuffleModeEnabled = false;

  /// Effective index order reported by the fake player while shuffled.
  @override
  List<int>? effectiveIndices;

  /// Number of audio sources supplied to the most recent [setAudioSources]
  /// call, used to synthesize an effective order for [shuffle].
  int _sourceCount = 0;

  @override
  Stream<PlaybackEvent> get playbackEventStream =>
      _playbackEventController.stream;

  @override
  Stream<int?> get currentIndexStream => _currentIndexController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<bool> get shuffleModeEnabledStream => _shuffleModeController.stream;

  @override
  Stream<LoopMode> get loopModeStream => _loopModeController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  /// Emits a lifecycle event so the handler re-broadcasts playback state.
  void emitPlaybackEvent() => _playbackEventController.add(PlaybackEvent());

  /// Emits a decode or stream failure so the handler runs its recovery policy.
  void emitPlaybackEventError(Object error) =>
      _playbackEventController.addError(error, StackTrace.current);

  /// Sets the active index and emits it on [currentIndexStream].
  void emitCurrentIndex(int? index) {
    currentIndex = index;
    _currentIndexController.add(index);
  }

  /// Sets the playing flag and emits it on [playingStream].
  void emitPlaying(bool value) {
    playing = value;
    _playingController.add(value);
  }

  /// Sets the shuffle flag and emits it on [shuffleModeEnabledStream].
  void emitShuffleModeEnabled(bool value) {
    shuffleModeEnabled = value;
    _shuffleModeController.add(value);
  }

  /// Sets the loop mode and emits it on [loopModeStream].
  void emitLoopMode(LoopMode mode) {
    loopMode = mode;
    _loopModeController.add(mode);
  }

  /// Emits a live position update on [positionStream].
  void emitPosition(Duration value) {
    position = value;
    _positionController.add(value);
  }

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
    ShuffleOrder? shuffleOrder,
  }) async {
    final _SetAudioSourcesCall call = (
      sourceCount: children.length,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
      preload: preload,
      shuffleOrder: shuffleOrder,
    );

    calls.add('setAudioSources');
    setAudioSourcesCalls.add(call);
    _sourceCount = children.length;

    final Object? error = setAudioSourcesError;

    if (error != null) {
      throw error;
    }

    final ShuffleOrder? order = shuffleOrder;

    if (order != null) {
      // Mirrors `AudioPlayer.setAudioSources(preload: true)` in just_audio
      // 0.10.6, which initializes the playlist shuffle order and then
      // unconditionally shuffles it inside `AudioPlayer._load`.
      order.clear();
      order.insert(0, children.length);
      order.shuffle(initialIndex: initialIndex ?? 0);
      effectiveIndices = List<int>.of(order.indices);
    }

    currentIndex = children.isEmpty ? null : (initialIndex ?? 0);
    position = initialPosition ?? Duration.zero;

    return null;
  }

  /// Records the play request and reports active playback.
  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
  }

  /// Records the pause request and reports paused playback.
  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
  }

  /// Records the stop request and resets position and processing state.
  @override
  Future<void> stop() async {
    calls.add('stop');
    playing = false;
    position = Duration.zero;
    processingState = ProcessingState.idle;
  }

  /// Records the seek request, applying its position and index when present.
  @override
  Future<void> seek(Duration? position, {int? index}) async {
    calls.add('seek');
    seeks.add((position: position, index: index));

    if (position != null) {
      this.position = position;
    }

    if (index != null) {
      currentIndex = index;
    }
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    calls.add('setShuffleModeEnabled:$enabled');
    shuffleModeEnabled = enabled;
  }

  /// Records the shuffle re-randomization request and produces an observably
  /// different effective order by reversing the current order (or the identity
  /// order sized from the last load).
  @override
  Future<void> shuffle() async {
    calls.add('shuffle');
    shuffleCallCount++;
    final List<int> current =
        effectiveIndices ??
        List<int>.generate(_sourceCount, (int index) => index);
    effectiveIndices = current.reversed.toList(growable: false);
  }

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    calls.add('setLoopMode:${mode.name}');
    loopMode = mode;
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('setVolume:$volume');
  }

  @override
  Future<void> insertAudioSource(int index, AudioSource audioSource) async {
    calls.add('insertAudioSource:$index');
    insertedIndices.add(index);
  }

  @override
  Future<void> addAudioSource(AudioSource audioSource) async {
    calls.add('addAudioSource');
  }

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) async {
    calls.add('moveAudioSource:$currentIndex:$newIndex');
    moves.add((from: currentIndex, to: newIndex));
  }

  @override
  Future<void> removeAudioSourceAt(int index) async {
    calls.add('removeAudioSourceAt:$index');
    removedIndices.add(index);

    if (pauseOnRemove) {
      playing = false;
    }
  }

  /// Records disposal and releases the broadcast stream controllers.
  @override
  Future<void> dispose() async {
    calls.add('dispose');
    await _playbackEventController.close();
    await _currentIndexController.close();
    await _playingController.close();
    await _shuffleModeController.close();
    await _loopModeController.close();
    await _positionController.close();
  }
}

/// Minimal [AudioSessionAdapter] granting or denying focus without platform
/// channels and without emitting any OS focus events.
class _FakeAudioSessionAdapter implements AudioSessionAdapter {
  /// Configuration passed to the most recent [configure] call.
  AudioSessionConfiguration? lastConfiguration;

  /// Ordered log of [setActive] requests.
  final List<bool> activeHistory = <bool>[];

  /// Whether [setActive] reports success.
  bool grantActivation = true;

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      const Stream<AudioInterruptionEvent>.empty();

  @override
  Stream<void> get becomingNoisyEventStream => const Stream<void>.empty();

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      const Stream<AudioDevicesChangedEvent>.empty();

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {
    lastConfiguration = configuration;
  }

  @override
  Future<bool> setActive(bool active) async {
    activeHistory.add(active);
    return grantActivation;
  }
}

/// In-memory [MediaBrowseCatalogDelegate] that loads nothing, recording the
/// handler's car auto-resume requests.
class _FakeBrowseDelegate implements MediaBrowseCatalogDelegate {
  /// Number of times the handler requested car auto-resume.
  int resumeRequestCount = 0;

  @override
  Future<List<MediaBrowseNode>> getChildren(String parentNodeId) async =>
      const <MediaBrowseNode>[];

  @override
  Future<void> playFromMediaId(String mediaId) async {}

  @override
  Future<void> onCarAutoResumeRequested() async {
    resumeRequestCount++;
  }
}

/// Builds a playable [Track] with a supported extension and content URI.
Track _buildTrack(String id) {
  return Track(
    id: id,
    fileName: '$id.mp3',
    title: 'Track $id',
    artist: 'Artist $id',
    album: 'Album $id',
    duration: const Duration(minutes: 3, seconds: 20),
    dateAdded: DateTime(2026, 1, 1),
    contentUri: 'content://media/external/audio/media/$id',
  );
}

/// Builds a [Track] with an unsupported extension so it cannot be resolved.
Track _buildUnplayableTrack(String id) {
  return Track(
    id: id,
    fileName: '$id.txt',
    title: 'Track $id',
    artist: 'Artist $id',
    album: 'Album $id',
    duration: const Duration(minutes: 3, seconds: 20),
    dateAdded: DateTime(2026, 1, 1),
    filePath: '/storage/emulated/0/Music/Melodica/$id.txt',
  );
}

/// Lets queued microtasks and stream deliveries run before assertions.
Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  late _FakeAudioPlayerAdapter player;
  late _FakeAudioSessionAdapter session;
  late List<AudioPlaybackFailure> failures;
  late MelodicaAudioHandler handler;
  late List<Track> tracks;
  late Track extraTrack;

  setUp(() {
    player = _FakeAudioPlayerAdapter();
    session = _FakeAudioSessionAdapter();
    failures = <AudioPlaybackFailure>[];
    tracks = <Track>[_buildTrack('t1'), _buildTrack('t2'), _buildTrack('t3')];
    extraTrack = _buildTrack('t4');
    handler = MelodicaAudioHandler(
      player: player,
      sessionAdapter: session,
      onPlaybackFailure: failures.add,
    );
  });

  tearDown(() async {
    await handler.dispose();
  });

  group('previous track boundary', () {
    test(
      'restarts the active track one millisecond past three seconds',
      () async {
        await handler.loadTracks(tracks, initialIndex: 1, autoPlay: false);
        player.position = const Duration(seconds: 3, milliseconds: 1);

        await handler.skipToPrevious();

        expect(player.seeks, <_SeekCall>[
          (position: Duration.zero, index: null),
        ]);
        expect(player.currentIndex, 1);
      },
    );

    test('steps back at exactly three seconds', () async {
      await handler.loadTracks(tracks, initialIndex: 1, autoPlay: false);
      player.position = const Duration(seconds: 3);

      await handler.skipToPrevious();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 0)]);
      expect(player.currentIndex, 0);
    });

    test('steps back under three seconds', () async {
      await handler.loadTracks(tracks, initialIndex: 1, autoPlay: false);
      player.position = const Duration(seconds: 2);

      await handler.skipToPrevious();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 0)]);
      expect(player.currentIndex, 0);
    });

    test('restarts the first track under LoopMode.off', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.position = const Duration(seconds: 1);

      await handler.skipToPrevious();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: null)]);
      expect(player.currentIndex, 0);
    });

    test('wraps to the last track under LoopMode.all', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.loopMode = LoopMode.all;
      player.position = const Duration(seconds: 1);

      await handler.skipToPrevious();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 2)]);
      expect(player.currentIndex, 2);
    });
  });

  group('loadTracks entry resolution', () {
    test('starts at the nearest playable track after the request', () async {
      final List<Track> mixed = <Track>[
        _buildTrack('t1'),
        _buildUnplayableTrack('t2'),
        _buildTrack('t3'),
      ];

      await handler.loadTracks(mixed, initialIndex: 1, autoPlay: false);

      expect(player.setAudioSourcesCalls.length, 1);
      expect(player.setAudioSourcesCalls.single.sourceCount, 2);
      expect(player.setAudioSourcesCalls.single.initialIndex, 1);
      expect(player.setAudioSourcesCalls.single.initialPosition, Duration.zero);
      expect(player.setAudioSourcesCalls.single.preload, isTrue);
      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't3'],
      );
      expect(handler.mediaItem.value?.id, 't3');
      expect(failures.single.trackId, 't2');
      expect(failures.single.message, contains('Playing "Track t3" instead'));
    });

    test('falls back to the last playable track before the request', () async {
      final List<Track> mixed = <Track>[
        _buildTrack('t1'),
        _buildTrack('t2'),
        _buildUnplayableTrack('t3'),
      ];

      await handler.loadTracks(mixed, initialIndex: 2, autoPlay: false);

      expect(player.setAudioSourcesCalls.single.sourceCount, 2);
      expect(player.setAudioSourcesCalls.single.initialIndex, 1);
      expect(handler.mediaItem.value?.id, 't2');
      expect(failures.single.trackId, 't3');
      expect(failures.single.message, contains('Playing "Track t2" instead'));
    });

    test(
      'reports every unplayable track and stops when none can play',
      () async {
        final List<Track> unplayable = <Track>[
          _buildUnplayableTrack('u1'),
          _buildUnplayableTrack('u2'),
        ];

        await handler.loadTracks(unplayable, autoPlay: false);

        expect(failures.length, 2);
        expect(failures.first.trackId, 'u1');
        expect(failures.last.trackId, 'u2');
        expect(failures.last.message, contains('unsupported or missing file'));
        expect(player.setAudioSourcesCalls, isEmpty);
        expect(player.calls, contains('stop'));
        expect(handler.loadedTracks, isEmpty);
        expect(handler.queue.value, isEmpty);
        expect(handler.mediaItem.value, isNull);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.idle,
        );
        expect(handler.playbackState.value.controls, isEmpty);
      },
    );

    test(
      'passes the resolved index, preload flag, and clamped position',
      () async {
        await handler.loadTracks(
          tracks,
          initialIndex: 2,
          initialPosition: const Duration(seconds: -4),
          autoPlay: false,
        );

        expect(player.setAudioSourcesCalls.single.sourceCount, 3);
        expect(player.setAudioSourcesCalls.single.initialIndex, 2);
        expect(
          player.setAudioSourcesCalls.single.initialPosition,
          Duration.zero,
        );
        expect(player.setAudioSourcesCalls.single.preload, isTrue);
      },
    );

    test('reports a load failure when setAudioSources throws', () async {
      player.setAudioSourcesError = StateError('decoder unavailable');
      player.processingState = ProcessingState.ready;

      await handler.loadTracks(tracks, autoPlay: false);

      expect(failures.single.trackId, 't1');
      expect(failures.single.message, contains('Failed to load "Track t1"'));
      expect(handler.loadedTracks.length, 3);
      expect(player.calls, isNot(contains('play')));
      expect(handler.playbackState.value.controls.length, 4);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.ready,
      );
    });
  });

  group('shuffle-aware queue loading', () {
    test('publishes the queue in effective order and aligns queueIndex with '
        'the active media item', () async {
      player.shuffleModeEnabled = true;
      player.effectiveIndices = <int>[2, 0, 1];

      await handler.loadTracks(tracks, autoPlay: false);

      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't2', 't3'],
      );
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t3', 't1', 't2'],
      );
      expect(handler.mediaItem.value?.id, 't1');

      final int? queueIndex = handler.playbackState.value.queueIndex;

      expect(queueIndex, 1);
      expect(handler.queue.value[queueIndex!].id, handler.mediaItem.value!.id);
    });
  });

  group('preserved shuffle order', () {
    test('PreservedInitialShuffleOrder keeps identity through the load-time '
        'shuffle and delegates later shuffles', () {
      final PreservedInitialShuffleOrder order = PreservedInitialShuffleOrder(
        random: math.Random(7),
      );

      order.clear();
      order.insert(0, 4);

      expect(order.indices, <int>[0, 1, 2, 3]);

      order.shuffle(initialIndex: 2);

      expect(order.indices, <int>[0, 1, 2, 3]);

      order.shuffle(initialIndex: 2);

      expect(order.indices.first, 2);
      expect(order.indices, isNot(<int>[0, 1, 2, 3]));
      expect(order.indices.toSet(), <int>{0, 1, 2, 3});
    });

    test('PreservedInitialShuffleOrder delegates later inserts and re-arms '
        'preservation after clear', () {
      final PreservedInitialShuffleOrder order = PreservedInitialShuffleOrder(
        random: math.Random(7),
      );

      order.insert(0, 3);
      expect(order.indices, <int>[0, 1, 2]);

      order.insert(1, 2);

      expect(order.indices, hasLength(5));
      expect(order.indices.toSet(), <int>{0, 1, 2, 3, 4});

      order.clear();
      order.insert(0, 2);

      expect(order.indices, <int>[0, 1]);

      order.shuffle(initialIndex: 1);

      expect(order.indices, <int>[0, 1]);
    });

    test('loadTracks passes a PreservedInitialShuffleOrder only when '
        'preserving', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      expect(player.setAudioSourcesCalls.single.shuffleOrder, isNull);

      await handler.loadTracks(
        tracks,
        initialIndex: 1,
        autoPlay: false,
        preserveShuffleOrder: true,
      );

      expect(
        player.setAudioSourcesCalls.last.shuffleOrder,
        isA<PreservedInitialShuffleOrder>(),
      );
    });

    test('loadTracks with preserveShuffleOrder keeps the loaded order across '
        'a no-reshuffle toggle and reshuffles only on request', () async {
      await handler.loadTracks(
        tracks,
        initialIndex: 1,
        preserveShuffleOrder: true,
        autoPlay: false,
      );

      final ShuffleOrder captured =
          player.setAudioSourcesCalls.single.shuffleOrder!;

      expect(captured.indices, <int>[0, 1, 2]);
      expect(player.effectiveIndices, <int>[0, 1, 2]);
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t1', 't2', 't3'],
      );

      await handler.setShuffleEnabled(true, reshuffle: false);

      expect(captured.indices, <int>[0, 1, 2]);
      expect(player.effectiveIndices, <int>[0, 1, 2]);
      expect(player.shuffleCallCount, 0);
      expect(handler.mediaItem.value?.id, 't2');
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t1', 't2', 't3'],
      );

      await handler.setShuffleEnabled(true);

      expect(player.shuffleCallCount, 1);
      expect(player.effectiveIndices, isNot(<int>[0, 1, 2]));

      final List<String> expectedOrder = player.effectiveIndices!
          .map((int index) => tracks[index].id)
          .toList(growable: false);

      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        expectedOrder,
      );
      expect(handler.currentQueueState.queueTrackIds, expectedOrder);
      expect(handler.mediaItem.value?.id, 't2');
    });

    test('setShuffleEnabled without reshuffle keeps the exact effective order '
        'and active item', () async {
      await handler.loadTracks(tracks, initialIndex: 1, autoPlay: false);
      player.effectiveIndices = <int>[2, 0, 1];

      await handler.setShuffleEnabled(true, reshuffle: false);

      expect(player.shuffleCallCount, 0);
      expect(player.shuffleModeEnabled, isTrue);
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t3', 't1', 't2'],
      );
      expect(
        handler.currentQueueState.queueTrackIds,
        <String>['t3', 't1', 't2'],
      );
      expect(handler.mediaItem.value?.id, 't2');
      expect(handler.playbackState.value.queueIndex, 2);
    });

    test('normal shuffle still reshuffles the player', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.setShuffleEnabled(true);

      expect(player.shuffleCallCount, 1);
      expect(player.shuffleModeEnabled, isTrue);
    });
  });

  group('stop and empty queue', () {
    test('stop clears queue state and deactivates audio focus', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      await handler.initializeFocus();

      await handler.stop();

      expect(handler.loadedTracks, isEmpty);
      expect(handler.queue.value, isEmpty);
      expect(handler.mediaItem.value, isNull);
      expect(player.calls, contains('stop'));
      expect(handler.playbackState.value.controls, isEmpty);
      expect(handler.playbackState.value.queueIndex, isNull);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(handler.playbackState.value.playing, isFalse);
      expect(handler.playbackState.value.updatePosition, Duration.zero);
      expect(session.activeHistory, <bool>[false]);
    });

    test('loadTracks with no tracks stops the handler', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.loadTracks(const <Track>[], autoPlay: false);

      expect(handler.loadedTracks, isEmpty);
      expect(handler.queue.value, isEmpty);
      expect(handler.mediaItem.value, isNull);
      expect(player.calls.last, 'stop');
    });
  });

  group('next and previous across loop modes', () {
    test('next advances instead of restarting under LoopMode.one', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.loopMode = LoopMode.one;

      await handler.skipToNext();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 1)]);
      expect(player.currentIndex, 1);
    });

    test('next is a no-op at the last index under LoopMode.off', () async {
      await handler.loadTracks(tracks, initialIndex: 2, autoPlay: false);

      await handler.skipToNext();

      expect(player.seeks, isEmpty);
      expect(player.currentIndex, 2);
    });

    test('next wraps to the first index under LoopMode.all', () async {
      await handler.loadTracks(tracks, initialIndex: 2, autoPlay: false);
      player.loopMode = LoopMode.all;

      await handler.skipToNext();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 0)]);
      expect(player.currentIndex, 0);
    });

    test('next follows the shuffled effective order', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.effectiveIndices = <int>[2, 0, 1];
      player.shuffleModeEnabled = true;

      await handler.skipToNext();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 1)]);
      expect(player.currentIndex, 1);
    });

    test('previous restarts past the threshold under LoopMode.one', () async {
      await handler.loadTracks(tracks, initialIndex: 1, autoPlay: false);
      player.loopMode = LoopMode.one;
      player.position = const Duration(seconds: 4);

      await handler.skipToPrevious();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: null)]);
      expect(player.currentIndex, 1);
    });

    test(
      'previous steps back under LoopMode.one below the threshold',
      () async {
        await handler.loadTracks(tracks, initialIndex: 2, autoPlay: false);
        player.loopMode = LoopMode.one;
        player.position = const Duration(seconds: 1);

        await handler.skipToPrevious();

        expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 1)]);
        expect(player.currentIndex, 1);
      },
    );

    test('previous restarts the first track under LoopMode.one', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.loopMode = LoopMode.one;
      player.position = const Duration(seconds: 1);

      await handler.skipToPrevious();

      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: null)]);
      expect(player.currentIndex, 0);
    });
  });

  group('decode error recovery', () {
    test(
      'advances to another index after a failure under LoopMode.one',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);
        player.loopMode = LoopMode.one;

        player.emitPlaybackEventError(StateError('decode failed'));
        await _flush();

        expect(failures.single.trackId, 't1');
        expect(failures.single.message, contains('Could not play "Track t1"'));
        expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 1)]);
        expect(player.currentIndex, 1);
      },
    );

    test('reports a failure without seeking on a single-track queue', () async {
      await handler.loadTracks(<Track>[_buildTrack('t1')], autoPlay: false);

      player.emitPlaybackEventError(StateError('decode failed'));
      await _flush();

      expect(failures.single.trackId, 't1');
      expect(player.seeks, isEmpty);
    });

    test('wraps once after a failure at the end under LoopMode.all', () async {
      await handler.loadTracks(tracks, initialIndex: 2, autoPlay: false);
      player.loopMode = LoopMode.all;

      player.emitPlaybackEventError(StateError('decode failed'));
      await _flush();

      expect(failures.single.trackId, 't3');
      expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 0)]);
      expect(player.currentIndex, 0);
    });

    test('stops playback after consecutive failures across every track '
        'under LoopMode.all', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.loopMode = LoopMode.all;

      player.emitPlaybackEventError(StateError('decode failed'));
      await _flush();

      player.emitPlaybackEventError(StateError('decode failed'));
      await _flush();

      player.emitPlaybackEventError(StateError('decode failed'));
      await _flush();
      await _flush();
      await _flush();

      expect(player.calls, contains('stop'));
      expect(handler.loadedTracks, isEmpty);
      expect(handler.queue.value, isEmpty);
      expect(handler.mediaItem.value, isNull);
      expect(
        failures.last.message,
        'Stopped playback: no playable tracks remain in the queue.',
      );
      expect(player.seeks.length, 2);
      expect(player.seeks.map((_SeekCall seek) => seek.index).toList(), <int?>[
        1,
        2,
      ]);
    });

    test(
      'resets the consecutive failure counter on a ready playback event',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);

        player.emitPlaybackEventError(StateError('decode failed'));
        await _flush();

        player.emitPlaybackEventError(StateError('decode failed'));
        await _flush();

        expect(player.calls, isNot(contains('stop')));

        player.processingState = ProcessingState.ready;
        player.emitPlaybackEvent();
        await _flush();

        player.processingState = ProcessingState.buffering;
        player.emitPlaybackEventError(StateError('decode failed'));
        await _flush();

        expect(player.calls, isNot(contains('stop')));
        expect(handler.loadedTracks.length, 3);
        expect(failures.length, 3);
      },
    );

    test(
      'does not re-seek the failing index at the end under LoopMode.off',
      () async {
        await handler.loadTracks(tracks, initialIndex: 2, autoPlay: false);

        player.emitPlaybackEventError(StateError('decode failed'));
        await _flush();

        expect(failures.single.trackId, 't3');
        expect(player.seeks, isEmpty);
        expect(player.currentIndex, 2);
      },
    );
  });

  group('shuffle and repeat round trip', () {
    test('maps repeat requests to LoopMode and PlaybackState', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.setRepeatMode(AudioServiceRepeatMode.none);

      expect(player.loopMode, LoopMode.off);
      expect(
        handler.playbackState.value.repeatMode,
        AudioServiceRepeatMode.none,
      );

      await handler.setRepeatMode(AudioServiceRepeatMode.one);

      expect(player.loopMode, LoopMode.one);
      expect(
        handler.playbackState.value.repeatMode,
        AudioServiceRepeatMode.one,
      );

      await handler.setRepeatMode(AudioServiceRepeatMode.all);

      expect(player.loopMode, LoopMode.all);
      expect(
        handler.playbackState.value.repeatMode,
        AudioServiceRepeatMode.all,
      );
    });

    test('reshuffles only when shuffle is enabled', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.setShuffleMode(AudioServiceShuffleMode.all);

      expect(player.shuffleCallCount, 1);
      expect(player.shuffleModeEnabled, isTrue);
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );

      await handler.setShuffleMode(AudioServiceShuffleMode.none);

      expect(player.shuffleCallCount, 1);
      expect(player.shuffleModeEnabled, isFalse);
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.none,
      );
    });

    test(
      'skipToQueueItem follows the effective order and starts playback',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);
        player.effectiveIndices = <int>[2, 0, 1];
        player.shuffleModeEnabled = true;

        await handler.skipToQueueItem(1);

        expect(player.seeks, <_SeekCall>[(position: Duration.zero, index: 0)]);
        expect(player.calls, <String>['setAudioSources', 'seek', 'play']);
        expect(player.currentIndex, 0);

        await handler.skipToQueueItem(9);

        expect(player.seeks.length, 1);
      },
    );
  });

  group('queue mutations', () {
    test('playNextTrack inserts after the current track', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.playNextTrack(extraTrack);

      expect(player.insertedIndices, <int>[1]);
      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't4', 't2', 't3'],
      );
    });

    test(
      'playNextTrack moves an already queued track after the current one',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);

        await handler.playNextTrack(tracks[2]);

        expect(player.removedIndices, <int>[2]);
        expect(player.insertedIndices, <int>[1]);
        expect(
          handler.loadedTracks.map((Track track) => track.id).toList(),
          <String>['t1', 't3', 't2'],
        );
      },
    );

    test(
      'playNextTrack loads a single track when the queue is empty',
      () async {
        await handler.playNextTrack(extraTrack);

        expect(player.setAudioSourcesCalls.single.sourceCount, 1);
        expect(player.calls, contains('play'));
        expect(
          handler.loadedTracks.map((Track track) => track.id).toList(),
          <String>['t4'],
        );
      },
    );

    test(
      'playNextTrack rejects an unplayable track without mutating',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);

        await handler.playNextTrack(_buildUnplayableTrack('t9'));

        expect(failures.single.trackId, 't9');
        expect(failures.single.message, contains('Unable to queue'));
        expect(player.insertedIndices, isEmpty);
        expect(handler.loadedTracks.length, 3);
      },
    );

    test('addTrackToQueue appends once and deduplicates', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.addTrackToQueue(extraTrack);
      await handler.addTrackToQueue(extraTrack);

      expect(
        player.calls.where((String call) => call == 'addAudioSource').length,
        1,
      );
      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't2', 't3', 't4'],
      );
    });

    test('reorderQueueItem maps effective order to playlist indices', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      player.effectiveIndices = <int>[2, 0, 1];
      player.shuffleModeEnabled = true;

      await handler.reorderQueueItem(0, 2);

      expect(player.moves, <_MoveCall>[(from: 2, to: 1)]);
      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't3', 't2'],
      );
    });

    test('reorderQueueItem ignores out-of-range and no-op moves', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.reorderQueueItem(0, 0);
      await handler.reorderQueueItem(0, 3);
      await handler.reorderQueueItem(-1, 0);
      await handler.reorderQueueItem(0, -1);

      expect(player.moves, isEmpty);
      expect(handler.loadedTracks.length, 3);
    });

    test('removeQueueItemAt removes an item and re-syncs metadata', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.removeQueueItemAt(1);

      expect(player.removedIndices, <int>[1]);
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t1', 't3'],
      );
      expect(handler.mediaItem.value?.id, 't1');
    });

    test('removeQueueItemAt stops playback when the queue empties', () async {
      await handler.loadTracks(<Track>[_buildTrack('t1')], autoPlay: false);

      await handler.removeQueueItemAt(0);

      expect(player.calls, contains('stop'));
      expect(handler.loadedTracks, isEmpty);
      expect(handler.queue.value, isEmpty);
      expect(handler.mediaItem.value, isNull);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });
  });

  group('play and audio focus', () {
    test('play reports a failure when the queue is empty', () async {
      await handler.play();

      expect(
        failures.single.message,
        'No playable tracks are loaded in the queue.',
      );
      expect(player.calls, isNot(contains('play')));
    });

    test('play stays empty when the browse delegate loads nothing', () async {
      final _FakeBrowseDelegate delegate = _FakeBrowseDelegate();
      handler.browseDelegate = delegate;

      await handler.play();

      expect(delegate.resumeRequestCount, 1);
      expect(
        failures.single.message,
        'No playable tracks are loaded in the queue.',
      );
      expect(handler.loadedTracks, isEmpty);
    });

    test('play reports denied focus and never starts the player', () async {
      await handler.loadTracks(tracks, autoPlay: false);
      session.grantActivation = false;

      await handler.play();

      expect(failures.single.trackId, 't1');
      expect(failures.single.message, 'Audio focus was denied by the system.');
      expect(player.calls, isNot(contains('play')));
    });

    test('play activates focus and starts the player when granted', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.play();

      expect(failures, isEmpty);
      expect(session.activeHistory, <bool>[true]);
      expect(session.lastConfiguration, isNotNull);
      expect(session.lastConfiguration?.androidWillPauseWhenDucked, isFalse);
      expect(player.calls, contains('play'));
    });
  });

  group('player stream broadcasts', () {
    test(
      'reflects external play and pause in the notification controls',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);

        player.emitPlaying(true);
        await _flush();

        expect(handler.playbackState.value.playing, isTrue);
        expect(
          handler.playbackState.value.controls
              .map((MediaControl control) => control.action)
              .toList(),
          <MediaAction>[
            MediaAction.skipToPrevious,
            MediaAction.pause,
            MediaAction.skipToNext,
            MediaAction.stop,
          ],
        );

        player.emitPlaying(false);
        await _flush();

        expect(handler.playbackState.value.playing, isFalse);
        expect(
          handler.playbackState.value.controls[1].action,
          MediaAction.play,
        );
      },
    );

    test('updates the media item when the queue index advances', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      player.emitCurrentIndex(1);
      await _flush();

      expect(handler.mediaItem.value?.id, 't2');
      expect(handler.playbackState.value.queueIndex, 1);
    });

    test(
      're-broadcasts the mapped processing state on player events',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);
        player.processingState = ProcessingState.buffering;

        player.emitPlaybackEvent();
        await _flush();

        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.buffering,
        );
      },
    );

    test('maps external loop mode changes into the playback state', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      player.emitLoopMode(LoopMode.all);
      await _flush();

      expect(
        handler.playbackState.value.repeatMode,
        AudioServiceRepeatMode.all,
      );
    });

    test(
      're-syncs queue metadata when shuffle is enabled externally',
      () async {
        await handler.loadTracks(tracks, autoPlay: false);
        player.effectiveIndices = <int>[2, 0, 1];

        player.emitShuffleModeEnabled(true);
        await _flush();

        expect(
          handler.queue.value.map((MediaItem item) => item.id).toList(),
          <String>['t3', 't1', 't2'],
        );
      },
    );

    test('forwards live position updates through positionStream', () async {
      final List<Duration> positions = <Duration>[];
      final StreamSubscription<Duration> subscription = handler.positionStream
          .listen(positions.add);
      addTearDown(subscription.cancel);

      player.emitPosition(const Duration(seconds: 5));
      await _flush();

      expect(positions, <Duration>[const Duration(seconds: 5)]);
    });
  });

  group('removeQueueItemAt on the active item', () {
    test(
      'removing the active middle item advances to the next track at 0:00 '
      'and syncs the media item',
      () async {
        await handler.loadTracks(tracks, initialIndex: 1);
        await _flush();

        expect(player.playing, isTrue);
        expect(handler.mediaItem.value?.id, 't2');

        await handler.removeQueueItemAt(1);

        expect(player.removedIndices, <int>[1]);
        expect(player.seeks, <_SeekCall>[
          (position: Duration.zero, index: 1),
        ]);
        expect(
          handler.loadedTracks.map((Track track) => track.id).toList(),
          <String>['t1', 't3'],
        );
        expect(
          handler.queue.value.map((MediaItem item) => item.id).toList(),
          <String>['t1', 't3'],
        );
        expect(handler.mediaItem.value?.id, 't3');
        expect(player.currentIndex, 1);
        expect(player.playing, isTrue);
        expect(
          player.calls.where((String call) => call == 'play').length,
          1,
        );
        expect(handler.playbackState.value.playing, isTrue);
      },
    );

    test('removing the active last item wraps to the first track', () async {
      await handler.loadTracks(tracks, initialIndex: 2, autoPlay: false);

      await handler.removeQueueItemAt(2);

      expect(player.removedIndices, <int>[2]);
      expect(player.seeks, <_SeekCall>[
        (position: Duration.zero, index: 0),
      ]);
      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't2'],
      );
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t1', 't2'],
      );
      expect(handler.mediaItem.value?.id, 't1');
      expect(player.currentIndex, 0);
      expect(player.calls, isNot(contains('play')));
    });

    test(
      'removing the active item while paused seeks without starting playback',
      () async {
        await handler.loadTracks(tracks, initialIndex: 1, autoPlay: false);

        await handler.removeQueueItemAt(1);

        expect(player.seeks, <_SeekCall>[
          (position: Duration.zero, index: 1),
        ]);
        expect(player.calls, isNot(contains('play')));
        expect(player.currentIndex, 1);
        expect(handler.mediaItem.value?.id, 't3');
        expect(handler.playbackState.value.playing, isFalse);
      },
    );

    test(
      'resumes playback after removal when the engine paused during the '
      'removal',
      () async {
        await handler.loadTracks(tracks, initialIndex: 1);
        player.pauseOnRemove = true;

        await handler.removeQueueItemAt(1);

        expect(player.seeks, <_SeekCall>[
          (position: Duration.zero, index: 1),
        ]);
        expect(
          player.calls.where((String call) => call == 'play').length,
          2,
        );
        expect(player.playing, isTrue);
        expect(session.activeHistory, <bool>[true, true]);
      },
    );

    test('removing a non-active item does not seek', () async {
      await handler.loadTracks(tracks, autoPlay: false);

      await handler.removeQueueItemAt(2);

      expect(player.removedIndices, <int>[2]);
      expect(player.seeks, isEmpty);
      expect(
        handler.loadedTracks.map((Track track) => track.id).toList(),
        <String>['t1', 't2'],
      );
      expect(
        handler.queue.value.map((MediaItem item) => item.id).toList(),
        <String>['t1', 't2'],
      );
      expect(handler.mediaItem.value?.id, 't1');
    });

    test(
      'removing the active item advances along the shuffled effective order',
      () async {
        final List<Track> four = <Track>[...tracks, extraTrack];

        await handler.loadTracks(four, autoPlay: false);
        player.effectiveIndices = <int>[2, 0, 3, 1];
        player.shuffleModeEnabled = true;

        // Effective order is [t3, t1, t4, t2]; the active track t1 sits at
        // effective index 1, so removing it must advance to t4.
        await handler.removeQueueItemAt(1);

        expect(player.removedIndices, <int>[0]);
        expect(player.seeks, <_SeekCall>[
          (position: Duration.zero, index: 2),
        ]);
        expect(
          handler.loadedTracks.map((Track track) => track.id).toList(),
          <String>['t2', 't3', 't4'],
        );
        expect(handler.mediaItem.value?.id, 't4');
        expect(player.currentIndex, 2);
      },
    );

    test('removing the only queued item stops playback cleanly', () async {
      await handler.loadTracks(<Track>[_buildTrack('t1')]);

      await handler.removeQueueItemAt(0);

      expect(player.removedIndices, <int>[0]);
      expect(player.seeks, isEmpty);
      expect(player.calls, contains('stop'));
      expect(handler.loadedTracks, isEmpty);
      expect(handler.queue.value, isEmpty);
      expect(handler.mediaItem.value, isNull);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });
  });
}
