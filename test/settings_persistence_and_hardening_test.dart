import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:just_audio/just_audio.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_bottom_nav_bar.dart';
import 'package:melodica/core/database/app_settings_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/melodica_schema.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/audio_focus_manager.dart';
import 'package:melodica/core/platform/audio_engine/audio_player_adapter.dart';
import 'package:melodica/core/platform/audio_engine/melodica_audio_handler.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/features/downloads/download_save_coordinator.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:melodica/features/downloads/http_audio_downloader.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/settings/settings_screen.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/fake_media_storage_gateway.dart';

/// Builds a playable [Track] fixture for hardening tests.
Track _track(String id, String fileName) {
  return Track(
    id: id,
    fileName: fileName,
    title: 'Track $id',
    artist: 'Artist $id',
    album: 'Album $id',
    duration: const Duration(minutes: 3),
    dateAdded: DateTime(2026, 11, 1),
    contentUri: 'content://media/external/audio/media/$id',
  );
}

/// Builds a [ScannedAudioFile] fixture for MediaStore sync tests.
ScannedAudioFile _scannedFile(int id, String fileName) {
  return ScannedAudioFile(
    mediaStoreId: id,
    contentUri: 'content://media/external/audio/media/$id',
    filePath: '/storage/emulated/0/Music/Melodica/$fileName',
    fileName: fileName,
    fileSizeBytes: 2048,
    dateAdded: DateTime(2026, 11, 1),
    lastModified: DateTime(2026, 11, 2),
    mimeType: 'audio/mpeg',
  );
}

/// [FakeMediaStorageGateway] variant that throws [commitError] during
/// [commitStagedFile] to verify low-storage error handling.
class _ThrowingCommitGateway extends FakeMediaStorageGateway {
  /// Creates a [_ThrowingCommitGateway] throwing [commitError].
  _ThrowingCommitGateway({required this.commitError});

  /// Error thrown when [commitStagedFile] is invoked.
  final Object commitError;

  @override
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  }) async {
    throw commitError;
  }
}

/// Minimal [AudioSessionAdapter] granting focus for decode-recovery unit tests.
class _GrantingFocusAdapter implements AudioSessionAdapter {
  final StreamController<AudioInterruptionEvent> _interruptions =
      StreamController<AudioInterruptionEvent>.broadcast();
  final StreamController<void> _noisy = StreamController<void>.broadcast();
  final StreamController<AudioDevicesChangedEvent> _devices =
      StreamController<AudioDevicesChangedEvent>.broadcast();

  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      _interruptions.stream;

  @override
  Stream<void> get becomingNoisyEventStream => _noisy.stream;

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      _devices.stream;

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {}

  @override
  Future<bool> setActive(bool active) async => true;

  /// Closes internal broadcast stream controllers.
  Future<void> dispose() async {
    await _interruptions.close();
    await _noisy.close();
    await _devices.close();
  }
}

/// Configurable [AudioPlayerAdapter] that can inject load, seek, and play
/// decode errors on specific playlist indices.
class _FaultyAudioPlayerAdapter implements AudioPlayerAdapter {
  final StreamController<PlaybackEvent> _playbackEvents =
      StreamController<PlaybackEvent>.broadcast();
  final StreamController<int?> _currentIndices =
      StreamController<int?>.broadcast();
  final StreamController<bool> _playingEvents =
      StreamController<bool>.broadcast();
  final StreamController<bool> _shuffleEvents =
      StreamController<bool>.broadcast();
  final StreamController<LoopMode> _loopEvents =
      StreamController<LoopMode>.broadcast();
  final StreamController<Duration> _positionEvents =
      StreamController<Duration>.broadcast();

  /// Indices for which [setAudioSources] throws a decode error.
  final Set<int> failingLoadIndices = <int>{};

  /// Indices for which [seek] throws a decode error.
  final Set<int> failingSeekIndices = <int>{};

  /// Indices for which [play] throws a decode error.
  final Set<int> failingPlayIndices = <int>{};

  /// Recorded play invocations.
  int playCalls = 0;

  /// Recorded stop invocations.
  int stopCalls = 0;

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
  Stream<PlaybackEvent> get playbackEventStream => _playbackEvents.stream;

