import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/features/player/playback_restore_planner.dart';
import 'package:melodica/features/player/playback_state_persistence_coordinator.dart';

import 'support/playback_test_fixtures.dart';
import 'support/recording_playback_state_repository.dart';

/// One "hydrates after a restore failure" scenario for the recovery table test.
///
/// [arrange] seeds the repository for the scenario, [resolveTracks] and
/// [applyRestored] inject the optional failing collaborator, and [nextTrackId]
/// is the active track the following live state transition persists.
typedef _RestoreFailureCase = ({
  String failure,
  void Function() arrange,
  Future<List<Track>> Function(List<String> ids)? resolveTracks,
  Future<void> Function(RestoredPlaybackPlan plan)? applyRestored,
  String nextTrackId,
});

/// Restores a snapshot with [library] as the surviving local track catalog.
Future<bool> _restoreWith({
  required PlaybackStatePersistenceCoordinator coordinator,
  required PlaybackQueueState currentState,
  required List<Track> library,
  required List<RestoredPlaybackPlan> plans,
  Future<List<Track>> Function(List<String> ids)? resolveTracks,
  Future<void> Function(RestoredPlaybackPlan plan)? applyRestored,
}) {
  final Map<String, Track> byId = <String, Track>{
    for (final Track track in library) track.id: track,
  };

  return coordinator.restore(
    currentState: currentState,
    resolveTracks:
        resolveTracks ??
        (List<String> ids) async => <Track>[
          for (final String id in ids)
            if (byId[id] case final Track track) track,
        ],
    applyRestored:
        applyRestored ??
        (RestoredPlaybackPlan plan) async {
          plans.add(plan);
        },
  );
}

