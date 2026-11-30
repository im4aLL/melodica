import 'package:flutter_test/flutter_test.dart';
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

void main() {
  late MelodicaDatabase database;
  late TrackRepository trackRepository;
  late PlaybackStateRepository playbackStateRepository;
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
    playbackStateRepository = PlaybackStateRepository(database);
    session = FakeAudioSessionController();
    clock = FakeClock(DateTime(2026, 2, 2, 10, 30));
    tracks = <Track>[
      buildTestTrack(id: 't1', title: 'First'),
      buildTestTrack(id: 't2', title: 'Second'),
    ];
    await trackRepository.upsertTracks(tracks);
    controller = MockPlaybackController.live(
      audioSessionController: session,
      trackRepository: trackRepository,
      playbackStateRepository: playbackStateRepository,
      tracks: tracks,
      clock: clock.call,
    );
  });

  tearDown(() async {
    controller.dispose();
    await session.dispose();
    await database.close();
  });

  /// Lets engine events reach the controller, then awaits both SQLite write
  /// chains (playback state and play history) without polling.
  Future<void> flushPlayback() async {
    await settlePlaybackAsync();
    await controller.flushPendingWrites();
    await settlePlaybackAsync();
  }

  test('records exactly one play at the injected clock instant and persists '
      'the queue', () async {
    controller.playTrack(tracks[0], queue: tracks);
    await flushPlayback();

    final Track? played = await trackRepository.getTrackById('t1');

    expect(played?.playCount, 1);
    expect(played?.lastPlayedAt, clock.current);

    final PersistedPlaybackState? persisted =
        await playbackStateRepository.loadPlaybackState();

    expect(persisted, isNotNull);
    expect(persisted!.currentTrackId, 't1');
    expect(persisted.queueTrackIds, <String>['t1', 't2']);
    expect(persisted.position, Duration.zero);
  });

  test('pause, resume, and duplicate playing events do not double count or '
      'change lastPlayedAt', () async {
    controller.playTrack(tracks[0], queue: tracks);
    await flushPlayback();

    final Track? first = await trackRepository.getTrackById('t1');
    final DateTime? firstPlayedAt = first?.lastPlayedAt;

    expect(first?.playCount, 1);
    expect(firstPlayedAt, clock.current);

    clock.advance(const Duration(minutes: 5));
    controller.togglePlayPause();
    await flushPlayback();

    Track? current = await trackRepository.getTrackById('t1');
    expect(current?.playCount, 1);
    expect(current?.lastPlayedAt, firstPlayedAt);

    clock.advance(const Duration(minutes: 5));
    controller.togglePlayPause();
    await flushPlayback();

    current = await trackRepository.getTrackById('t1');
    expect(current?.playCount, 1);
    expect(current?.lastPlayedAt, firstPlayedAt);

    // A gapless/duplicate engine event for the same playing track must not
    // increment play_count again.
    session.emitState(
      buildPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: <String>['t1', 't2'],
        isPlaying: true,
      ),
    );
    await flushPlayback();

    current = await trackRepository.getTrackById('t1');
    expect(current?.playCount, 1);
    expect(current?.lastPlayedAt, firstPlayedAt);
  });

  test('advancing to a new track counts it exactly once', () async {
    controller.playTrack(tracks[0], queue: tracks);
    await flushPlayback();

    final Track? first = await trackRepository.getTrackById('t1');
    expect(first?.playCount, 1);

    clock.advance(const Duration(minutes: 1));
    controller.nextTrack();
    await flushPlayback();

    final Track? second = await trackRepository.getTrackById('t2');
    expect(second?.playCount, 1);
    expect(second?.lastPlayedAt, clock.current);

    controller.togglePlayPause();
    await flushPlayback();

    final Track? stableSecond = await trackRepository.getTrackById('t2');
    expect(stableSecond?.playCount, 1);
    expect((await trackRepository.getTrackById('t1'))?.playCount, 1);
  });

  test('returning to an already played track counts the replay again',
      () async {
    controller.playTrack(tracks[0], queue: tracks);
    await flushPlayback();

    clock.advance(const Duration(minutes: 1));
    controller.nextTrack();
    await flushPlayback();

    clock.advance(const Duration(minutes: 1));
    controller.playTrack(tracks[0]);
    await flushPlayback();

    final Track? replayed = await trackRepository.getTrackById('t1');

    expect(replayed?.playCount, 2);
    expect(replayed?.lastPlayedAt, clock.current);
    expect(controller.currentTrack?.id, 't1');
  });
}
