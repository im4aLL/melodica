import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/audio_focus_manager.dart';
import 'package:melodica/core/platform/audio_engine/audio_player_adapter.dart';
import 'package:melodica/core/platform/audio_engine/audio_source_resolver.dart';
import 'package:melodica/core/platform/audio_engine/just_audio_session_controller.dart';
import 'package:melodica/core/platform/audio_engine/melodica_audio_handler.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/playback_engine_bridge.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/playback_async_helpers.dart';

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
  // ignore: experimental_member_use
  AudioDeviceType type = AudioDeviceType.bluetoothA2dp,
}) {
  return AudioDevice(
    id: id,
    name: id,
    isInput: isInput,
    isOutput: isOutput,
    // The pinned audio_session version marks AudioDeviceType experimental
    // while the device-change contract exercised here is stable.
    // ignore: experimental_member_use
    type: type,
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
        handlerInitializer: (
          onPlaybackFailure, {
          browseDelegate,
          onHandlerCreated,
        }) async {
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
    late FakeAudioSessionController audioSession;
    late List<Track> tracks;
    late MockPlaybackController controller;

    setUp(() {
      audioSession = FakeAudioSessionController();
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

        expect(audioSession.loadQueueCount, 1);
        expect(audioSession.lastLoadInitialIndex, 1);
        expect(audioSession.lastLoadAutoPlay, isTrue);
        expect(
          audioSession.queueTrackIds,
          <String>['t1', 't2', 't3'],
        );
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
        await settlePlaybackAsync();

        // Reorder and remove before enabling shuffle so queue indices stay in
        // playlist space and unambiguous.
        controller.reorderUpNext(0, 1);
        await settlePlaybackAsync();
        controller.removeUpNextAt(0);
        await settlePlaybackAsync();
        controller.togglePlayPause();
        controller.seekTo(const Duration(seconds: 45));
        controller.toggleShuffle();
        controller.cycleRepeatMode();
        controller.stopPlayback();
        await settlePlaybackAsync();

        expect(audioSession.calls, contains('pause'));
        expect(audioSession.calls, contains('seekTo:45000'));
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

        audioSession.emitState(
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
    late FakeAudioSessionController session;
    late PlaybackEngineBridge bridge;
    late List<PlaybackQueueState> states;
    late List<Duration> positions;
    late List<String> started;
    late List<Track> tracks;

    setUp(() {
      session = FakeAudioSessionController();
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

    test('playShuffled loads at a random index, enables shuffle, then starts '
        'at effective index zero', () async {
      final int expectedInitialIndex = math.Random(42).nextInt(tracks.length);
      final String expectedTrackId = tracks[expectedInitialIndex].id;

      bridge.playShuffled(tracks, random: math.Random(42));
      await settlePlaybackAsync();

      expect(session.lastLoadInitialIndex, expectedInitialIndex);
      expect(session.lastLoadAutoPlay, isFalse);
      expect(session.calls, <String>[
        'loadQueue:t1,t2,t3:$expectedInitialIndex:false',
        'setShuffleEnabled:true',
        'skipToQueueIndex:0',
      ]);
      expect(session.activeTrack?.id, expectedTrackId);
      expect(states.last.currentTrackId, expectedTrackId);
      expect(started, <String>[expectedTrackId]);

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
      expect(
        failures.single.message,
        'Unable to update playback. Please try again.',
      );

      await sub.cancel();
    });
  });

  group('AudioFocusManager route handoff protection', () {
    late _FakeAudioSessionAdapter adapter;
    late AudioFocusManager manager;
    late bool playing;
    late int pauseCount;

    setUp(() async {
      adapter = _FakeAudioSessionAdapter();
      playing = true;
      pauseCount = 0;
      manager = AudioFocusManager(
        isPlaying: () => playing,
        onPause: () async {
          playing = false;
          pauseCount++;
        },
        onResume: () async {
          playing = true;
        },
        onSetVolume: (_) async {},
        sessionAdapter: adapter,
      );
      await manager.initialize();
    });

    tearDown(() async {
      await manager.dispose();
      await adapter.dispose();
    });

    test(
      'does not pause on audio route handoff when a new output device is added',
      () async {
        adapter.devicesChangedController.add(
          AudioDevicesChangedEvent(
            devicesAdded: <AudioDevice>{
              _buildAudioDevice(
                id: 'car-audio',
                // ignore: experimental_member_use
                type: AudioDeviceType.carAudio,
              ),
            },
            devicesRemoved: <AudioDevice>{
              _buildAudioDevice(id: 'bt-a2dp'),
            },
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(playing, isTrue);
        expect(pauseCount, 0);
      },
    );

    test(
      'ignores Bluetooth SCO telephony output removal without pausing music',
      () async {
        adapter.devicesChangedController.add(
          AudioDevicesChangedEvent(
            devicesRemoved: <AudioDevice>{
              _buildAudioDevice(
                id: 'bt-sco',
                // ignore: experimental_member_use
                type: AudioDeviceType.bluetoothSco,
              ),
            },
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(playing, isTrue);
        expect(pauseCount, 0);
      },
    );
  });

  group('MelodicaAudioHandler third-party controls', () {
    test(
      'loadTracks(autoPlay: true) and play() return promptly even when '
      'player.play() stays pending until pause, and click()/skip controls work',
      () async {
        final _BlockingPlayPlayerAdapter player = _BlockingPlayPlayerAdapter();
        final _FakeAudioSessionAdapter focus = _FakeAudioSessionAdapter();
        final MelodicaAudioHandler handler = MelodicaAudioHandler(
          player: player,
          sessionAdapter: focus,
        );
        final List<Track> tracks = <Track>[
          _buildTrack(
            id: 't1',
            fileName: 'one.mp3',
            contentUri: 'content://media/external/audio/media/1',
          ),
          _buildTrack(
            id: 't2',
            fileName: 'two.mp3',
            contentUri: 'content://media/external/audio/media/2',
          ),
        ];

        try {
          // Real just_audio AudioPlayer.play() does not complete until pause().
          await handler
              .loadTracks(tracks, autoPlay: true)
              .timeout(const Duration(seconds: 1));

          expect(player.playing, isTrue);
          expect(handler.mediaItem.value?.id, 't1');
          expect(handler.playbackState.value.playing, isTrue);

          // Hardware media button Next -> skips to track 2.
          await handler.click(MediaButton.next);
          expect(handler.mediaItem.value?.id, 't2');
          expect(player.currentIndex, 1);

          // Hardware media button Play/Pause -> pauses live playback.
          await handler.click(MediaButton.media);
          expect(player.playing, isFalse);

          // Hardware media button Play/Pause -> resumes without blocking.
          await handler
              .click(MediaButton.media)
              .timeout(const Duration(seconds: 1));
          expect(player.playing, isTrue);

          // Hardware media button Previous -> steps back to track 1.
          await handler.click(MediaButton.previous);
          expect(handler.mediaItem.value?.id, 't1');
          expect(player.currentIndex, 0);

          // Playing after completion restarts from 0:00.
          player.processingState = ProcessingState.completed;
          player.playing = false;
          player.position = const Duration(minutes: 3, seconds: 20);
          await handler.play().timeout(const Duration(seconds: 1));
          expect(player.position, Duration.zero);
          expect(player.playing, isTrue);
        } finally {
          await handler.dispose();
          await focus.dispose();
        }
      },
    );

    test(
      'skipToNext() restores persisted queue on cold start when empty',
      () async {
        final _BlockingPlayPlayerAdapter player = _BlockingPlayPlayerAdapter();
        final _FakeAudioSessionAdapter focus = _FakeAudioSessionAdapter();
        late MelodicaAudioHandler handler;
        final List<Track> tracks = <Track>[
          _buildTrack(
            id: 't1',
            fileName: 'one.mp3',
            contentUri: 'content://media/external/audio/media/1',
          ),
          _buildTrack(
            id: 't2',
            fileName: 'two.mp3',
            contentUri: 'content://media/external/audio/media/2',
          ),
        ];
        handler = MelodicaAudioHandler(
          player: player,
          sessionAdapter: focus,
          browseDelegate: _TestRestoreDelegate(
            onRestore: () => handler.loadTracks(tracks, autoPlay: false),
          ),
        );

        try {
          await handler.skipToNext();
          expect(handler.loadedTracks, hasLength(2));
          expect(handler.mediaItem.value?.id, 't2');
        } finally {
          await handler.dispose();
          await focus.dispose();
        }
      },
    );
  });
}

/// Fake [AudioPlayerAdapter] whose [play] future stays pending until [pause] or
/// [stop], matching `just_audio`'s real `AudioPlayer.play()` contract.
class _BlockingPlayPlayerAdapter implements AudioPlayerAdapter {
  final StreamController<PlaybackEvent> _playbackEventController =
      StreamController<PlaybackEvent>.broadcast();
  final StreamController<int?> _currentIndexController =
      StreamController<int?>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _shuffleController =
      StreamController<bool>.broadcast();
  final StreamController<LoopMode> _loopController =
      StreamController<LoopMode>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  Completer<void>? _activePlayCompleter;

  @override
  bool playing = false;

  @override
  Duration position = Duration.zero;

  @override
  Duration bufferedPosition = Duration.zero;

  @override
  double speed = 1.0;

  @override
  int? currentIndex;

  @override
  ProcessingState processingState = ProcessingState.idle;

  @override
  LoopMode loopMode = LoopMode.off;

  @override
  bool shuffleModeEnabled = false;

  @override
  List<int>? effectiveIndices;

  @override
  Stream<PlaybackEvent> get playbackEventStream =>
      _playbackEventController.stream;

  @override
  Stream<int?> get currentIndexStream => _currentIndexController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<bool> get shuffleModeEnabledStream => _shuffleController.stream;

  @override
  Stream<LoopMode> get loopModeStream => _loopController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
    ShuffleOrder? shuffleOrder,
  }) async {
    effectiveIndices = List<int>.generate(children.length, (int i) => i);
    currentIndex = children.isEmpty ? null : (initialIndex ?? 0);
    position = initialPosition ?? Duration.zero;
    processingState = children.isEmpty
        ? ProcessingState.idle
        : ProcessingState.ready;
    _playbackEventController.add(PlaybackEvent());
    return null;
  }

  @override
  Future<void> play() {
    playing = true;
    _playingController.add(true);
    _playbackEventController.add(PlaybackEvent());
    _activePlayCompleter = Completer<void>();
    return _activePlayCompleter!.future;
  }

  @override
  Future<void> pause() async {
    playing = false;
    _playingController.add(false);
    _playbackEventController.add(PlaybackEvent());
    if (_activePlayCompleter != null && !_activePlayCompleter!.isCompleted) {
      _activePlayCompleter!.complete();
    }
  }

  @override
  Future<void> stop() async {
    playing = false;
    processingState = ProcessingState.idle;
    position = Duration.zero;
    if (_activePlayCompleter != null && !_activePlayCompleter!.isCompleted) {
      _activePlayCompleter!.complete();
    }
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (position != null) {
      this.position = position;
    }

    if (index != null) {
      currentIndex = index;
      _currentIndexController.add(index);
    }

    if (processingState == ProcessingState.completed) {
      processingState = ProcessingState.ready;
    }

    _playbackEventController.add(PlaybackEvent());
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    shuffleModeEnabled = enabled;
    _shuffleController.add(enabled);
  }

  @override
  Future<void> shuffle() async {}

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    loopMode = mode;
    _loopController.add(mode);
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> insertAudioSource(int index, AudioSource audioSource) async {}

  @override
  Future<void> addAudioSource(AudioSource audioSource) async {}

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) async {}

  @override
  Future<void> removeAudioSourceAt(int index) async {}

  @override
  Future<void> dispose() async {
    if (_activePlayCompleter != null && !_activePlayCompleter!.isCompleted) {
      _activePlayCompleter!.complete();
    }
    await _playbackEventController.close();
    await _currentIndexController.close();
    await _playingController.close();
    await _shuffleController.close();
    await _loopController.close();
    await _positionController.close();
  }
}

/// Minimal [MediaBrowseCatalogDelegate] for cold-start skip restoration tests.
class _TestRestoreDelegate implements MediaBrowseCatalogDelegate {
  const _TestRestoreDelegate({required this.onRestore});

  final Future<void> Function() onRestore;

  @override
  Future<List<MediaBrowseNode>> getChildren(String parentNodeId) async =>
      const <MediaBrowseNode>[];

  @override
  Future<void> playFromMediaId(String mediaId) async {}

  @override
  Future<void> onCarAutoResumeRequested() => onRestore();
}
