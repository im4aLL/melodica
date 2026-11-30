import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/database/playback_state_repository.dart';
import '../../core/models/playback_state.dart';
import '../../core/models/track.dart';
import 'playback_restore_planner.dart';

/// Coordinates throttled and event-driven persistence of playback state into
/// SQLite `playback_state` and cold-start restoration of the last played
/// session.
///
/// `queue_track_ids_json` stores the active queue in effective playback order
/// (including the active shuffle sequence when shuffle is enabled). On cold
/// start, [restore] hands that exact order back via [RestoredPlaybackPlan] so
/// the player restores the exact saved queue without re-randomizing it.
class PlaybackStatePersistenceCoordinator {
  /// Creates a [PlaybackStatePersistenceCoordinator] backed by [_repository].
  ///
  /// [_positionSaveInterval] controls the minimum spacing between periodic
  /// `position_ms` writes during continuous playback. [clock] can be injected
  /// in tests for deterministic throttle and timestamp verification.
  PlaybackStatePersistenceCoordinator({
    required this._repository,
    this._positionSaveInterval = defaultPositionSaveInterval,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Default minimum interval between periodic `position_ms` writes during
  /// active playback.
  static const Duration defaultPositionSaveInterval = Duration(seconds: 5);

  final PlaybackStateRepository _repository;
  final Duration _positionSaveInterval;
  final DateTime Function() _clock;

  bool _isRestoring = false;
  bool _hasHydrated = false;
  bool _hasPersistedFullRow = false;
  bool _isDisposed = false;
  PlaybackQueueState? _lastObservedState;
  PersistedPlaybackState? _lastCommittedState;
  PersistedPlaybackState? _inFlightState;
  DateTime? _lastSavedAt;
  DateTime? _lastWriteAttemptAt;
  Future<void> _writeChain = Future<void>.value();

  /// Records a transport, queue, shuffle, or repeat state transition and
  /// persists immediately on track change, pause, queue mutation, or mode
  /// change.
  void onStateChanged(PlaybackQueueState state) {
    if (_isDisposed || _isRestoring) {
      _lastObservedState = state;
      return;
    }

    final bool hasSession = _hasSession(state);

    if (!_hasHydrated) {
      if (!hasSession) {
        _lastObservedState = state;
        return;
      }

      _hasHydrated = true;
    }

    final PlaybackQueueState? previous = _lastObservedState;
    _lastObservedState = state;

    if (_requiresImmediateSave(previous, state)) {
      _enqueueSave(state);
      return;
    }

    if (hasSession && _isPositionIntervalElapsed()) {
      _enqueueSave(state, positionOnlyEligible: true);
    }
  }

  /// Records a live playback position update and persists `position_ms` once
  /// [_positionSaveInterval] has elapsed since the previous write.
  void onPositionChanged(PlaybackQueueState state) {
    if (_isDisposed || _isRestoring) {
      return;
    }

    _lastObservedState = state;

    if (!_hasHydrated || !_hasSession(state)) {
      return;
    }

    if (_isPositionIntervalElapsed()) {
      _enqueueSave(state, positionOnlyEligible: true);
    }
  }

  /// Immediately persists [state] to SQLite, bypassing the periodic position
  /// throttle.
  ///
  /// Used for explicit seeks and app lifecycle pause/background transitions.
  Future<void> persistNow(PlaybackQueueState state) {
    if (_isDisposed || _isRestoring) {
      return _writeChain;
    }

    if (!_hasHydrated) {
      if (!_hasSession(state)) {
        return _writeChain;
      }

      _hasHydrated = true;
    }

    _lastObservedState = state;
    _enqueueSave(state, force: true, positionOnlyEligible: true);
    return _writeChain;
  }

  /// Restores the last persisted playback snapshot on cold start when no
  /// playback session is currently active.
  ///
  /// Any tracks that were externally deleted from `Music/Melodica/` are
  /// silently dropped. If the previously active track was deleted but later
  /// tracks survive, playback positions at the next surviving track at `0:00`.
  /// Returns `true` when a non-empty queue was restored.
  Future<bool> restore({
    required PlaybackQueueState currentState,
    required Future<List<Track>> Function(List<String> trackIds) resolveTracks,
    required Future<void> Function(RestoredPlaybackPlan plan) applyRestored,
  }) async {
    if (_isDisposed || _isRestoring) {
      return false;
    }

    if (_hasSession(currentState)) {
      _hasHydrated = true;
      return false;
    }

    _isRestoring = true;

    try {
      final PersistedPlaybackState? saved =
          await _repository.loadPlaybackState();

      if (_isDisposed || saved == null) {
        _hasHydrated = true;
        return false;
      }

      final List<String> candidateIds =
          PlaybackRestorePlanner.collectCandidateIds(saved);

      if (candidateIds.isEmpty) {
        _hasHydrated = true;
        return false;
      }

      final List<Track> resolvedTracks = await resolveTracks(candidateIds);

      if (_isDisposed) {
        return false;
      }

      final List<Track> survivingQueue =
          PlaybackRestorePlanner.filterSurvivingQueue(saved, resolvedTracks);

      if (survivingQueue.isEmpty) {
        _hasHydrated = true;
        _lastObservedState = PlaybackQueueState(
          currentTrackId: null,
          queueTrackIds: const <String>[],
          position: Duration.zero,
          isPlaying: false,
          isShuffleEnabled: saved.isShuffleEnabled,
          repeatMode: saved.repeatMode,
        );
        _enqueueClear();
        await _writeChain;
        return false;
      }

      final ({int initialIndex, Duration initialPosition}) target =
          PlaybackRestorePlanner.resolveRestoreTarget(saved, survivingQueue);

      final RestoredPlaybackPlan plan = RestoredPlaybackPlan(
        queue: List<Track>.unmodifiable(survivingQueue),
        initialIndex: target.initialIndex,
        initialPosition: target.initialPosition,
        isShuffleEnabled: saved.isShuffleEnabled,
        repeatMode: saved.repeatMode,
      );

      await applyRestored(plan);

      final PlaybackQueueState restoredState = PlaybackQueueState(
        currentTrackId: survivingQueue[target.initialIndex].id,
        queueTrackIds: survivingQueue
            .map((Track track) => track.id)
            .toList(growable: false),
        position: target.initialPosition,
        isPlaying: false,
        isShuffleEnabled: saved.isShuffleEnabled,
        repeatMode: saved.repeatMode,
      );

      _hasHydrated = true;
      _hasPersistedFullRow = true;
      _lastObservedState = restoredState;
      _lastCommittedState = PersistedPlaybackState.fromQueueState(
        restoredState,
        updatedAt: saved.updatedAt,
      );

      final bool queueChanged =
          survivingQueue.length != saved.queueTrackIds.length ||
          restoredState.currentTrackId != saved.currentTrackId;

      if (queueChanged) {
        _enqueueSave(restoredState, force: true);
        await _writeChain;
      }

      return true;
    } catch (error, stackTrace) {
      debugPrint('PlaybackStatePersistenceCoordinator.restore failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      _hasHydrated = true;
      return false;
    } finally {
      _isRestoring = false;
    }
  }

  /// Waits for all queued SQLite write operations to complete.
  Future<void> flush() => _writeChain;

  /// Marks this coordinator disposed so no further writes are scheduled.
  void dispose() {
    _isDisposed = true;
  }

  /// Returns `true` when [state] contains an active track or non-empty queue.
  static bool _hasSession(PlaybackQueueState state) {
    return state.currentTrackId != null || state.queueTrackIds.isNotEmpty;
  }

  /// Returns `true` when transitioning from [previous] to [next] warrants an
  /// immediate SQLite write regardless of the periodic position throttle.
  static bool _requiresImmediateSave(
    PlaybackQueueState? previous,
    PlaybackQueueState next,
  ) {
    if (previous == null) {
      return true;
    }

    if (previous.currentTrackId != next.currentTrackId) {
      return true;
    }

    if (previous.isPlaying && !next.isPlaying) {
      return true;
    }

    if (previous.isShuffleEnabled != next.isShuffleEnabled) {
      return true;
    }

    if (previous.repeatMode != next.repeatMode) {
      return true;
    }

    return !listEquals(previous.queueTrackIds, next.queueTrackIds);
  }

  /// Returns `true` when enough time has elapsed since the last saved or
  /// in-flight write for a periodic position write.
  bool _isPositionIntervalElapsed() {
    final DateTime? reference = _lastWriteAttemptAt ?? _lastSavedAt;

    if (reference == null) {
      return true;
    }

    return _clock().difference(reference) >= _positionSaveInterval;
  }

  /// Appends a serialized SQLite save for [state] onto [_writeChain].
  ///
  /// Uses [PlaybackStateRepository.savePosition] when a full row is already
  /// persisted and only `position_ms` changed. Leaves [_lastCommittedState]
  /// unchanged on failure so subsequent equivalent snapshots retry.
  void _enqueueSave(
    PlaybackQueueState state, {
    bool force = false,
    bool positionOnlyEligible = false,
  }) {
    final DateTime now = _clock();
    final PersistedPlaybackState snapshot =
        PersistedPlaybackState.fromQueueState(state, updatedAt: now);
    final PersistedPlaybackState? baseline =
        _inFlightState ?? _lastCommittedState;

    if (!force && _isEquivalentSnapshot(baseline, snapshot)) {
      return;
    }

    final bool canUsePositionOnly =
        positionOnlyEligible &&
        _hasPersistedFullRow &&
        _matchesStructuralFields(_lastCommittedState, snapshot);

    _inFlightState = snapshot;
    _lastWriteAttemptAt = now;

    _writeChain = _writeChain.then((_) async {
      try {
        if (canUsePositionOnly) {
          final bool updated = await _repository.savePosition(
            currentTrackId: snapshot.currentTrackId,
            position: snapshot.position,
            updatedAt: snapshot.updatedAt,
          );

          if (!updated) {
            await _repository.savePlaybackState(snapshot);
          }
        } else {
          await _repository.savePlaybackState(snapshot);
        }

        _hasPersistedFullRow = true;
        _lastCommittedState = snapshot;
        _lastSavedAt = now;
      } catch (error, stackTrace) {
        debugPrint('PlaybackStatePersistenceCoordinator save failed: $error');
        debugPrintStack(stackTrace: stackTrace);
        _lastWriteAttemptAt = _lastSavedAt;
      } finally {
        if (identical(_inFlightState, snapshot)) {
          _inFlightState = null;
        }
      }
    });
  }

  /// Clears the singleton `playback_state` row on [_writeChain] when no saved
  /// tracks survive cold-start restoration.
  void _enqueueClear() {
    _inFlightState = null;

    _writeChain = _writeChain.then((_) async {
      try {
        await _repository.clearPlaybackState();
        _hasPersistedFullRow = false;
        _lastCommittedState = null;
        _lastSavedAt = null;
        _lastWriteAttemptAt = null;
      } catch (error, stackTrace) {
        debugPrint('PlaybackStatePersistenceCoordinator clear failed: $error');
        debugPrintStack(stackTrace: stackTrace);
      }
    });
  }

  /// Returns `true` when [a] and [b] represent identical persisted values
  /// ignoring `updatedAt`.
  static bool _isEquivalentSnapshot(
    PersistedPlaybackState? a,
    PersistedPlaybackState b,
  ) {
    if (a == null) {
      return false;
    }

    return a.currentTrackId == b.currentTrackId &&
        a.position == b.position &&
        a.isShuffleEnabled == b.isShuffleEnabled &&
        a.repeatMode == b.repeatMode &&
        listEquals(a.queueTrackIds, b.queueTrackIds);
  }

  /// Returns `true` when [a] and [b] share identical queue, track, shuffle,
  /// and repeat metadata so a position-only SQLite update is sufficient.
  static bool _matchesStructuralFields(
    PersistedPlaybackState? a,
    PersistedPlaybackState b,
  ) {
    if (a == null) {
      return false;
    }

    return a.currentTrackId == b.currentTrackId &&
        a.isShuffleEnabled == b.isShuffleEnabled &&
        a.repeatMode == b.repeatMode &&
        listEquals(a.queueTrackIds, b.queueTrackIds);
  }
}
