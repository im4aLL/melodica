import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/mini_player.dart';
import 'package:melodica/features/player/widgets/up_next_queue_sheet.dart';
import 'package:melodica/features/search/search_tab_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/playback_async_helpers.dart';
import 'support/playback_test_fixtures.dart';
import 'support/recording_playback_state_repository.dart';

/// Wraps [child] in the Melodica dark theme, a [Scaffold], and the shell scope.
Widget _wrapScreen(Widget child) {
  return MaterialApp(
    theme: MelodicaTheme.dark(),
    home: MelodicaShellScope(
      bottomInset: 140,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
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
      buildTestTrack(id: 't1', title: 'Alpha'),
      buildTestTrack(id: 't2', title: 'Beta'),
      buildTestTrack(id: 't3', title: 'Gamma'),
      buildTestTrack(id: 't4', title: 'Delta'),
      buildTestTrack(id: 't5', title: 'Epsilon'),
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

  /// Pumps the shell, starts [active] with [queue], and opens the Up Next sheet.
  Future<void> openUpNextSheet(
    WidgetTester tester, {
    required Track active,
    required List<Track> queue,
  }) async {
    await tester.pumpWidget(MelodicaApp(playbackController: controller));
    await tester.pumpAndSettle();

    controller.playTrack(active, queue: queue);
    await tester.pumpAndSettle();
    await settlePlaybackWidget(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.text(active.title),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('now_playing_up_next_button')),
    );
    await tester.pumpAndSettle();
  }

  group('Up Next sheet against the live engine', () {
    testWidgets('highlights the active track and reorders an upcoming row',
        (WidgetTester tester) async {
      await openUpNextSheet(
        tester,
        active: tracks[0],
        queue: <Track>[tracks[0], tracks[1], tracks[2], tracks[3]],
      );

      expect(find.byType(UpNextQueueSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('up_next_current_track')),
          matching: find.text('Alpha'),
        ),
        findsOneWidget,
      );
      expect(find.text('3 tracks up next'), findsOneWidget);
      expect(session.queueTrackIds, <String>['t1', 't2', 't3', 't4']);

      await tester.drag(
        find.byKey(const ValueKey<String>('up_next_drag_handle_t2')),
        const Offset(0, 140),
      );
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);

      expect(
        session.calls.where(
          (String call) => call.startsWith('reorderQueueItem'),
        ),
        isNotEmpty,
      );
      expect(session.queueTrackIds, controller.state.queueTrackIds);
      expect(session.activeTrack?.id, 't1');
      expect(controller.state.isPlaying, isTrue);
      expect(repository.saves.last.queueTrackIds, session.queueTrackIds);
    });

    testWidgets('removes the first upcoming row with the remove button',
        (WidgetTester tester) async {
      await openUpNextSheet(
        tester,
        active: tracks[0],
        queue: <Track>[tracks[0], tracks[1], tracks[2], tracks[3]],
      );

      final String removeById = controller.upNextTracks.first.id;
      await tester.tap(
        find.byKey(ValueKey<String>('up_next_remove_$removeById')),
      );
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);

      expect(session.queueTrackIds, isNot(contains(removeById)));
      expect(session.queueTrackIds, controller.state.queueTrackIds);
      expect(repository.saves.last.queueTrackIds, session.queueTrackIds);
      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.isPlaying, isTrue);
    });

    testWidgets('removes the first upcoming row by swiping it left',
        (WidgetTester tester) async {
      await openUpNextSheet(
        tester,
        active: tracks[0],
        queue: <Track>[tracks[0], tracks[1], tracks[2], tracks[3]],
      );

      final String swipeAwayId = controller.upNextTracks.first.id;
      await tester.drag(
        find.byKey(ValueKey<String>('up_next_item_$swipeAwayId')),
        const Offset(-400, 0),
      );
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);

      expect(session.queueTrackIds, isNot(contains(swipeAwayId)));
      expect(session.queueTrackIds, controller.state.queueTrackIds);
      expect(repository.saves.last.queueTrackIds, session.queueTrackIds);
      expect(session.activeTrack?.id, 't1');
      expect(controller.state.isPlaying, isTrue);
      expect(controller.state.queueTrackIds.first, 't1');
    });

    testWidgets('removing the last upcoming track empties Up Next while the '
        'active track keeps playing', (WidgetTester tester) async {
      await openUpNextSheet(
        tester,
        active: tracks[1],
        queue: <Track>[tracks[0], tracks[1], tracks[2]],
      );

      expect(find.text('1 track up next'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('up_next_remove_t3')),
      );
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);

      expect(session.queueTrackIds, <String>['t1', 't2']);
      expect(controller.currentTrack?.id, 't2');
      expect(controller.state.isPlaying, isTrue);
      expect(repository.saves.last.queueTrackIds, <String>['t1', 't2']);
      expect(
        find.byKey(const ValueKey<String>('up_next_empty_state')),
        findsOneWidget,
      );
    });
  });

  group('Track overflow queue actions against the live engine', () {
    testWidgets('Play Next inserts after the active track and persists it',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      controller.playTrack(tracks[0], queue: <Track>[
        tracks[0],
        tracks[1],
        tracks[2],
      ]);
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);
      expect(session.queueTrackIds, <String>['t1', 't2', 't3']);

      await tester.enterText(find.byType(TextField), 'Delta');
      await tester.pump(SearchTabScreen.defaultDebounceDuration);
      await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play Next'));
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);
      await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

      expect(find.text('Playing "Delta" next'), findsOneWidget);
      expect(session.calls, contains('playNext:t4'));
      expect(session.queueTrackIds, <String>['t1', 't4', 't2', 't3']);
      expect(controller.currentTrack?.id, 't1');
      expect(session.activeTrack?.id, 't1');
      expect(controller.state.isPlaying, isTrue);
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't4', 't2', 't3'],
      );
    });

    testWidgets('Add to Queue appends and persists the engine order',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrapScreen(SearchTabScreen(controller: controller)),
      );
      await tester.pumpAndSettle();

      controller.playTrack(tracks[0], queue: <Track>[
        tracks[0],
        tracks[1],
        tracks[2],
      ]);
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);

      await tester.enterText(find.byType(TextField), 'Epsilon');
      await tester.pump(SearchTabScreen.defaultDebounceDuration);
      await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());
      await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Add to Queue'));
      await tester.pumpAndSettle();
      await settlePlaybackWidget(tester);
      await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

      expect(find.text('Added "Epsilon" to queue'), findsOneWidget);
      expect(session.calls, contains('addToQueue:t5'));
      expect(
        session.queueTrackIds,
        <String>['t1', 't2', 't3', 't5'],
      );
      expect(controller.currentTrack?.id, 't1');
      expect(controller.state.isPlaying, isTrue);
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't2', 't3', 't5'],
      );
    });
  });
}