  @override
  Stream<int?> get currentIndexStream => _currentIndices.stream;

  @override
  Stream<bool> get playingStream => _playingEvents.stream;

  @override
  Stream<bool> get shuffleModeEnabledStream => _shuffleEvents.stream;

  @override
  Stream<LoopMode> get loopModeStream => _loopEvents.stream;

  @override
  Stream<Duration> get positionStream => _positionEvents.stream;

  /// Emits a player decode error on [playbackEventStream].
  void emitDecodeError(Object error) {
    _playbackEvents.addError(error, StackTrace.current);
  }

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
    ShuffleOrder? shuffleOrder,
  }) async {
    final int resolvedIndex = initialIndex ?? 0;
    currentIndex = resolvedIndex;
    position = initialPosition ?? Duration.zero;

    if (failingLoadIndices.contains(resolvedIndex)) {
      throw StateError('Corrupted audio header at index $resolvedIndex');
    }

    processingState = ProcessingState.ready;
    return null;
  }

  @override
  Future<void> play() async {
    playCalls++;

    if (currentIndex != null && failingPlayIndices.contains(currentIndex)) {
      playing = false;
      throw StateError('Decoder failed on play at index $currentIndex');
    }

    playing = true;
    _playingEvents.add(true);
  }

  @override
  Future<void> pause() async {
    playing = false;
    _playingEvents.add(false);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    playing = false;
    position = Duration.zero;
    processingState = ProcessingState.idle;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    if (index != null) {
      currentIndex = index;
      _currentIndices.add(index);

      if (failingSeekIndices.contains(index)) {
        playing = false;
        throw StateError('Corrupted audio stream at index $index');
      }
    }

    if (position != null) {
      this.position = position;
    }
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    shuffleModeEnabled = enabled;
  }

  @override
  Future<void> shuffle() async {}

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    loopMode = mode;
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
    await _playbackEvents.close();
    await _currentIndices.close();
    await _playingEvents.close();
    await _shuffleEvents.close();
    await _loopEvents.close();
    await _positionEvents.close();
  }
}

