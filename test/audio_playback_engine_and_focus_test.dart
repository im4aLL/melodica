import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/audio_focus_manager.dart';
import 'package:melodica/core/platform/audio_engine/audio_session_controller.dart';
import 'package:melodica/core/platform/audio_engine/audio_source_resolver.dart';
import 'package:melodica/core/platform/audio_engine/just_audio_session_controller.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/playback_engine_bridge.dart';

/// In-memory [AudioSessionAdapter] for deterministic audio focus unit tests.
class _FakeAudioSessionAdapter implements AudioSessionAdapter {
  final StreamController<AudioInterruptionEvent> interruptionController =
      StreamController<AudioInterruptionEvent>.broadcast();
  final StreamController<void> becomingNoisyController =
      StreamController<void>.broadcast();
  final StreamController<AudioDevicesChangedEvent> devicesChangedController =
      StreamController<AudioDevicesChangedEvent>.broadcast();

  AudioSessionConfiguration? lastConfiguration;
  final List<bool> activeHistory = <bool>[];
  bool grantActivation = true;

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptionController.stream;

  @override
  Stream<void> get becomingNoisyEventStream => becomingNoisyController.stream;

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      devicesChangedController.stream;

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {
    lastConfiguration = configuration;
  }

  @override
  Future<bool> setActive(bool active) async {
    activeHistory.add(active);
    return grantActivation;
  }

  /// Releases fake broadcast stream controllers.
  Future<void> dispose() async {
    await interruptionController.close();
    await becomingNoisyController.close();
    await devicesChangedController.close();
  }
}

/// In-memory [AudioSessionController] implementing Melodica's 3-second
/// previous-track rule and live state/position/failure streams for tests.
class _FakeAudioSessionController implements AudioSessionController {
  final StreamController<PlaybackQueueState> _stateController =
      StreamController<PlaybackQueueState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<AudioPlaybackFailure> _failureController =
      StreamController<AudioPlaybackFailure>.broadcast();

  final List<String> calls = <String>[];
  List<Track> loadedQueue = <Track>[];
  int currentIndex = -1;

  /// When non-null, [play] throws this error instead of reporting playback.
  Object? playError;

  PlaybackQueueState _state = const PlaybackQueueState(
    currentTrackId: null,
    queueTrackIds: <String>[],
    position: Duration.zero,
    isPlaying: false,
    isShuffleEnabled: false,
    repeatMode: PlaybackRepeatMode.off,
  );

  @override
  PlaybackQueueState get currentState => _state;

  @override
  Stream<PlaybackQueueState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<AudioPlaybackFailure> get playbackFailureStream =>
      _failureController.stream;

  /// Emits a live playback position update onto [positionStream].
  void emitPosition(Duration position) {
    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _positionController.add(position);
  }

  /// Emits a simulated external engine state change (for example from a
  /// headset button or gapless auto-advance).
  void emitExternalState(PlaybackQueueState nextState) {
    _state = nextState;
    _stateController.add(_state);
  }

