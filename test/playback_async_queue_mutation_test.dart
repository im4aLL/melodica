import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/up_next_queue_sheet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/fake_media_storage_gateway.dart';
import 'support/playback_async_helpers.dart';
import 'support/playback_test_fixtures.dart';
import 'support/recording_playback_state_repository.dart';

void main() {
  late MelodicaDatabase database;
  late TrackRepository trackRepository;
  late PlaylistRepository playlistRepository;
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
    playlistRepository = PlaylistRepository(database);
    repository = RecordingPlaybackStateRepository();
    session = FakeAudioSessionController();
    tracks = <Track>[
      buildTestTrack(id: 't1'),
      buildTestTrack(id: 't2'),
      buildTestTrack(id: 't3'),
    ];
    await trackRepository.upsertTracks(tracks);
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

  /// Loads a four-track queue ([t1] to [t4]) into [controller] and opens
  /// [UpNextQueueSheet] for overlapping-edit widget tests.
  Future<void> openFourTrackSheet(WidgetTester tester) async {
    final Track fourth = buildTestTrack(id: 't4');
    final List<Track> four = <Track>[...tracks, fourth];
    controller.replaceLibrary(tracks: four);
    controller.playTrack(four[0], queue: four);
    await settlePlaybackWidget(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: MelodicaTheme.dark(),
        home: Scaffold(body: UpNextQueueSheet(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('deleteTrackFromDevice issues exactly one gated removal, keeps the '
      'active track coherent while the engine call is open, and prunes once '
      'the engine acknowledges', () async {
    final FakeMediaStorageGateway gateway = FakeMediaStorageGateway();
    final LibraryController libraryController = LibraryController(
      mediaStorageGateway: gateway,
      syncService: LibrarySyncService(
        mediaStorageGateway: gateway,
        trackRepository: trackRepository,
      ),
      trackRepository: trackRepository,
      playlistRepository: playlistRepository,
      playbackController: controller,
    );
    addTearDown(libraryController.dispose);

    controller.playTrack(tracks[0], queue: tracks);
    await settlePlaybackAsync();
    expect(session.queueTrackIds, <String>['t1', 't2', 't3']);

    final Completer<void> gate = Completer<void>();
    final Completer<void> removalStarted = Completer<void>();
    session
      ..commandGate = gate
      ..removeQueueItemAtStarted = removalStarted;

    final Future<bool> deletion = libraryController.deleteTrackFromDevice(
      tracks[0],
    );
    await removalStarted.future;

    expect(
      session.calls.where(
        (String call) => call.startsWith('removeQueueItemAt'),
      ),
      <String>['removeQueueItemAt:0'],
    );
    expect(controller.state.currentTrackId, 't1');
    expect(controller.currentTrack?.id, 't1');
    expect(
      controller.tracks.map((Track track) => track.id),
      contains('t1'),
    );
    expect(session.queueTrackIds, <String>['t1', 't2', 't3']);

    gate.complete();
    expect(await deletion, isTrue);
    await settlePlaybackAsync();
    await controller.flushPendingWrites();

    expect(
      session.calls.where(
        (String call) => call.startsWith('removeQueueItemAt'),
      ),
      <String>['removeQueueItemAt:0'],
    );
    expect(session.queueTrackIds, <String>['t2', 't3']);
    expect(controller.state.queueTrackIds, <String>['t2', 't3']);
    expect(controller.currentTrack?.id, 't2');
    expect(controller.state.position, Duration.zero);
    expect(controller.state.isPlaying, isTrue);
    expect(
      controller.tracks.map((Track track) => track.id),
      <String>['t2', 't3'],
    );
    expect(
      repository.saves.last.queueTrackIds,
      <String>['t2', 't3'],
    );
  });

  group('engine removal failures', () {
    test('removeTrack keeps the track and reports the bridge failure when the '
        'engine removal throws', () async {
      controller.playTrack(tracks[0], queue: tracks);
      await settlePlaybackAsync();

      final List<AudioPlaybackFailure> failures = <AudioPlaybackFailure>[];
      final StreamSubscription<AudioPlaybackFailure> subscription =
          controller.playbackFailureStream.listen(failures.add);
      addTearDown(subscription.cancel);

      session.removeQueueItemAtError = StateError('engine channel closed');

      final bool removed = await controller.removeTrack('t2');

      expect(removed, isFalse);
      expect(
        controller.tracks.map((Track track) => track.id),
        <String>['t1', 't2', 't3'],
      );
      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.currentTrackId, 't1');
      expect(controller.state.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(session.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:1'],
      );
      expect(
        failures.single.message,
        'Unable to update playback. Please try again.',
      );
    });

    test('deleteTrackFromDevice keeps playback state when the device delete '
        'succeeds but the engine removal throws', () async {
      final FakeMediaStorageGateway gateway = FakeMediaStorageGateway();
      final LibraryController libraryController = LibraryController(
        mediaStorageGateway: gateway,
        syncService: LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
        ),
        trackRepository: trackRepository,
        playlistRepository: playlistRepository,
        playbackController: controller,
      );
      addTearDown(libraryController.dispose);

      controller.playTrack(tracks[0], queue: tracks);
      await settlePlaybackAsync();

      final List<AudioPlaybackFailure> failures = <AudioPlaybackFailure>[];
      final StreamSubscription<AudioPlaybackFailure> subscription =
          controller.playbackFailureStream.listen(failures.add);
      addTearDown(subscription.cancel);

      session.removeQueueItemAtError = StateError('engine channel closed');

      final bool deleted = await libraryController.deleteTrackFromDevice(
        tracks[0],
      );

      // The device file and SQLite row were deleted; even when engine queue
      // removal fails, the catalog reloads from SQLite so no phantom track
      // remains in `controller.tracks`, while `lastError` records the queue
      // deferral message.
      expect(deleted, isTrue);
      expect(libraryController.lastError, isNotNull);
      expect(await trackRepository.getTrackById('t1'), isNull);
      expect(
        controller.tracks.map((Track track) => track.id),
        <String>['t2', 't3'],
      );
      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.currentTrackId, 't1');
      expect(controller.state.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(session.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:0'],
      );
      expect(
        failures.single.message,
        'Unable to update playback. Please try again.',
      );
    });

    test('replaceLibrary prune keeps the active track visible until the gated '
        'engine removal acknowledges', () async {
      controller.playTrack(tracks[0], queue: tracks);
      await settlePlaybackAsync();
      expect(session.queueTrackIds, <String>['t1', 't2', 't3']);

      final Completer<void> gate = Completer<void>();
      final Completer<void> removalStarted = Completer<void>();
      session
        ..commandGate = gate
        ..removeQueueItemAtStarted = removalStarted;

      controller.replaceLibrary(
        tracks: <Track>[tracks[1], tracks[2]],
        removedTrackIds: <String>{'t1'},
      );
      await removalStarted.future;

      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:0'],
      );
      expect(controller.currentTrack?.id, 't1');
      expect(
        controller.tracks.map((Track track) => track.id),
        contains('t1'),
      );

      gate.complete();
      await settlePlaybackAsync();
      await controller.flushPendingWrites();
      await settlePlaybackAsync();

      expect(controller.currentTrack?.id, 't2');
      expect(controller.state.position, Duration.zero);
      expect(
        controller.tracks.map((Track track) => track.id),
        <String>['t2', 't3'],
      );
      expect(controller.state.queueTrackIds, <String>['t2', 't3']);
      expect(session.queueTrackIds, <String>['t2', 't3']);
      expect(repository.saves.last.queueTrackIds, <String>['t2', 't3']);
    });
  });

  group('UpNextQueueSheet dismissal with a gated engine', () {
    testWidgets('swiping a row removes it from the tree immediately without '
        'throwing while the engine removal is still pending',
        (WidgetTester tester) async {
      controller.playTrack(tracks[0], queue: <Track>[
        tracks[0],
        tracks[1],
        tracks[2],
      ]);
      await settlePlaybackWidget(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: MelodicaTheme.dark(),
          home: Scaffold(body: UpNextQueueSheet(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        findsOneWidget,
      );
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t2', 't3'],
      );

      final Completer<void> gate = Completer<void>();
      session.commandGate = gate;

      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        findsNothing,
      );
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        contains('t2'),
      );
      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:1'],
      );

      gate.complete();
      await settlePlaybackWidget(tester);

      expect(tester.takeException(), isNull);
      expect(session.queueTrackIds, <String>['t1', 't3']);
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t3'],
      );
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        findsNothing,
      );
    });

    testWidgets('two swipes inside one gated engine round trip remove exactly '
        'the selected rows', (WidgetTester tester) async {
      await openFourTrackSheet(tester);

      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t2', 't3', 't4'],
      );
      expect(find.text('3 tracks up next'), findsOneWidget);

      final Completer<void> gate = Completer<void>();
      final Completer<void> removalStarted = Completer<void>();
      session
        ..commandGate = gate
        ..removeQueueItemAtStarted = removalStarted;

      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      await removalStarted.future;

      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_item_t3')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();

      // Both rows leave the UI synchronously while the engine is still
      // holding the first removal open.
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t3')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t4')),
        findsOneWidget,
      );
      expect(find.text('1 track up next'), findsOneWidget);
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        containsAll(<String>['t2', 't3']),
      );
      expect(session.queueTrackIds, <String>['t1', 't2', 't3', 't4']);
      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:1'],
      );

      gate.complete();
      await settlePlaybackWidget(tester);
      await settlePlaybackWidget(tester);
      await tester.runAsync(controller.flushPendingWrites);

      expect(tester.takeException(), isNull);
      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:1', 'removeQueueItemAt:1'],
      );
      expect(session.queueTrackIds, <String>['t1', 't4']);
      expect(controller.state.queueTrackIds, <String>['t1', 't4']);
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t4'],
      );
      expect(repository.saves.last.queueTrackIds, <String>['t1', 't4']);
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t4')),
        findsOneWidget,
      );
    });

    testWidgets('a gated swipe followed by a reorder targets the originally '
        'selected ids', (WidgetTester tester) async {
      await openFourTrackSheet(tester);

      final Completer<void> gate = Completer<void>();
      final Completer<void> removalStarted = Completer<void>();
      session
        ..commandGate = gate
        ..removeQueueItemAtStarted = removalStarted;

      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      await removalStarted.future;

      expect(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t3')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t4')),
        findsOneWidget,
      );

      // The visible list is now [t3, t4]; dragging t3 below t4 must move t3,
      // not the shifted neighbor that the engine still reports.
      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_drag_handle_t3')),
        const Offset(0, 140),
      );
      await tester.pumpAndSettle();

      gate.complete();
      await settlePlaybackWidget(tester);
      await settlePlaybackWidget(tester);
      await tester.runAsync(controller.flushPendingWrites);

      expect(
        session.calls.where(
          (String call) => call.startsWith('removeQueueItemAt'),
        ),
        <String>['removeQueueItemAt:1'],
      );
      expect(
        session.calls.where(
          (String call) => call.startsWith('reorderQueueItem'),
        ),
        <String>['reorderQueueItem:1:2'],
      );
      expect(session.queueTrackIds, <String>['t1', 't4', 't3']);
      expect(controller.state.queueTrackIds, <String>['t1', 't4', 't3']);
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t4', 't3'],
      );
      expect(repository.saves.last.queueTrackIds, <String>['t1', 't4', 't3']);
      expect(find.text('2 tracks up next'), findsOneWidget);
    });
  });

  group('UpNextQueueSheet rollback when removal fails', () {
    testWidgets('a swiped row reappears with the recovered count when the '
        'engine removal throws', (WidgetTester tester) async {
      controller.playTrack(tracks[0], queue: tracks);
      await settlePlaybackWidget(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: MelodicaTheme.dark(),
          home: Scaffold(body: UpNextQueueSheet(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2 tracks up next'), findsOneWidget);

      final List<AudioPlaybackFailure> failures = <AudioPlaybackFailure>[];
      final StreamSubscription<AudioPlaybackFailure> subscription =
          controller.playbackFailureStream.listen(failures.add);
      addTearDown(subscription.cancel);

      session.removeQueueItemAtError = StateError('engine channel closed');

      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('up_next_item_t2')),
        findsOneWidget,
      );
      expect(find.text('2 tracks up next'), findsOneWidget);
      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t2', 't3'],
      );
      expect(session.queueTrackIds, <String>['t1', 't2', 't3']);
      expect(
        failures.single.message,
        'Unable to update playback. Please try again.',
      );
    });
  });

  group('Up Next index-space mapping with unresolvable ids', () {
    test('in-memory remove and reorder map UI indices to queue positions',
        () {
      final MockPlaybackController inMemory = MockPlaybackController(
        tracks: tracks,
        initialState: buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 'ghost', 't2', 't3'],
        ),
      );
      addTearDown(inMemory.dispose);

      expect(
        inMemory.upNextTracks.map((Track track) => track.id),
        <String>['t2', 't3'],
      );

      inMemory.removeUpNextAt(0);

      expect(
        inMemory.state.queueTrackIds,
        <String>['t1', 'ghost', 't3'],
      );

      final MockPlaybackController reordering = MockPlaybackController(
        tracks: tracks,
        initialState: buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 'ghost', 't2', 't3'],
        ),
      );
      addTearDown(reordering.dispose);

      reordering.reorderUpNext(0, 1);

      expect(
        reordering.state.queueTrackIds,
        <String>['t1', 'ghost', 't3', 't2'],
      );
    });

    test('engine-backed remove uses the mapped queue index', () async {
      final Track ghost = buildTestTrack(id: 'ghost');

      controller.playTrack(tracks[0], queue: <Track>[
        tracks[0],
        ghost,
        tracks[1],
        tracks[2],
      ]);
      await settlePlaybackAsync();

      expect(
        controller.upNextTracks.map((Track track) => track.id),
        <String>['t2', 't3'],
      );

      controller.removeUpNextAt(0);
      await settlePlaybackAsync();

      expect(session.calls, contains('removeQueueItemAt:2'));
      expect(
        session.queueTrackIds,
        <String>['t1', 'ghost', 't3'],
      );
      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.isPlaying, isTrue);
    });

    test('engine-backed reorder uses the mapped queue indices', () async {
      final Track ghost = buildTestTrack(id: 'ghost');

      controller.playTrack(tracks[0], queue: <Track>[
        tracks[0],
        ghost,
        tracks[1],
        tracks[2],
      ]);
      await settlePlaybackAsync();

      controller.reorderUpNext(0, 1);
      await settlePlaybackAsync();

      expect(session.calls, contains('reorderQueueItem:2:3'));
      expect(
        session.queueTrackIds,
        <String>['t1', 'ghost', 't3', 't2'],
      );
      expect(controller.currentTrack?.id, 't1');
    });
  });
}
