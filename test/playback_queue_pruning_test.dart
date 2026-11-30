import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/playback_async_helpers.dart';
import 'support/playback_test_fixtures.dart';
import 'support/recording_playback_state_repository.dart';

/// Builds an in-memory controller with [tracks] and an explicit queue state.
MockPlaybackController _buildInMemoryController({
  required List<Track> tracks,
  required String? currentTrackId,
  required List<String> queueTrackIds,
  Duration position = Duration.zero,
  bool isPlaying = true,
  List<Playlist> playlists = const <Playlist>[],
}) {
  return MockPlaybackController(
    tracks: tracks,
    playlists: playlists,
    initialState: buildPlaybackState(
      currentTrackId: currentTrackId,
      queueTrackIds: queueTrackIds,
      position: position,
      isPlaying: isPlaying,
    ),
  );
}

/// Builds an ordered list of playlists referencing [trackIds].
Playlist _buildPlaylist(String id, List<String> trackIds) {
  return Playlist(
    id: id,
    name: 'Playlist $id',
    trackIds: List<String>.unmodifiable(trackIds),
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('in-memory removeTrack', () {
    late List<Track> tracks;

    setUp(() {
      tracks = <Track>[
        buildTestTrack(id: 't1'),
        buildTestTrack(id: 't2'),
        buildTestTrack(id: 't3'),
      ];
    });

    test('deleting the active middle track advances to the surviving track at '
        'the removed index', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.removeTrack('t2');

      expect(controller.state.currentTrackId, 't3');
      expect(controller.state.queueTrackIds, <String>['t1', 't3']);
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
      expect(
        controller.tracks.map((Track track) => track.id).toList(),
        <String>['t1', 't3'],
      );
    });

    test('deleting the active last track with no later survivor falls back to '
        'index zero', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't3',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.removeTrack('t3');

      expect(controller.state.currentTrackId, 't1');
      expect(controller.state.queueTrackIds, <String>['t1', 't2']);
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
    });

    test('deleting the last remaining track clears the queue and stops', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: <Track>[tracks.first],
        currentTrackId: 't1',
        queueTrackIds: <String>['t1'],
        position: const Duration(seconds: 12),
      );
      addTearDown(controller.dispose);

      controller.removeTrack('t1');

      expect(controller.state.currentTrackId, isNull);
      expect(controller.state.queueTrackIds, isEmpty);
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isFalse);
      expect(controller.currentTrack, isNull);
    });

    test('deleting a non-active track keeps the current track and position',
        () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.removeTrack('t1');

      expect(controller.state.currentTrackId, 't2');
      expect(controller.state.queueTrackIds, <String>['t2', 't3']);
      expect(controller.state.position, const Duration(seconds: 45));
      expect(controller.state.isPlaying, isTrue);
    });

    test('prunes the deleted track from user playlists', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't1',
        queueTrackIds: <String>['t1', 't2', 't3'],
        playlists: <Playlist>[
          _buildPlaylist('pl_1', <String>['t1', 't2', 't3']),
        ],
      );
      addTearDown(controller.dispose);

      controller.removeTrack('t2');

      expect(
        controller.catalog.userPlaylists.single.trackIds,
        <String>['t1', 't3'],
      );
    });
  });

  group('engine-backed removeTrack', () {
    late MelodicaDatabase database;
    late TrackRepository trackRepository;
    late RecordingPlaybackStateRepository repository;
    late FakeAudioSessionController session;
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
      tracks = <Track>[
        buildTestTrack(id: 't1'),
        buildTestTrack(id: 't2'),
        buildTestTrack(id: 't3'),
      ];
      controller = MockPlaybackController.live(
        audioSessionController: session,
        trackRepository: trackRepository,
        playbackStateRepository: repository,
        tracks: tracks,
        clock: FakeClock().call,
      );
    });

    tearDown(() async {
      controller.dispose();
      await session.dispose();
      await database.close();
    });

    test('removes the active item from the engine queue and advances cleanly',
        () async {
      controller.playTrack(tracks[1], queue: tracks);
      await settlePlaybackAsync();
      expect(controller.currentTrack?.id, 't2');

      await controller.removeTrack('t2');
      await settlePlaybackAsync();

      expect(session.calls, contains('removeQueueItemAt:1'));
      expect(session.queueTrackIds, <String>['t1', 't3']);
      expect(controller.currentTrack?.id, 't3');
      expect(controller.state.queueTrackIds, <String>['t1', 't3']);
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
      expect(repository.saves.last.currentTrackId, 't3');
      expect(repository.saves.last.queueTrackIds, <String>['t1', 't3']);
      expect(
        controller.tracks.map((Track track) => track.id).toList(),
        <String>['t1', 't3'],
      );
    });
  });

  group('in-memory replaceLibrary pruning', () {
    late List<Track> tracks;

    setUp(() {
      tracks = <Track>[
        buildTestTrack(id: 't1'),
        buildTestTrack(id: 't2'),
        buildTestTrack(id: 't3'),
      ];
    });

    test('keeps the active track when it survives', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.replaceLibrary(tracks: <Track>[tracks[0], tracks[1]]);

      expect(controller.state.queueTrackIds, <String>['t1', 't2']);
      expect(controller.state.currentTrackId, 't2');
      expect(controller.state.position, const Duration(seconds: 45));
      expect(controller.state.isPlaying, isTrue);
    });

    test('advances to the first surviving track at zero when the active track '
        'is missing', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.replaceLibrary(tracks: <Track>[tracks[0], tracks[2]]);

      expect(controller.state.queueTrackIds, <String>['t1', 't3']);
      expect(controller.state.currentTrackId, 't1');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
    });

    test('clears the queue and stops when every queued track is gone', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.replaceLibrary(tracks: const <Track>[]);

      expect(controller.state.queueTrackIds, isEmpty);
      expect(controller.state.currentTrackId, isNull);
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isFalse);
    });

    test('removedTrackIds prunes only explicit ids, so a transiently partial '
        'track list never drops queued items', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.replaceLibrary(
        tracks: <Track>[tracks[0], tracks[1]],
        removedTrackIds: const <String>{},
      );

      expect(controller.state.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(controller.state.currentTrackId, 't2');
      expect(controller.state.position, const Duration(seconds: 45));
    });

    test('removedTrackIds advances when the active track is explicitly '
        'removed', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.replaceLibrary(
        tracks: <Track>[tracks[0], tracks[2]],
        removedTrackIds: const <String>{'t2'},
      );

      expect(controller.state.queueTrackIds, <String>['t1', 't3']);
      expect(controller.state.currentTrackId, 't1');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
    });

    test('removedTrackIds clears and stops when every queued id is explicitly '
        'removed', () {
      final MockPlaybackController controller = _buildInMemoryController(
        tracks: tracks,
        currentTrackId: 't2',
        queueTrackIds: <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
      );
      addTearDown(controller.dispose);

      controller.replaceLibrary(
        tracks: const <Track>[],
        removedTrackIds: const <String>{'t1', 't2', 't3'},
      );

      expect(controller.state.queueTrackIds, isEmpty);
      expect(controller.state.currentTrackId, isNull);
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isFalse);
    });
  });

  group('engine-backed replaceLibrary pruning', () {
    late MelodicaDatabase database;
    late TrackRepository trackRepository;
    late RecordingPlaybackStateRepository repository;
    late FakeAudioSessionController session;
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
      tracks = <Track>[
        buildTestTrack(id: 't1'),
        buildTestTrack(id: 't2'),
        buildTestTrack(id: 't3'),
        buildTestTrack(id: 't4'),
      ];
      controller = MockPlaybackController.live(
        audioSessionController: session,
        trackRepository: trackRepository,
        playbackStateRepository: repository,
        tracks: tracks,
        clock: FakeClock().call,
      );
    });

    tearDown(() async {
      controller.dispose();
      await session.dispose();
      await database.close();
    });

    test('removes missing queue indices in descending order and keeps the '
        'pruned live queue', () async {
      controller.playTrack(tracks[1], queue: tracks);
      await settlePlaybackAsync();
      controller.seekTo(const Duration(seconds: 30));
      await settlePlaybackAsync();
      expect(controller.currentTrack?.id, 't2');

      controller.replaceLibrary(tracks: <Track>[tracks[1], tracks[3]]);
      await settlePlaybackAsync();

      expect(
        session.calls
            .where((String call) => call.startsWith('removeQueueItemAt'))
            .toList(),
        <String>['removeQueueItemAt:2', 'removeQueueItemAt:0'],
      );
      expect(session.queueTrackIds, <String>['t2', 't4']);
      expect(controller.state.queueTrackIds, <String>['t2', 't4']);
      expect(controller.currentTrack?.id, 't2');
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t2', 't4'],
      );
    });

    test('removedTrackIds ignores a transiently partial track list and keeps '
        'the engine queue intact', () async {
      controller.playTrack(tracks[0], queue: tracks);
      await settlePlaybackAsync();
      expect(session.queueTrackIds, <String>['t1', 't2', 't3', 't4']);

      controller.replaceLibrary(
        tracks: <Track>[tracks[0], tracks[1], tracks[2]],
        removedTrackIds: const <String>{},
      );
      await settlePlaybackAsync();

      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        isEmpty,
      );
      expect(session.queueTrackIds, <String>['t1', 't2', 't3', 't4']);
      expect(
        controller.state.queueTrackIds,
        <String>['t1', 't2', 't3', 't4'],
      );
    });

    test('removedTrackIds removes an explicitly deleted active track and '
        'advances cleanly', () async {
      controller.playTrack(tracks[1], queue: tracks);
      await settlePlaybackAsync();
      expect(controller.currentTrack?.id, 't2');

      controller.replaceLibrary(
        tracks: <Track>[tracks[0], tracks[2], tracks[3]],
        removedTrackIds: const <String>{'t2'},
      );
      await settlePlaybackAsync();

      expect(session.calls, contains('removeQueueItemAt:1'));
      expect(session.queueTrackIds, <String>['t1', 't3', 't4']);
      expect(controller.state.queueTrackIds, <String>['t1', 't3', 't4']);
      expect(controller.currentTrack?.id, 't3');
      expect(controller.state.position, Duration.zero);
      expect(controller.state.isPlaying, isTrue);
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't3', 't4'],
      );
    });
  });
}