  /// Emits a simulated track playback error.
  void emitFailure(AudioPlaybackFailure failure) {
    _failureController.add(failure);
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
  }) async {
    calls.add('loadQueue:${queue.length}:$initialIndex:$autoPlay');
    loadedQueue = List<Track>.of(queue);
    currentIndex = queue.isEmpty ? -1 : initialIndex.clamp(0, queue.length - 1);
    _state = PlaybackQueueState(
      currentTrackId: currentIndex >= 0 ? loadedQueue[currentIndex].id : null,
      queueTrackIds: loadedQueue.map((Track t) => t.id).toList(growable: false),
      position: initialPosition,
      isPlaying: autoPlay && currentIndex >= 0,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> play() async {
    calls.add('play');

    final Object? error = playError;

    if (error != null) {
      throw error;
    }

    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: false,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    loadedQueue = <Track>[];
    currentIndex = -1;
    _state = PlaybackQueueState(
      currentTrackId: null,
      queueTrackIds: const <String>[],
      position: Duration.zero,
      isPlaying: false,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> seekTo(Duration position) async {
    calls.add('seekTo:${position.inSeconds}');
    emitPosition(position);
    _stateController.add(_state);
  }

  @override
  Future<void> skipToNext() async {
    calls.add('skipToNext');
    if (loadedQueue.isEmpty) {
      return;
    }

    currentIndex = (currentIndex + 1) % loadedQueue.length;
    _state = PlaybackQueueState(
      currentTrackId: loadedQueue[currentIndex].id,
      queueTrackIds: _state.queueTrackIds,
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> skipToPrevious() async {
    calls.add('skipToPrevious');
    if (loadedQueue.isEmpty) {
      return;
    }

    if (_state.position > const Duration(seconds: 3)) {
      _state = PlaybackQueueState(
        currentTrackId: _state.currentTrackId,
        queueTrackIds: _state.queueTrackIds,
        position: Duration.zero,
        isPlaying: _state.isPlaying,
        isShuffleEnabled: _state.isShuffleEnabled,
        repeatMode: _state.repeatMode,
      );
      _stateController.add(_state);
      return;
    }

    currentIndex = currentIndex <= 0
        ? loadedQueue.length - 1
        : currentIndex - 1;
    _state = PlaybackQueueState(
      currentTrackId: loadedQueue[currentIndex].id,
      queueTrackIds: _state.queueTrackIds,
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> skipToQueueIndex(int index) async {
    calls.add('skipToQueueIndex:$index');
    if (index < 0 || index >= loadedQueue.length) {
      return;
    }

    currentIndex = index;
    _state = PlaybackQueueState(
      currentTrackId: loadedQueue[currentIndex].id,
      queueTrackIds: _state.queueTrackIds,
      position: Duration.zero,
      isPlaying: true,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> setShuffleEnabled(bool enabled) async {
    calls.add('setShuffleEnabled:$enabled');
    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: enabled,
      repeatMode: _state.repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> setRepeatMode(PlaybackRepeatMode repeatMode) async {
    calls.add('setRepeatMode:${repeatMode.name}');
    _state = PlaybackQueueState(
      currentTrackId: _state.currentTrackId,
      queueTrackIds: _state.queueTrackIds,
      position: _state.position,
      isPlaying: _state.isPlaying,
      isShuffleEnabled: _state.isShuffleEnabled,
      repeatMode: repeatMode,
    );
    _stateController.add(_state);
  }

  @override
  Future<void> playNext(Track track) async {
    calls.add('playNext:${track.id}');
  }

  @override
  Future<void> addToQueue(Track track) async {
    calls.add('addToQueue:${track.id}');
  }

  @override
  Future<void> reorderQueueItem(int oldIndex, int newIndex) async {
    calls.add('reorderQueueItem:$oldIndex:$newIndex');
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    calls.add('removeQueueItemAt:$index');
  }

  @override
  Future<void> notifyBrowseChildrenChanged(String parentNodeId) async {
    calls.add('notifyBrowseChildrenChanged:$parentNodeId');
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
    await _positionController.close();
    await _failureController.close();
  }
}

/// Builds a sample [Track] for audio engine tests.
Track _buildTrack({
  required String id,
  required String fileName,
  String? contentUri,
  String? filePath,
  String? artworkCachePath,
  Duration duration = const Duration(minutes: 3, seconds: 20),
}) {
  return Track(
    id: id,
    fileName: fileName,
    title: 'Track $id',
    artist: 'Artist $id',
    album: 'Album $id',
    duration: duration,
    dateAdded: DateTime(2026, 1, 1),
    contentUri: contentUri,
    filePath: filePath,
    artworkCachePath: artworkCachePath,
  );
}

/// Builds an [AudioDevice] description for device-change focus tests.
AudioDevice _buildAudioDevice({
  required String id,
  bool isInput = false,
  bool isOutput = true,
}) {
  return AudioDevice(
    id: id,
    name: id,
    isInput: isInput,
    isOutput: isOutput,
    // The pinned audio_session version marks AudioDeviceType experimental
    // while the device-change contract exercised here is stable.
    // ignore: experimental_member_use
    type: AudioDeviceType.bluetoothA2dp,
  );
}

/// Builds a [MockPlaybackController] with no audio engine attached so the
/// in-memory transport rules can be exercised directly.
MockPlaybackController _buildInMemoryController({
  required List<Track> tracks,
  String? currentTrackId,
  List<String> queueTrackIds = const <String>[],
  Duration position = Duration.zero,
  bool isPlaying = true,
}) {
  return MockPlaybackController(
    tracks: tracks,
    initialState: PlaybackQueueState(
      currentTrackId: currentTrackId,
      queueTrackIds: queueTrackIds,
      position: position,
      isPlaying: isPlaying,
      isShuffleEnabled: false,
      repeatMode: PlaybackRepeatMode.off,
    ),
  );
}

void main() {
  group('AudioSourceResolver', () {
    const AudioSourceResolver resolver = AudioSourceResolver();

    test('supports mp3, m4a, flac, ogg, wav, and opus extensions', () {
      for (final String ext in <String>[
        '.mp3',
        '.m4a',
        '.flac',
        '.ogg',
        '.wav',
        '.opus',
        '.FLAC',
      ]) {
        final Track track = _buildTrack(
          id: 't_$ext',
          fileName: 'song$ext',
          contentUri: 'content://media/external/audio/media/42',
        );

        expect(resolver.isSupportedExtension(track.fileName), isTrue);
        expect(resolver.resolvePlayableUri(track), isNotNull);
        expect(resolver.buildAudioSource(track), isNotNull);
      }
    });

    test('rejects unsupported extensions and missing URIs', () {
      final Track unsupported = _buildTrack(
        id: 't_txt',
        fileName: 'notes.txt',
        filePath: '/storage/emulated/0/Music/Melodica/notes.txt',
      );
      final Track missingUri = _buildTrack(
        id: 't_missing',
        fileName: 'song.mp3',
      );

      expect(resolver.resolvePlayableUri(unsupported), isNull);
      expect(resolver.buildAudioSource(unsupported), isNull);
      expect(resolver.resolvePlayableUri(missingUri), isNull);
    });

    test('prefers MediaStore contentUri and falls back to filePath', () {
      final Track withContentUri = _buildTrack(
        id: 't_content',
        fileName: 'song.flac',
        contentUri: 'content://media/external/audio/media/99',
        filePath: '/storage/emulated/0/Music/Melodica/song.flac',
      );
      final Track withFilePath = _buildTrack(
        id: 't_file',
        fileName: 'song.opus',
        filePath: '/storage/emulated/0/Music/Melodica/song.opus',
      );

      expect(
        resolver.resolvePlayableUri(withContentUri).toString(),
        'content://media/external/audio/media/99',
      );
      expect(
        resolver.resolvePlayableUri(withFilePath),
        Uri.file('/storage/emulated/0/Music/Melodica/song.opus'),
      );
    });

    test('builds MediaItem with track metadata and cached artwork URI', () {
      final Track track = _buildTrack(
        id: 'trk_art',
        fileName: 'midnight.m4a',
        contentUri: 'content://media/external/audio/media/12',
        artworkCachePath: '/data/user/0/com.melodica.app/cache/art/trk_art.jpg',
      );

      final MediaItem item = resolver.buildMediaItem(track);

      expect(item.id, 'trk_art');
      expect(item.title, 'Track trk_art');
      expect(item.artist, 'Artist trk_art');
      expect(item.album, 'Album trk_art');
      expect(item.duration, const Duration(minutes: 3, seconds: 20));
      expect(
        item.artUri,
        Uri.file('/data/user/0/com.melodica.app/cache/art/trk_art.jpg'),
      );
    });
  });

  group('AudioFocusManager', () {
    late _FakeAudioSessionAdapter adapter;
    late AudioFocusManager manager;
    late bool playing;
    late int pauseCount;
    late int resumeCount;
    late List<double> volumeChanges;

    setUp(() async {
      adapter = _FakeAudioSessionAdapter();
      playing = true;
      pauseCount = 0;
      resumeCount = 0;
      volumeChanges = <double>[];

      manager = AudioFocusManager(
        isPlaying: () => playing,
        onPause: () async {
          playing = false;
          pauseCount++;
        },
        onResume: () async {
          playing = true;
          resumeCount++;
        },
        onSetVolume: (double volume) async {
          volumeChanges.add(volume);
        },
        sessionAdapter: adapter,
      );

      await manager.initialize();
    });

    tearDown(() async {
      await manager.dispose();
      await adapter.dispose();
    });

    test(
      'configures music audio session with ducking enabled on initialize',
      () {
        expect(adapter.lastConfiguration, isNotNull);
        expect(
          adapter.lastConfiguration?.androidAudioAttributes?.usage,
          AndroidAudioUsage.media,
        );
        expect(adapter.lastConfiguration?.androidWillPauseWhenDucked, isFalse);
        expect(
          adapter.lastConfiguration?.androidAudioFocusGainType,
          AndroidAudioFocusGainType.gain,
        );
        expect(
          adapter.lastConfiguration?.androidAudioAttributes?.contentType,
          AndroidAudioContentType.music,
        );
      },
    );

    test(
      'pauses playback on becoming noisy (headphone unplug / BT drop)',
      () async {
        adapter.becomingNoisyController.add(null);
        await Future<void>.delayed(Duration.zero);

        expect(playing, isFalse);
        expect(pauseCount, 1);
        expect(resumeCount, 0);
      },
    );

    test('pauses when a Bluetooth output device is removed', () async {
      adapter.devicesChangedController.add(
        AudioDevicesChangedEvent(
          devicesRemoved: <AudioDevice>{_buildAudioDevice(id: 'bt-a2dp')},
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isFalse);
      expect(pauseCount, 1);
      expect(resumeCount, 0);
    });

    test('clears pending resume when an output device is removed', () async {
      adapter.interruptionController.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isFalse);
      expect(pauseCount, 1);

      adapter.devicesChangedController.add(
        AudioDevicesChangedEvent(
          devicesRemoved: <AudioDevice>{
            _buildAudioDevice(id: 'wired-headphones'),
          },
        ),
      );
      await Future<void>.delayed(Duration.zero);

      adapter.interruptionController.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isFalse);
      expect(pauseCount, 1);
      expect(resumeCount, 0);
    });

    test('ignores input-only removals and device additions', () async {
      adapter.devicesChangedController.add(
        AudioDevicesChangedEvent(
          devicesAdded: <AudioDevice>{_buildAudioDevice(id: 'bt-added')},
          devicesRemoved: <AudioDevice>{
            _buildAudioDevice(id: 'mic', isInput: true, isOutput: false),
          },
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isTrue);
      expect(pauseCount, 0);
      expect(resumeCount, 0);
    });

    test('does not pause when playback is already paused', () async {
      playing = false;

      adapter.devicesChangedController.add(
        AudioDevicesChangedEvent(
          devicesRemoved: <AudioDevice>{_buildAudioDevice(id: 'bt-a2dp')},
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isFalse);
      expect(pauseCount, 0);
      expect(resumeCount, 0);
    });

    test(
      'ducks volume for GPS navigation prompts and restores afterward',
      () async {
        adapter.interruptionController.add(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);

        expect(manager.isDucked, isTrue);
        expect(volumeChanges, <double>[AudioFocusManager.duckedVolume]);

        adapter.interruptionController.add(
          AudioInterruptionEvent(false, AudioInterruptionType.duck),
        );
        await Future<void>.delayed(Duration.zero);

        expect(manager.isDucked, isFalse);
        expect(volumeChanges, <double>[
          AudioFocusManager.duckedVolume,
          AudioFocusManager.normalVolume,
        ]);
      },
    );

    test(
      'pauses on transient interruption and resumes when focus returns',
      () async {
        adapter.interruptionController.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);

        expect(playing, isFalse);
        expect(pauseCount, 1);

        adapter.interruptionController.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);

        expect(playing, isTrue);
        expect(resumeCount, 1);
      },
    );

    test(
      'does not resume after transient loss when already paused or cleared',
      () async {
        playing = false;
        adapter.interruptionController.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        adapter.interruptionController.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);

        expect(playing, isFalse);
        expect(resumeCount, 0);

        playing = true;
        adapter.interruptionController.add(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);
        manager.clearPendingResume();
        adapter.interruptionController.add(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await Future<void>.delayed(Duration.zero);

        expect(playing, isFalse);
        expect(resumeCount, 0);
      },
    );

    test('pauses on phone call / unknown loss without auto-resuming', () async {
      adapter.interruptionController.add(
        AudioInterruptionEvent(true, AudioInterruptionType.unknown),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isFalse);
      expect(pauseCount, 1);

      adapter.interruptionController.add(
        AudioInterruptionEvent(false, AudioInterruptionType.unknown),
      );
      await Future<void>.delayed(Duration.zero);

      expect(playing, isFalse);
      expect(resumeCount, 0);
    });

    test('deactivate restores ducked volume and deactivates session', () async {
      adapter.interruptionController.add(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      await Future<void>.delayed(Duration.zero);

      await manager.deactivate();

      expect(manager.isDucked, isFalse);
      expect(volumeChanges.last, AudioFocusManager.normalVolume);
      expect(adapter.activeHistory.last, isFalse);
    });
  });

  group('JustAudioSessionController initialization', () {
    test('reports a terminal failure and never retries a throwing handler '
        'initializer', () async {
      int attempts = 0;
      final JustAudioSessionController controller = JustAudioSessionController(
        handlerInitializer: (onPlaybackFailure) async {
          attempts++;
          throw StateError('service unavailable');
        },
      );
      final List<AudioPlaybackFailure> failures = <AudioPlaybackFailure>[];
      final StreamSubscription<AudioPlaybackFailure> sub = controller
          .playbackFailureStream
          .listen(failures.add);

      try {
        await expectLater(controller.initialize(), throwsA(isA<StateError>()));
        // flutter_test fails on any unhandled async zone error, so this
        // passing run proves the old `completeError` path is gone.
        await expectLater(controller.initialize(), completes);
        await Future<void>.delayed(Duration.zero);

        expect(attempts, 1);
        expect(failures.length, 1);
        expect(
          failures.single.message,
          contains('Audio playback service failed to initialize'),
        );
        expect(failures.single.message, contains('service unavailable'));
        expect(controller.currentState.currentTrackId, isNull);
      } finally {
        await sub.cancel();
        await controller.dispose();
      }
    });
  });

  group('MockPlaybackController + AudioSessionController bridge', () {
    late _FakeAudioSessionController audioSession;
    late List<Track> tracks;
    late MockPlaybackController controller;

    setUp(() {
      audioSession = _FakeAudioSessionController();
      tracks = <Track>[
        _buildTrack(
          id: 't1',
          fileName: 'one.mp3',
          contentUri: 'content://media/external/audio/media/1',
        ),
        _buildTrack(
          id: 't2',
          fileName: 'two.flac',
          contentUri: 'content://media/external/audio/media/2',
        ),
        _buildTrack(
          id: 't3',
          fileName: 'three.opus',
          contentUri: 'content://media/external/audio/media/3',
        ),
      ];
      controller = MockPlaybackController(
        tracks: tracks,
        audioSessionController: audioSession,
        initialState: const PlaybackQueueState(
          currentTrackId: null,
          queueTrackIds: <String>[],
          position: Duration.zero,
          isPlaying: false,
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
        ),
      );
    });

    tearDown(() async {
      controller.dispose();
      await audioSession.dispose();
    });

    test(
      'playTrack loads contextual queue and skips when already queued',
      () async {
        controller.playTrack(tracks[1], queue: tracks);
        await Future<void>.delayed(Duration.zero);

        expect(audioSession.calls, contains('loadQueue:3:1:true'));
        expect(controller.currentTrack?.id, 't2');

        controller.playTrack(tracks[2]);
        await Future<void>.delayed(Duration.zero);

        expect(audioSession.calls, contains('skipToQueueIndex:2'));
        expect(controller.currentTrack?.id, 't3');
      },
    );

    test(
      'previousTrack restarts when position > 3s and skips back under 3s',
      () async {
        controller.playTrack(tracks[1], queue: tracks);
        await Future<void>.delayed(Duration.zero);

        audioSession.emitPosition(const Duration(seconds: 12));
        await Future<void>.delayed(Duration.zero);
        expect(controller.state.position, const Duration(seconds: 12));

        controller.previousTrack();
        await Future<void>.delayed(Duration.zero);

        expect(controller.currentTrack?.id, 't2');
        expect(controller.state.position, Duration.zero);

        audioSession.emitPosition(const Duration(seconds: 2));
        await Future<void>.delayed(Duration.zero);

        controller.previousTrack();
        await Future<void>.delayed(Duration.zero);

        expect(controller.currentTrack?.id, 't1');
      },
    );

    test(
      'forwards transport, shuffle, repeat, and queue mutations to engine',
      () async {
        controller.playTrack(tracks[0], queue: tracks);
        await Future<void>.delayed(Duration.zero);

        controller.togglePlayPause();
        controller.seekTo(const Duration(seconds: 45));
        controller.toggleShuffle();
        controller.cycleRepeatMode();
        controller.reorderUpNext(0, 1);
        controller.removeUpNextAt(0);
        controller.stopPlayback();
        await Future<void>.delayed(Duration.zero);

        expect(audioSession.calls, contains('pause'));
        expect(audioSession.calls, contains('seekTo:45'));
        expect(audioSession.calls, contains('setShuffleEnabled:true'));
        expect(audioSession.calls, contains('setRepeatMode:all'));
        expect(audioSession.calls, contains('reorderQueueItem:1:2'));
        expect(audioSession.calls, contains('removeQueueItemAt:1'));
        expect(audioSession.calls, contains('stop'));
      },
    );

    test(
      'syncs external engine updates (e.g. headset pause / gapless advance)',
      () async {
        controller.playTrack(tracks[0], queue: tracks);
        await Future<void>.delayed(Duration.zero);

        audioSession.emitExternalState(
          const PlaybackQueueState(
            currentTrackId: 't2',
            queueTrackIds: <String>['t1', 't2', 't3'],
            position: Duration.zero,
            isPlaying: true,
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(controller.currentTrack?.id, 't2');
        expect(
          controller.tracks.firstWhere((Track t) => t.id == 't2').playCount,
          1,
        );
      },
    );

    testWidgets(
      'MelodicaApp displays snackbar on playbackFailureStream and streams live progress',
      (WidgetTester tester) async {
        await tester.pumpWidget(MelodicaApp(playbackController: controller));
        await tester.pumpAndSettle();

        controller.playTrack(tracks[0], queue: tracks);
        await tester.pumpAndSettle();

        audioSession.emitPosition(const Duration(minutes: 1, seconds: 40));
        await tester.pump();

        expect(controller.progress, closeTo(0.5, 0.01));

        audioSession.emitFailure(
          const AudioPlaybackFailure(
            trackId: 't2',
            message: 'Unable to play "Track t2": unsupported or missing file.',
          ),
        );
        await tester.pump();

        expect(
          find.text('Unable to play "Track t2": unsupported or missing file.'),
          findsOneWidget,
        );
      },
    );
  });

  group('MockPlaybackController in-memory previousTrack', () {
    late List<Track> inMemoryTracks;

    setUp(() {
      inMemoryTracks = <Track>[
        _buildTrack(id: 't1', fileName: 'one.mp3'),
        _buildTrack(id: 't2', fileName: 'two.flac'),
        _buildTrack(id: 't3', fileName: 'three.opus'),
      ];
    });

    test('restarts the current track when position exceeds three seconds', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: inMemoryTracks,
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 12),
      );
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.previousTrack();

      expect(controller.currentTrack?.id, 't2');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
      expect(notifications, 1);

      controller.dispose();
    });

    test('steps back at exactly three seconds', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: inMemoryTracks,
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 3),
      );

      controller.previousTrack();

      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);

      controller.dispose();
    });

    test('steps back under three seconds', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: inMemoryTracks,
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 2),
      );

      controller.previousTrack();

      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);

      controller.dispose();
    });

    test('wraps to the last track from the first track', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: inMemoryTracks,
        currentTrackId: 't1',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 1),
      );

      controller.previousTrack();

      expect(controller.currentTrack?.id, 't3');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);

      controller.dispose();
    });

    test('does nothing when the queue is empty', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: const <Track>[],
      );
      int notifications = 0;
      controller.addListener(() => notifications++);

      controller.previousTrack();

      expect(controller.state.currentTrackId, isNull);
      expect(controller.state.queueTrackIds, isEmpty);
      expect(notifications, 0);

      controller.dispose();
    });
  });

  group('PlaybackEngineBridge', () {
    late _FakeAudioSessionController session;
    late PlaybackEngineBridge bridge;
    late List<PlaybackQueueState> states;
    late List<Duration> positions;
    late List<String> started;
    late List<Track> tracks;

    setUp(() {
      session = _FakeAudioSessionController();
      states = <PlaybackQueueState>[];
      positions = <Duration>[];
      started = <String>[];
      tracks = <Track>[
        _buildTrack(id: 't1', fileName: 'one.mp3'),
        _buildTrack(id: 't2', fileName: 'two.flac'),
        _buildTrack(id: 't3', fileName: 'three.opus'),
      ];
      bridge = PlaybackEngineBridge(
        session: session,
        onStateChanged: states.add,
        onPositionChanged: positions.add,
        onTrackPlaybackStarted: started.add,
      );
    });

    tearDown(() async {
      bridge.dispose();
      await session.dispose();
    });

    test('playShuffled loads, enables shuffle, then starts at effective '
        'index zero', () async {
      bridge.playShuffled(tracks);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(session.calls, <String>[
        'loadQueue:3:0:false',
        'setShuffleEnabled:true',
        'skipToQueueIndex:0',
      ]);
      expect(states.last.currentTrackId, 't1');
      expect(started, <String>['t1']);

      session.emitPosition(const Duration(seconds: 7));
      await Future<void>.delayed(Duration.zero);

      expect(positions, <Duration>[const Duration(seconds: 7)]);
    });

    test('clearUpNext removes queued items from the tail down', () async {
      bridge.clearUpNext(currentQueueIndex: 0, queueLength: 4);
      await Future<void>.delayed(Duration.zero);

      final List<String> removals = session.calls
          .where((String call) => call.startsWith('removeQueueItemAt'))
          .toList();

      expect(removals, <String>[
        'removeQueueItemAt:3',
        'removeQueueItemAt:2',
        'removeQueueItemAt:1',
      ]);

      bridge.clearUpNext(currentQueueIndex: 2, queueLength: 3);
      await Future<void>.delayed(Duration.zero);

      final List<String> afterNoOp = session.calls
          .where((String call) => call.startsWith('removeQueueItemAt'))
          .toList();

      expect(afterNoOp, hasLength(3));
    });

    test('forwards a throwing command to playbackFailureStream', () async {
      session.playError = StateError('engine offline');
      const PlaybackQueueState state = PlaybackQueueState(
        currentTrackId: 't1',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: Duration.zero,
        isPlaying: false,
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
      );
      final List<AudioPlaybackFailure> failures = <AudioPlaybackFailure>[];
      final StreamSubscription<AudioPlaybackFailure> sub = bridge
          .playbackFailureStream
          .listen(failures.add);

      bridge.togglePlayPause(currentState: state, fallbackTracks: tracks);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(failures.single.trackId, 't1');
      expect(failures.single.message, contains('Playback command failed'));
      expect(failures.single.message, contains('engine offline'));

      await sub.cancel();
    });
  });
}
