import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playback_state_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/playback_async_helpers.dart';
import 'support/playback_test_fixtures.dart';
import 'support/recording_playback_state_repository.dart';

void main() {
  late MelodicaDatabase database;
  late TrackRepository trackRepository;
  late RecordingPlaybackStateRepository repository;
  late FakeAudioSessionController session;
  late FakeClock clock;
  late MockPlaybackController controller;
  late List<Track> tracks;

  setUp(() async {
    sqfliteFfiInit();
    database = MelodicaDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.open();

    trackRepository = TrackRepository(database);
    repository = RecordingPlaybackStateRepository();
    session = FakeAudioSessionController();
    clock = FakeClock();
    tracks = <Track>[
      buildTestTrack(id: 't1'),
      buildTestTrack(id: 't2'),
      buildTestTrack(id: 't3'),
      buildTestTrack(id: 't4'),
      buildTestTrack(id: 't5'),
    ];
    await trackRepository.upsertTracks(tracks);
    controller = MockPlaybackController.live(
      audioSessionController: session,
      trackRepository: trackRepository,
      playbackStateRepository: repository,
      tracks: tracks,
      clock: clock.call,
    );
  });

  tearDown(() async {
    controller.dispose();
    await session.dispose();
    await database.close();
  });

  group('live persistence triggers', () {
    test('persists on playTrack, pause, and track change', () async {
      controller.playTrack(tracks[0], queue: tracks);
      await settlePlaybackAsync();

      expect(session.loadQueueCount, 1);
      expect(repository.saves.length, 1);
      expect(repository.saves.last.currentTrackId, 't1');
      expect(repository.saves.last.queueTrackIds, <String>[
        't1',
        't2',
        't3',
        't4',
        't5',
      ]);
      expect(repository.saves.last.position, Duration.zero);
      expect(repository.saves.last.isShuffleEnabled, isFalse);
      expect(repository.saves.last.repeatMode, PlaybackRepeatMode.off);

      session.emitPosition(const Duration(seconds: 30));
      await settlePlaybackAsync();
      expect(controller.state.position, const Duration(seconds: 30));

      controller.togglePlayPause();
      await settlePlaybackAsync();

      expect(session.calls, contains('pause'));
      expect(repository.saves.length, 2);
      expect(repository.saves.last.currentTrackId, 't1');
      expect(repository.saves.last.position, const Duration(seconds: 30));
      expect(controller.state.isPlaying, isFalse);

      controller.nextTrack();
      await settlePlaybackAsync();

      expect(session.calls, contains('skipToNext'));
      expect(repository.saves.length, 3);
      expect(repository.saves.last.currentTrackId, 't2');
      expect(repository.saves.last.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
    });

    test('persists playNext, addToQueue, reorderUpNext, and removeUpNextAt',
        () async {
      controller.playTrack(tracks[0], queue: <Track>[
        tracks[0],
        tracks[1],
        tracks[2],
      ]);
      await settlePlaybackAsync();
      expect(repository.saves.length, 1);

      controller.playNext(tracks[3]);
      await settlePlaybackAsync();

      expect(session.queueTrackIds, <String>['t1', 't4', 't2', 't3']);
      expect(repository.saves.length, 2);
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't4', 't2', 't3'],
      );
      expect(repository.saves.last.currentTrackId, 't1');

      controller.addToQueue(tracks[4]);
      await settlePlaybackAsync();

      expect(
        session.queueTrackIds,
        <String>['t1', 't4', 't2', 't3', 't5'],
      );
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't4', 't2', 't3', 't5'],
      );

      controller.reorderUpNext(1, 2);
      await settlePlaybackAsync();

      expect(session.calls, contains('reorderQueueItem:2:3'));
      expect(
        session.queueTrackIds,
        <String>['t1', 't4', 't3', 't2', 't5'],
      );
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't4', 't3', 't2', 't5'],
      );

      controller.removeUpNextAt(0);
      await settlePlaybackAsync();

      expect(session.calls, contains('removeQueueItemAt:1'));
      expect(session.queueTrackIds, <String>['t1', 't3', 't2', 't5']);
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't3', 't2', 't5'],
      );
      expect(repository.saves.last.currentTrackId, 't1');
    });

    test('persists shuffle, repeat, and forced seek snapshots', () async {
      controller.playTrack(tracks[0], queue: <Track>[tracks[0], tracks[1]]);
      await settlePlaybackAsync();

      controller.toggleShuffle();
      await settlePlaybackAsync();
      expect(session.isShuffleEnabled, isTrue);
      expect(repository.saves.last.isShuffleEnabled, isTrue);

      controller.cycleRepeatMode();
      await settlePlaybackAsync();
      expect(session.repeatMode, PlaybackRepeatMode.all);
      expect(repository.saves.last.repeatMode, PlaybackRepeatMode.all);

      controller.seekTo(const Duration(seconds: 42));
      await settlePlaybackAsync();

      expect(session.calls, contains('seekTo:42000'));
      expect(repository.saves.last.position, const Duration(seconds: 42));
      expect(repository.saves.last.currentTrackId, 't1');
    });

    test('creates no persisted row while idle', () async {
      await settlePlaybackAsync();

      expect(session.calls, isEmpty);
      expect(repository.saves, isEmpty);
      expect(repository.loadCount, 0);

      await controller.persistPlaybackStateNow();
      await settlePlaybackAsync();

      expect(repository.saves, isEmpty);
      expect(
        await PlaybackStateRepository(database).loadPlaybackState(),
        isNull,
      );
    });

    testWidgets('persists on app lifecycle pause through MelodicaShell', (
      WidgetTester tester,
    ) async {
      addTearDown(() => resumeFromPaused(tester));

      await tester.pumpWidget(
        MelodicaApp(playbackController: controller),
      );
      await tester.pumpAndSettle();

      controller.playTrack(tracks[0], queue: <Track>[tracks[0], tracks[1]]);
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);

      session.emitPosition(const Duration(seconds: 55));
      await tester.pump();
      expect(controller.state.position, const Duration(seconds: 55));

      final int savesBeforePause = repository.saves.length;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await settlePlaybackWidget(tester);

      expect(repository.saves.length, savesBeforePause + 1);
      expect(repository.saves.last.currentTrackId, 't1');
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't2'],
      );
      expect(repository.saves.last.position, const Duration(seconds: 55));

      resumeFromPaused(tester);
      await tester.pumpAndSettle();
    });
  });

  group('live cold start restore', () {
    test('restores the exact saved session without auto-play or a redundant '
        'write', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 30),
        isShuffleEnabled: true,
        repeatMode: PlaybackRepeatMode.all,
        updatedAt: DateTime(2026, 1, 1),
      );

      final bool restored = await controller.restorePersistedPlaybackState();
      await settlePlaybackAsync();

      expect(restored, isTrue);
      expect(session.loadQueueCount, 1);
      expect(session.lastLoadAutoPlay, isFalse);
      expect(session.lastLoadInitialIndex, 1);
      expect(
        session.lastLoadInitialPosition,
        const Duration(seconds: 30),
      );
      expect(session.calls, isNot(contains('play')));
      expect(controller.currentTrack?.id, 't2');
      expect(controller.state.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(controller.state.position, const Duration(seconds: 30));
      expect(controller.state.isPlaying, isFalse);
      expect(controller.state.isShuffleEnabled, isTrue);
      expect(controller.state.repeatMode, PlaybackRepeatMode.all);
      expect(repository.saves, isEmpty);
    });

    test('advances past a deleted active track and saves the pruned queue',
        () async {
      await trackRepository.deleteTrack('t2');
      controller.replaceLibrary(
        tracks: <Track>[
          buildTestTrack(id: 't1'),
          buildTestTrack(id: 't3'),
        ],
      );
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 30),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );

      final bool restored = await controller.restorePersistedPlaybackState();
      await settlePlaybackAsync();

      expect(restored, isTrue);
      expect(session.lastLoadInitialIndex, 1);
      expect(session.lastLoadInitialPosition, Duration.zero);
      expect(controller.currentTrack?.id, 't3');
      expect(controller.state.queueTrackIds, <String>['t1', 't3']);
      expect(controller.state.position, Duration.zero);
      expect(repository.saves.length, 1);
      expect(repository.saves.single.currentTrackId, 't3');
      expect(repository.saves.single.queueTrackIds, <String>['t1', 't3']);
    });

    test('clears persisted state when every saved track was deleted',
        () async {
      await trackRepository.deleteTracksByIds(
        tracks.map((Track t) => t.id),
      );
      controller.replaceLibrary(tracks: const <Track>[]);
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: const <String>['t1', 't2'],
        position: const Duration(seconds: 30),
        isShuffleEnabled: true,
        repeatMode: PlaybackRepeatMode.one,
        updatedAt: DateTime(2026, 1, 1),
      );

      final bool restored = await controller.restorePersistedPlaybackState();
      await settlePlaybackAsync();

      expect(restored, isFalse);
      expect(session.loadQueueCount, 0);
      expect(repository.saves, isEmpty);
      expect(repository.clearCount, 1);
      expect(repository.stored, isNull);
      expect(controller.state.currentTrackId, isNull);
    });

    test('skips restore when the controller already has an active session',
        () async {
      controller.playTrack(tracks[0], queue: <Track>[tracks[0], tracks[1]]);
      await settlePlaybackAsync();
      final int savesBeforeRestore = repository.saves.length;

      repository.stored = PersistedPlaybackState(
        currentTrackId: 't4',
        queueTrackIds: const <String>['t4', 't5'],
        position: const Duration(seconds: 30),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );

      final bool restored = await controller.restorePersistedPlaybackState();
      await settlePlaybackAsync();

      expect(restored, isFalse);
      expect(repository.loadCount, 0);
      expect(session.loadQueueCount, 1);
      expect(controller.currentTrack?.id, 't1');
      expect(repository.saves.length, savesBeforeRestore);
    });

    test('resolves persisted tracks from the repository when the in-memory '
        'library starts empty', () async {
      controller.dispose();
      controller = MockPlaybackController.live(
        audioSessionController: session,
        trackRepository: trackRepository,
        playbackStateRepository: repository,
        tracks: const <Track>[],
        clock: clock.call,
      );
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2'],
        position: const Duration(seconds: 18),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );

      expect(controller.tracks, isEmpty);

      final bool restored = await controller.restorePersistedPlaybackState();
      await settlePlaybackAsync();

      expect(restored, isTrue);
      expect(controller.tracks.map((Track t) => t.id), <String>['t1', 't2']);
      expect(controller.currentTrack?.id, 't2');
      expect(controller.state.queueTrackIds, <String>['t1', 't2']);
      expect(session.queueTrackIds, <String>['t1', 't2']);
      expect(session.lastLoadInitialIndex, 1);
      expect(session.lastLoadInitialPosition, const Duration(seconds: 18));
      expect(session.lastLoadAutoPlay, isFalse);
    });
  });
}