void main() {
  late RecordingPlaybackStateRepository repository;
  late FakeClock clock;
  late PlaybackStatePersistenceCoordinator coordinator;

  setUp(() {
    repository = RecordingPlaybackStateRepository();
    clock = FakeClock();
    coordinator = PlaybackStatePersistenceCoordinator(
      repository: repository,
      clock: clock.call,
    );
  });

  tearDown(() {
    coordinator.dispose();
  });

  group('immediate persistence triggers', () {
    test('persists the first active state immediately', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 12),
        ),
      );
      await coordinator.flush();

      expect(repository.saves.length, 1);
      expect(repository.saves.single.currentTrackId, 't1');
      expect(repository.saves.single.queueTrackIds, <String>['t1', 't2']);
      expect(repository.saves.single.position, const Duration(seconds: 12));
      expect(repository.saves.single.updatedAt, clock.current);
    });

    test('persists on track change even within the position interval',
        () async {
      coordinator.onStateChanged(
        buildPlaybackState(currentTrackId: 't1', queueTrackIds: <String>[
          't1',
          't2',
        ]),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      coordinator.onStateChanged(
        buildPlaybackState(currentTrackId: 't2', queueTrackIds: <String>[
          't1',
          't2',
        ]),
      );
      await coordinator.flush();

      expect(repository.saves.length, 2);
      expect(repository.saves.last.currentTrackId, 't2');
    });

    test('persists on playing to paused transition', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 30),
        ),
      );
      await coordinator.flush();

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 35),
          isPlaying: false,
        ),
      );
      await coordinator.flush();

      expect(repository.saves.length, 2);
      expect(repository.saves.last.position, const Duration(seconds: 35));
    });

    test('persists on queue list change', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2', 't3'],
        ),
      );
      await coordinator.flush();

      expect(repository.saves.length, 2);
      expect(
        repository.saves.last.queueTrackIds,
        <String>['t1', 't2', 't3'],
      );
    });

    test('persists on shuffle toggle and repeat change', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
        ),
      );
      await coordinator.flush();

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          isShuffleEnabled: true,
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 2);
      expect(repository.saves.last.isShuffleEnabled, isTrue);

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.one,
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 3);
      expect(repository.saves.last.repeatMode, PlaybackRepeatMode.one);
    });

    test('skips duplicate and non-triggering states before the throttle',
        () async {
      final PlaybackQueueState state = buildPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: <String>['t1', 't2'],
        position: const Duration(seconds: 10),
      );

      coordinator.onStateChanged(state);
      await coordinator.flush();
      expect(repository.saves.length, 1);

      clock.advance(const Duration(seconds: 2));
      coordinator.onStateChanged(state);
      await coordinator.flush();
      expect(repository.saves.length, 1);

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 11),
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);
    });
  });

  group('throttled position persistence', () {
    test('writes only after the five second interval elapses', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      clock.advance(const Duration(seconds: 4));
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 4),
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      clock.advance(const Duration(seconds: 1));
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 5),
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 2);
      expect(repository.saves.last.position, const Duration(seconds: 5));
    });

    test('skips an equivalent position snapshot and resumes after the next '
        'interval', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 5),
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      clock.advance(const Duration(seconds: 5));
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 5),
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      clock.advance(const Duration(seconds: 5));
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 10),
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 2);
      expect(repository.saves.last.position, const Duration(seconds: 10));
    });
  });

  group('write variant selection', () {
    test('periodic position writes stay position-only after one full row',
        () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();

      expect(repository.fullSaveCount, 1);
      expect(repository.positionSaveCount, 0);

      clock.advance(const Duration(seconds: 5));
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 5),
        ),
      );
      await coordinator.flush();

      expect(repository.fullSaveCount, 1);
      expect(repository.positionSaveCount, 1);
      expect(repository.stored?.position, const Duration(seconds: 5));
      expect(repository.stored?.queueTrackIds, <String>['t1', 't2']);
    });

    test('track, queue, shuffle, and repeat changes each use a full save',
        () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();
      expect(repository.fullSaveCount, 1);

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();
      expect(repository.fullSaveCount, 2);

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t1', 't2', 't3'],
        ),
      );
      await coordinator.flush();
      expect(repository.fullSaveCount, 3);

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t1', 't2', 't3'],
          isShuffleEnabled: true,
        ),
      );
      await coordinator.flush();
      expect(repository.fullSaveCount, 4);

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t1', 't2', 't3'],
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.all,
        ),
      );
      await coordinator.flush();
      expect(repository.fullSaveCount, 5);
      expect(repository.positionSaveCount, 0);
    });

    test('the first active state before any full row uses a full save',
        () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 7),
        ),
      );
      await coordinator.flush();

      expect(repository.fullSaveCount, 1);
      expect(repository.positionSaveCount, 0);
      expect(repository.stored?.position, const Duration(seconds: 7));
    });

    test('persistNow on a structural change uses a full save', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();
      expect(repository.fullSaveCount, 1);

      clock.advance(const Duration(seconds: 5));
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 5),
        ),
      );
      await coordinator.flush();
      expect(repository.positionSaveCount, 1);

      await coordinator.persistNow(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't3'],
          position: const Duration(seconds: 5),
        ),
      );

      expect(repository.fullSaveCount, 2);
      expect(repository.positionSaveCount, 1);
      expect(repository.stored?.queueTrackIds, <String>['t1', 't3']);
    });
  });

  group('hydration guard', () {
    test('idle initial states never write', () async {
      coordinator.onStateChanged(idlePlaybackState());
      await coordinator.flush();

      expect(repository.saves, isEmpty);
      expect(repository.loadCount, 0);
    });

    test('position updates before hydration never write', () async {
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 3),
        ),
      );
      await coordinator.flush();

      expect(repository.saves, isEmpty);
    });

    test('first active state hydrates and writes, then idle writes a clear '
        'snapshot', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.all,
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      coordinator.onStateChanged(
        idlePlaybackState(
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.all,
        ),
      );
      await coordinator.flush();

      expect(repository.saves.length, 2);
      expect(repository.saves.last.currentTrackId, isNull);
      expect(repository.saves.last.queueTrackIds, isEmpty);
      expect(repository.saves.last.isShuffleEnabled, isTrue);
      expect(repository.saves.last.repeatMode, PlaybackRepeatMode.all);
    });
  });

  group('persistNow', () {
    test('is a no-op while idle and unhydrated', () async {
      await coordinator.persistNow(idlePlaybackState());

      expect(repository.saves, isEmpty);
    });

    test('forces an equivalent snapshot to be written', () async {
      final PlaybackQueueState state = buildPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: <String>['t1'],
        position: const Duration(seconds: 20),
      );

      coordinator.onStateChanged(state);
      await coordinator.flush();
      expect(repository.saves.length, 1);

      await coordinator.persistNow(state);

      expect(repository.saves.length, 2);
      expect(repository.saves.last.position, const Duration(seconds: 20));
    });

    test('persists explicit seek and lifecycle snapshots', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 1),
        ),
      );
      await coordinator.flush();

      await coordinator.persistNow(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 42),
        ),
      );
      expect(repository.saves.length, 2);
      expect(repository.saves.last.position, const Duration(seconds: 42));

      await coordinator.persistNow(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
          position: const Duration(seconds: 42),
          isPlaying: false,
        ),
      );
      expect(repository.saves.length, 3);
    });
  });

  group('write chain lifecycle', () {
    test('dispose stops every future write', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
        ),
      );
      await coordinator.flush();
      expect(repository.saves.length, 1);

      coordinator.dispose();

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t2'],
        ),
      );
      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t2'],
          position: const Duration(seconds: 9),
        ),
      );
      await coordinator.persistNow(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t2'],
          position: const Duration(seconds: 9),
        ),
      );
      await coordinator.flush();

      expect(repository.saves.length, 1);
    });

    test('repository save errors are swallowed and flush completes', () async {
      repository.saveError = StateError('disk full');

      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
        ),
      );

      await expectLater(coordinator.flush(), completes);
      expect(repository.saves, isEmpty);
    });

    test('a failed snapshot is not marked committed and retries once the '
        'throttle interval elapses', () async {
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();
      expect(repository.stored?.currentTrackId, 't1');

      repository.saveError = StateError('disk full');
      clock.advance(const Duration(seconds: 6));
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();

      expect(repository.saves.length, 1);
      expect(repository.saves.single.currentTrackId, 't1');
      expect(repository.stored?.currentTrackId, 't1');

      repository.saveError = null;
      clock.advance(const Duration(seconds: 5));
      coordinator.onStateChanged(
        buildPlaybackState(
          currentTrackId: 't2',
          queueTrackIds: <String>['t1', 't2'],
        ),
      );
      await coordinator.flush();

      expect(repository.stored?.currentTrackId, 't2');
      expect(repository.fullSaveCount, 2);
      expect(repository.positionSaveCount, 0);
    });

    test('queued writes preserve order and the last value', () async {
      for (int i = 0; i < 4; i++) {
        coordinator.onStateChanged(
          buildPlaybackState(
            currentTrackId: 't$i',
            queueTrackIds: <String>['t$i'],
          ),
        );
      }

      await coordinator.flush();

      expect(
        repository.saves
            .map((PersistedPlaybackState state) => state.currentTrackId)
            .toList(),
        <String>['t0', 't1', 't2', 't3'],
      );
      expect(repository.stored?.currentTrackId, 't3');
    });
  });

  group('cold start restore', () {
    test('restores an exact saved session without a redundant write',
        () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 30),
        isShuffleEnabled: true,
        repeatMode: PlaybackRepeatMode.all,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];
      final List<List<String>> resolvedIdCalls = <List<String>>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[
          buildTestTrack(id: 't1'),
          buildTestTrack(id: 't2'),
          buildTestTrack(id: 't3'),
        ],
        plans: plans,
        resolveTracks: (List<String> ids) async {
          resolvedIdCalls.add(ids);
          return <Track>[
            for (final String id in ids) buildTestTrack(id: id),
          ];
        },
      );

      expect(restored, isTrue);
      expect(repository.loadCount, 1);
      expect(resolvedIdCalls.single, <String>['t1', 't2', 't3']);
      expect(
        plans.single.queue.map((Track track) => track.id).toList(),
        <String>['t1', 't2', 't3'],
      );
      expect(plans.single.initialIndex, 1);
      expect(plans.single.initialPosition, const Duration(seconds: 30));
      expect(plans.single.isShuffleEnabled, isTrue);
      expect(plans.single.repeatMode, PlaybackRepeatMode.all);
      expect(repository.saves, isEmpty);
    });

    test('prunes deleted queue ids while preserving the active track and '
        'position, then saves the pruned queue', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't3',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[
          buildTestTrack(id: 't2'),
          buildTestTrack(id: 't3'),
        ],
        plans: plans,
      );

      expect(restored, isTrue);
      expect(
        plans.single.queue.map((Track track) => track.id).toList(),
        <String>['t2', 't3'],
      );
      expect(plans.single.initialIndex, 1);
      expect(plans.single.initialPosition, const Duration(seconds: 45));
      expect(repository.saves.length, 1);
      expect(repository.saves.single.queueTrackIds, <String>['t2', 't3']);
      expect(repository.saves.single.currentTrackId, 't3');
    });

    test('advances to the next surviving track at zero when the active track '
        'was deleted', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2', 't3'],
        position: const Duration(seconds: 45),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[
          buildTestTrack(id: 't1'),
          buildTestTrack(id: 't3'),
        ],
        plans: plans,
      );

      expect(restored, isTrue);
      expect(plans.single.initialIndex, 1);
      expect(plans.single.initialPosition, Duration.zero);
      expect(plans.single.queue[1].id, 't3');
      expect(repository.saves.single.currentTrackId, 't3');
    });

    test('falls back to the first surviving track when no later track '
        'survives', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2'],
        position: const Duration(seconds: 45),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.one,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[buildTestTrack(id: 't1')],
        plans: plans,
      );

      expect(restored, isTrue);
      expect(plans.single.initialIndex, 0);
      expect(plans.single.initialPosition, Duration.zero);
      expect(plans.single.repeatMode, PlaybackRepeatMode.one);
    });

    test('clears persistence when every saved track was deleted', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't2',
        queueTrackIds: const <String>['t1', 't2'],
        position: const Duration(seconds: 45),
        isShuffleEnabled: true,
        repeatMode: PlaybackRepeatMode.all,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: const <Track>[],
        plans: plans,
      );

      expect(restored, isFalse);
      expect(plans, isEmpty);
      expect(repository.saves, isEmpty);
      expect(repository.clearCount, 1);
      expect(repository.stored, isNull);
    });

    test('clamps a saved position beyond the track duration', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: const <String>['t1'],
        position: const Duration(seconds: 500),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[
          buildTestTrack(
            id: 't1',
            duration: const Duration(seconds: 200),
          ),
        ],
        plans: plans,
      );

      expect(plans.single.initialPosition, const Duration(seconds: 200));
    });

    test('clamps a negative saved position to zero', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: const <String>['t1'],
        position: const Duration(seconds: -15),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[buildTestTrack(id: 't1')],
        plans: plans,
      );

      expect(plans.single.initialPosition, Duration.zero);
    });

    test('skips restore when a live session already exists', () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: const <String>['t1'],
        position: const Duration(seconds: 30),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
        ),
        library: <Track>[buildTestTrack(id: 't1')],
        plans: plans,
      );

      expect(restored, isFalse);
      expect(plans, isEmpty);
      expect(repository.loadCount, 0);
      expect(repository.saves, isEmpty);
    });

    test('does not throttle the first resume position write after a restore',
        () async {
      repository.stored = PersistedPlaybackState(
        currentTrackId: 't1',
        queueTrackIds: const <String>['t1'],
        position: const Duration(seconds: 10),
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.off,
        updatedAt: DateTime(2026, 1, 1),
      );
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: <Track>[buildTestTrack(id: 't1')],
        plans: plans,
      );

      expect(restored, isTrue);
      expect(repository.saves, isEmpty);
      expect(repository.fullSaveCount, 0);

      coordinator.onPositionChanged(
        buildPlaybackState(
          currentTrackId: 't1',
          queueTrackIds: <String>['t1'],
          position: const Duration(seconds: 12),
        ),
      );
      await coordinator.flush();

      expect(repository.positionSaveCount, 1);
      expect(repository.fullSaveCount, 0);
      expect(repository.stored?.position, const Duration(seconds: 12));
    });

    final List<_RestoreFailureCase> failureCases = <_RestoreFailureCase>[
      (
        failure: 'a repository load failure',
        arrange: () {
          repository.loadError = StateError('database locked');
        },
        resolveTracks: null,
        applyRestored: null,
        nextTrackId: 't1',
      ),
      (
        failure: 'a resolve failure',
        arrange: () {
          repository.stored = PersistedPlaybackState(
            currentTrackId: 't1',
            queueTrackIds: const <String>['t1'],
            position: Duration.zero,
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
            updatedAt: DateTime(2026, 1, 1),
          );
        },
        resolveTracks: (List<String> ids) async =>
            throw StateError('track query failed'),
        applyRestored: null,
        nextTrackId: 't2',
      ),
      (
        failure: 'an apply failure',
        arrange: () {
          repository.stored = PersistedPlaybackState(
            currentTrackId: 't1',
            queueTrackIds: const <String>['t1'],
            position: Duration.zero,
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
            updatedAt: DateTime(2026, 1, 1),
          );
        },
        resolveTracks: null,
        applyRestored: (RestoredPlaybackPlan plan) async =>
            throw StateError('engine refused the queue'),
        nextTrackId: 't1',
      ),
    ];

    for (final _RestoreFailureCase failureCase in failureCases) {
      test('hydrates after ${failureCase.failure} and saves the next active '
          'state', () async {
        failureCase.arrange();
        final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

        final bool restored = await _restoreWith(
          coordinator: coordinator,
          currentState: idlePlaybackState(),
          library: <Track>[buildTestTrack(id: 't1')],
          plans: plans,
          resolveTracks: failureCase.resolveTracks,
          applyRestored: failureCase.applyRestored,
        );

        expect(restored, isFalse);
        expect(plans, isEmpty);

        coordinator.onStateChanged(
          buildPlaybackState(
            currentTrackId: failureCase.nextTrackId,
            queueTrackIds: <String>[failureCase.nextTrackId],
          ),
        );
        await coordinator.flush();

        expect(
          repository.saves.single.currentTrackId,
          failureCase.nextTrackId,
        );
      });
    }

    test('returns false when nothing has ever been persisted', () async {
      final List<RestoredPlaybackPlan> plans = <RestoredPlaybackPlan>[];

      final bool restored = await _restoreWith(
        coordinator: coordinator,
        currentState: idlePlaybackState(),
        library: const <Track>[],
        plans: plans,
      );

      expect(restored, isFalse);
      expect(repository.loadCount, 1);
      expect(repository.saves, isEmpty);
    });
  });
}
