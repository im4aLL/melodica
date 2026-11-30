import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/melodica_database.dart';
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

  test('shuffle, reorder, and cold-start restore keep the exact effective '
      'queue order', () async {
    controller.playTrack(tracks[0], queue: tracks);
    await settlePlaybackAsync();

    controller.toggleShuffle();
    await settlePlaybackAsync();

    final List<String> shuffledOrder = List<String>.of(session.queueTrackIds);

    expect(shuffledOrder.first, 't1');
    expect(controller.state.queueTrackIds, shuffledOrder);
    expect(controller.state.isShuffleEnabled, isTrue);
    expect(session.activeTrack?.id, 't1');

    controller.reorderUpNext(0, 1);
    await settlePlaybackAsync();

    final List<String> reordered = List<String>.of(session.queueTrackIds);

    expect(reordered, isNot(shuffledOrder));
    expect(controller.state.queueTrackIds, reordered);
    expect(repository.saves.last.queueTrackIds, reordered);
    expect(session.activeTrack?.id, 't1');
    expect(controller.state.isPlaying, isTrue);

    controller.cycleRepeatMode();
    await settlePlaybackAsync();

    controller.seekTo(const Duration(seconds: 30));
    await controller.flushPendingWrites();
    await settlePlaybackAsync();

    final PersistedPlaybackState persisted = repository.stored!;

    expect(persisted.currentTrackId, 't1');
    expect(persisted.queueTrackIds, session.queueTrackIds);
    expect(persisted.position, const Duration(seconds: 30));
    expect(persisted.isShuffleEnabled, isTrue);
    expect(persisted.repeatMode, PlaybackRepeatMode.all);

    final FakeAudioSessionController restoredSession =
        FakeAudioSessionController();
    final RecordingPlaybackStateRepository restoredRepository =
        RecordingPlaybackStateRepository(stored: persisted);
    final MockPlaybackController restoredController =
        MockPlaybackController.live(
          audioSessionController: restoredSession,
          trackRepository: trackRepository,
          playbackStateRepository: restoredRepository,
          tracks: tracks,
          clock: clock.call,
        );
    addTearDown(() async {
      restoredController.dispose();
      await restoredSession.dispose();
    });

    final bool restored =
        await restoredController.restorePersistedPlaybackState();
    await settlePlaybackAsync();

    expect(restored, isTrue);
    expect(restoredSession.lastLoadAutoPlay, isFalse);
    expect(restoredSession.isShuffleEnabled, isTrue);
    // The restored session keeps the persisted effective order verbatim instead
    // of re-randomizing it when shuffle is enabled without a reshuffle.
    expect(restoredSession.effectiveIndices, <int>[0, 1, 2, 3]);
    expect(restoredSession.queueTrackIds, persisted.queueTrackIds);
    expect(restoredController.state.queueTrackIds, persisted.queueTrackIds);
    expect(restoredController.currentTrack?.id, 't1');
    expect(restoredController.state.position, const Duration(seconds: 30));
    expect(restoredController.state.isShuffleEnabled, isTrue);
    expect(restoredController.state.repeatMode, PlaybackRepeatMode.all);
    expect(restoredController.state.isPlaying, isFalse);
    expect(restoredSession.calls, isNot(contains('play')));
  });

  test('in-memory playShuffled starts at the deterministic shuffled first '
      'track', () {
    final MockPlaybackController inMemory = MockPlaybackController(
      tracks: tracks,
    );
    addTearDown(inMemory.dispose);

    final List<Track> expected = List<Track>.of(tracks)
      ..shuffle(math.Random(7));

    inMemory.playShuffled(tracks, random: math.Random(7));

    expect(inMemory.state.currentTrackId, expected.first.id);
    expect(
      inMemory.state.queueTrackIds,
      expected.map((Track track) => track.id).toList(),
    );
    expect(inMemory.state.isShuffleEnabled, isTrue);
    expect(inMemory.state.isPlaying, isTrue);
  });

  test('engine-backed playShuffled starts at the random initial index and '
      'persists the effective order', () async {
    final int expectedInitialIndex = math.Random(42).nextInt(tracks.length);
    final String expectedTrackId = tracks[expectedInitialIndex].id;

    controller.playShuffled(tracks, random: math.Random(42));
    await settlePlaybackAsync();

    expect(session.lastLoadInitialIndex, expectedInitialIndex);
    expect(session.lastLoadAutoPlay, isFalse);
    expect(session.activeTrack?.id, expectedTrackId);
    expect(controller.currentTrack?.id, expectedTrackId);
    expect(controller.state.isShuffleEnabled, isTrue);
    expect(controller.state.isPlaying, isTrue);
    expect(controller.state.queueTrackIds, session.queueTrackIds);
    expect(
      controller.state.queueTrackIds.toSet(),
      tracks.map((Track track) => track.id).toSet(),
    );
    expect(repository.saves.last.queueTrackIds, controller.state.queueTrackIds);
  });
}