/// Flushes queued microtasks so async recovery callbacks complete.
Future<void> _flushMicrotasks() async {
  for (int i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('Theme persistence & cold-start hydration', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('melodica_theme_persist_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'AppSettingsRepository defaults to dark, round-trips modes, and ignores invalid values',
      () async {
        final String dbPath = p.join(tempDir.path, 'settings.db');
        final MelodicaDatabase firstDb = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
        );
        final AppSettingsRepository firstRepo = AppSettingsRepository(firstDb);

        expect(await firstRepo.loadThemeMode(), ThemeMode.dark);

        await firstRepo.saveThemeMode(ThemeMode.light);
        expect(await firstRepo.loadThemeMode(), ThemeMode.light);

        await firstRepo.saveThemeMode(ThemeMode.system);
        await firstDb.close();

        final MelodicaDatabase secondDb = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
        );
        addTearDown(secondDb.close);
        final AppSettingsRepository secondRepo = AppSettingsRepository(
          secondDb,
        );

        expect(await secondRepo.loadThemeMode(), ThemeMode.system);

        final Database raw = await secondDb.open();
        await raw.update(
          MelodicaSchema.appSettingsTable,
          <String, Object?>{'value': 'corrupted_value'},
          where: 'key = ?',
          whereArgs: const <Object>[AppSettingsRepository.themeModeKey],
        );
        expect(await secondRepo.loadThemeMode(), ThemeMode.dark);
      },
    );

    testWidgets(
      'persists theme selection from Settings and hydrates light theme on first cold-start frame without flash',
      (WidgetTester tester) async {
        final String dbPath = p.join(tempDir.path, 'cold_start_theme.db');
        final MelodicaDatabase firstDb = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
        );
        final AppSettingsRepository firstRepo = AppSettingsRepository(firstDb);

        await tester.pumpWidget(MelodicaApp(settingsRepository: firstRepo));
        expect(
          Theme.of(tester.element(find.byType(MelodicaBottomNavBar))).brightness,
          Brightness.dark,
        );

        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('theme_mode_light')));
        await tester.pumpAndSettle();

        await tester.runAsync(() async {
          expect(await firstRepo.loadThemeMode(), ThemeMode.light);
          await firstDb.close();
        });

        final MelodicaDatabase secondDb = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
        );
        addTearDown(secondDb.close);
        final AppSettingsRepository secondRepo = AppSettingsRepository(
          secondDb,
        );
        final ThemeMode hydratedMode = (await tester.runAsync(
          secondRepo.loadThemeMode,
        ))!;
        expect(hydratedMode, ThemeMode.light);

        // Mount fresh app with hydrated mode: the very first frame (no settle)
        // must already render Brightness.light with zero dark/light flash.
        await tester.pumpWidget(
          MelodicaApp(
            key: const ValueKey<String>('cold_restart'),
            settingsRepository: secondRepo,
            initialThemeMode: hydratedMode,
          ),
        );

        expect(
          Theme.of(tester.element(find.byType(MelodicaBottomNavBar))).brightness,
          Brightness.light,
        );
      },
    );
  });

  group('Live Settings rescan, external deletions & permission revocation', () {
    late MelodicaDatabase database;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;
    late FakeMediaStorageGateway gateway;
    late FakeAudioSessionController audioSession;
    late MockPlaybackController playbackController;
    late LibraryController libraryController;

    setUp(() {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      trackRepository = TrackRepository(database);
      playlistRepository = PlaylistRepository(database);
      gateway = FakeMediaStorageGateway(
        permissionStatus: MediaPermissionStatus.granted,
        files: <ScannedAudioFile>[
          _scannedFile(1, '01_aurora.mp3'),
          _scannedFile(2, '02_midnight.flac'),
        ],
      );
      audioSession = FakeAudioSessionController();
      playbackController = MockPlaybackController.live(
        audioSessionController: audioSession,
        trackRepository: trackRepository,
        playlistRepository: playlistRepository,
      );
      libraryController = LibraryController(
        mediaStorageGateway: gateway,
        syncService: LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
        ),
        trackRepository: trackRepository,
        playlistRepository: playlistRepository,
        playbackController: playbackController,
      );
    });

    tearDown(() async {
      libraryController.dispose();
      playbackController.dispose();
      await audioSession.dispose();
      await database.close();
    });

    testWidgets(
      'Settings shows live track count and updates immediately after Rescan Library',
      (WidgetTester tester) async {
        await tester.runAsync(() => libraryController.initializeAndSync());

        await tester.pumpWidget(
          MelodicaApp(
            playbackController: playbackController,
            libraryController: libraryController,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();

        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(find.text('2 tracks'), findsOneWidget);
        expect(find.text('PHASE 1 PREVIEW'), findsNothing);

        // Externally add a new audio file to Music/Melodica/.
        gateway.files.add(_scannedFile(3, '03_solstice.opus'));

        await tester.runAsync(() async {
          await tester.tap(
            find.byKey(const ValueKey<String>('settings_rescan_library_row')),
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();

        expect(find.text('3 tracks'), findsOneWidget);
        expect(
          find.text('Scanned Music/Melodica/ - 3 local tracks'),
          findsOneWidget,
        );
        expect(
          find.text('Up to date with Music/Melodica/'),
          findsOneWidget,
        );
      },
    );

    test(
      'refreshPermissionOnResume reconciles externally deleted and renamed files mid-session',
      () async {
        await libraryController.initializeAndSync();
        expect(playbackController.tracks.length, 2);

        final Track firstTrack = playbackController.tracks.firstWhere(
          (Track t) => t.mediaStoreId == 1,
        );
        final Track secondTrack = playbackController.tracks.firstWhere(
          (Track t) => t.mediaStoreId == 2,
        );

        await playlistRepository.createPlaylist(
          id: 'pl_drive',
          name: 'Drive',
          initialTrackIds: <String>[firstTrack.id, secondTrack.id],
        );
        playbackController.playTrack(
          firstTrack,
          queue: <Track>[firstTrack, secondTrack],
        );
        await _flushMicrotasks();

        // Simulate external deletion of track 1 and external rename of track 2
        // while the app was backgrounded.
        gateway.files
          ..clear()
          ..add(_scannedFile(2, '02_midnight_remastered.flac'));

        await libraryController.refreshPermissionOnResume();
        await _flushMicrotasks();

        expect(playbackController.tracks.length, 1);
        expect(
          playbackController.tracks.single.fileName,
          '02_midnight_remastered.flac',
        );
        expect(
          playbackController.tracks.single.title,
          '02_midnight_remastered',
        );
        expect(playbackController.state.queueTrackIds, <String>[
          secondTrack.id,
        ]);

        final List<String> playlistTracks =
            (await playlistRepository.getPlaylistById('pl_drive'))!.trackIds;
        expect(playlistTracks, <String>[secondTrack.id]);
      },
    );

    testWidgets(
      'permission revocation while backgrounded pauses playback and shows permission screen on resume',
      (WidgetTester tester) async {
        await tester.runAsync(() async {
          await libraryController.initializeAndSync();
          playbackController.playTrack(
            playbackController.tracks.first,
            queue: playbackController.tracks,
          );
          await _flushMicrotasks();
        });
        expect(playbackController.state.isPlaying, isTrue);

        await tester.pumpWidget(
          MelodicaApp(
            playbackController: playbackController,
            libraryController: libraryController,
          ),
        );
        await tester.pumpAndSettle();

        // Revoke permission while app is backgrounded, then resume.
        gateway.permissionStatus = MediaPermissionStatus.permanentlyDenied;
        await tester.runAsync(() async {
          await libraryController.refreshPermissionOnResume();
          await _flushMicrotasks();
        });
        await tester.pumpAndSettle();

        expect(playbackController.state.isPlaying, isFalse);
        expect(find.text('Permission Permanently Denied'), findsOneWidget);
        expect(find.text('Open App Settings'), findsOneWidget);
      },
    );
  });

  group('Corrupted audio playback error recovery & auto-advance', () {
    late _FaultyAudioPlayerAdapter player;
    late _GrantingFocusAdapter focusAdapter;
    late List<AudioPlaybackFailure> failures;
    late MelodicaAudioHandler handler;
    late List<Track> tracks;

    setUp(() async {
      player = _FaultyAudioPlayerAdapter();
      focusAdapter = _GrantingFocusAdapter();
      failures = <AudioPlaybackFailure>[];
      handler = MelodicaAudioHandler(
        player: player,
        sessionAdapter: focusAdapter,
        onPlaybackFailure: failures.add,
      );
      await handler.initializeFocus();
      tracks = <Track>[
        _track('t1', 'corrupt_1.mp3'),
        _track('t2', 'corrupt_2.mp3'),
        _track('t3', 'healthy_3.mp3'),
      ];
    });

    tearDown(() async {
      await handler.dispose();
      await focusAdapter.dispose();
    });

    test(
      'advances and resumes playback when active track emits a decode error',
      () async {
        await handler.loadTracks(tracks, autoPlay: true);
        expect(player.playing, isTrue);

        // Simulate decoder dropping playback state on decode error.
        player.emitDecodeError(StateError('ExoPlayer decode error'));
        await _flushMicrotasks();

        expect(failures.length, 1);
        expect(failures.single.trackId, 't1');
        expect(player.currentIndex, 1);
        expect(player.playing, isTrue);
      },
    );

    test(
      'cascades cleanly across consecutive corrupted tracks when seek throws',
      () async {
        await handler.loadTracks(tracks, autoPlay: true);
        player.failingSeekIndices.add(1);

        player.emitDecodeError(StateError('corrupted frame'));
        await _flushMicrotasks();

        expect(failures.length, 2);
        expect(failures[0].trackId, 't1');
        expect(failures[1].trackId, 't2');
        expect(player.currentIndex, 2);
        expect(player.playing, isTrue);
        expect(player.stopCalls, 0);
      },
    );

    test(
      'recovers when initial loadTracks(autoPlay: true) hits corrupted files and starts first healthy track',
      () async {
        player.failingLoadIndices.addAll(<int>{0, 1});

        await handler.loadTracks(tracks, initialIndex: 0, autoPlay: true);

        expect(failures.length, 2);
        expect(failures[0].trackId, 't1');
        expect(failures[1].trackId, 't2');
        expect(player.currentIndex, 2);
        expect(player.playing, isTrue);
        expect(handler.mediaItem.value?.id, 't3');
      },
    );

    test(
      'stops cleanly when every track fails initial load with autoPlay: true',
      () async {
        player.failingLoadIndices.addAll(<int>{0, 1, 2});

        await handler.loadTracks(tracks, initialIndex: 0, autoPlay: true);

        expect(failures.length, 3);
        expect(player.stopCalls, 1);
        expect(handler.loadedTracks, isEmpty);
      },
    );

    test(
      'catches play() decode error and advances to next track without crashing',
      () async {
        player.failingPlayIndices.add(0);

        await handler.loadTracks(tracks, initialIndex: 0, autoPlay: true);
        await _flushMicrotasks();

        expect(failures.length, 1);
        expect(failures.single.trackId, 't1');
        expect(player.currentIndex, 1);
        expect(player.playing, isTrue);
      },
    );
  });

  group('Download network drop & low-storage hardening', () {
    late Directory stagingDir;
    late HttpServer server;

    setUp(() async {
      stagingDir = await Directory.systemTemp.createTemp(
        'melodica_dl_hardening_',
      );
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    tearDown(() async {
      await server.close(force: true);

      if (stagingDir.existsSync()) {
        await stagingDir.delete(recursive: true);
      }
    });

    test(
      'mid-stream network drop fails cleanly and deletes partial staging file',
      () async {
        server.listen((HttpRequest request) async {
          final HttpResponse response = request.response;
          response.headers.contentType = ContentType('audio', 'mpeg');
          response.contentLength = 64 * 1024;
          response.add(List<int>.filled(4096, 7));
          await response.flush();
          final Socket socket = await response.detachSocket(writeHeaders: false);
          socket.destroy();
        });

        final DownloadStagingStore stagingStore = DownloadStagingStore(
          stagingDirectoryResolver: () async => stagingDir,
        );
        final HttpAudioDownloader downloader = HttpAudioDownloader(
          stagingStore: stagingStore,
          progressThrottleInterval: Duration.zero,
        );

        final HttpAudioDownloadResult result = await downloader.download(
          downloadId: 'dl_drop',
          url: 'http://${server.address.host}:${server.port}/dropped.mp3',
          cancelToken: AudioDownloadCancelToken(),
          onProgress: ({
            required double progress,
            required int bytesReceived,
            required int? totalBytes,
            required String suggestedFileName,
            required String? stagingPath,
          }) {},
        );

        expect(result.isCompleted, isFalse);
        expect(result.isCancelled, isFalse);
        expect(result.errorMessage, isNotNull);
        expect(stagingDir.listSync(), isEmpty);
      },
    );

    test(
      'DownloadSaveCoordinator surfaces actionable message on FileSystemException ENOSPC and keeps staging file',
      () async {
        final File stagedFile = File(p.join(stagingDir.path, 'staged.mp3'));
        await stagedFile.writeAsBytes(List<int>.filled(256, 1));

        final _ThrowingCommitGateway gateway = _ThrowingCommitGateway(
          commitError: const FileSystemException(
            'Write failed',
            '/Music/Melodica/staged.mp3',
            OSError('No space left on device', 28),
          ),
        );

        final DownloadSaveCoordinator coordinator = DownloadSaveCoordinator(
          mediaStorageGateway: gateway,
        );

        final DownloadItem item = DownloadItem(
          id: 'dl_enospc',
          url: 'https://cdn.example.com/staged.mp3',
          status: DownloadStatus.readyToSave,
          stagingPath: stagedFile.path,
          suggestedFileName: 'staged.mp3',
          progress: 1.0,
          bytesReceived: 256,
          totalBytes: 256,
          createdAt: DateTime(2026, 11, 1),
        );

        final DownloadSaveResult result = await coordinator.commitToLibrary(
          item,
          title: 'Staged Track',
          artist: 'Artist',
          album: 'Album',
          fileName: 'staged.mp3',
        );

        expect(result.isSuccess, isFalse);
        expect(result.errorMessage, contains('Not enough storage space'));
        expect(stagedFile.existsSync(), isTrue);
      },
    );
  });
}
