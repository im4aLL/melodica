import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/database/track_repository.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/models/track.dart';

/// Owns the in-memory track list, an O(1) ID lookup index, favorite toggles,
/// playback history counters, and the serialized track SQLite write chain.
class TrackCatalog {
  /// Creates a [TrackCatalog] with optional SQLite [trackRepository].
  TrackCatalog({
    List<Track>? tracks,
    this._trackRepository,
    DateTime Function()? clock,
    required this._onMutated,
    required this._onFailure,
    this._onTrackPersisted,
  }) : _tracks = List<Track>.of(tracks ?? const <Track>[]),
       _clock = clock ?? DateTime.now {
    _rebuildIndex();
  }

  final List<Track> _tracks;
  final Map<String, Track> _tracksById = <String, Track>{};
  final Map<String, Track> _detachedActiveTracks = <String, Track>{};
  final TrackRepository? _trackRepository;
  final DateTime Function() _clock;
  final VoidCallback _onMutated;
  final ValueChanged<PersistenceFailure> _onFailure;
  final VoidCallback? _onTrackPersisted;

  Future<void> _writeChain = Future<void>.value();
  bool _disposed = false;

  /// All local tracks currently loaded in memory.
  List<Track> get tracks => List<Track>.unmodifiable(_tracks);

  /// Returns the [Track] matching [trackId] in O(1) time, checking detached
  /// active tracks when playback continues after storage deletion.
  Track? findById(String trackId) =>
      _tracksById[trackId] ?? _detachedActiveTracks[trackId];

  /// Resolves [trackIds] into [Track] objects in O(n) time, ensuring
  /// [fallback] is included when present.
  List<Track> tracksForIds(List<String> trackIds, {Track? fallback}) {
    final List<Track> resolved = <Track>[];

    for (final String id in trackIds) {
      final Track? found = _tracksById[id];

      if (found != null) {
        resolved.add(found);
      } else if (fallback != null && fallback.id == id) {
        resolved.add(fallback);
      }
    }

    return resolved;
  }

  /// Resolves persisted [trackIds] authoritatively from SQLite when configured
  /// and merges any newly fetched tracks into memory.
  Future<List<Track>> resolveTracksForRestore(List<String> trackIds) async {
    final TrackRepository? repository = _trackRepository;

    if (repository == null) {
      return tracksForIds(trackIds);
    }

    final List<Track> fetched = await repository.getTracksByIds(trackIds);

    if (fetched.isNotEmpty) {
      bool addedAny = false;

      for (final Track track in fetched) {
        if (!_tracksById.containsKey(track.id)) {
          _tracks.add(track);
          _tracksById[track.id] = track;
          addedAny = true;
        }
      }

      if (addedAny) {
        _onMutated();
      }
    }

    return fetched;
  }

  /// Replaces the entire in-memory track list with [tracks] and rebuilds the
  /// O(1) lookup index.
  void replaceTracks(List<Track> tracks) {
    _tracks
      ..clear()
      ..addAll(tracks);
    _detachedActiveTracks.clear();
    _rebuildIndex();
  }

  /// Retains [track] solely for active-track metadata resolution ([findById])
  /// without re-adding it to [tracks], so the player UI stays populated while
  /// an engine-refused track finishes playing.
  void retainDetachedActiveTrack(Track track) {
    if (!_tracksById.containsKey(track.id)) {
      _detachedActiveTracks[track.id] = track;
    }
  }

  /// Temporarily retains [track] in memory while an active-track engine queue
  /// removal is still in flight so `currentTrack` does not flicker to `null`.
  void retainTransientTrack(Track track) {
    if (!_tracksById.containsKey(track.id)) {
      _tracks.add(track);
      _tracksById[track.id] = track;
    }
  }

  /// Removes a previously retained transient track [trackId] from memory.
  bool dropTransientTrack(String trackId) {
    if (_tracksById.remove(trackId) == null) {
      return false;
    }

    _tracks.removeWhere((Track item) => item.id == trackId);
    return true;
  }

  /// Removes [trackId] from memory and the lookup index.
  void removeTrack(String trackId) {
    if (_tracksById.remove(trackId) != null) {
      _tracks.removeWhere((Track item) => item.id == trackId);
    }
  }

  /// Toggles the favorite flag for [trackId] optimistically, awaits SQLite
  /// persistence when wired, and rolls back only that track if persistence
  /// fails.
  ///
  /// Returns the persisted favorite state (`true` or `false`), or `null` if
  /// [trackId] was not found or persistence failed.
  Future<bool?> toggleFavorite(String trackId) async {
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);

    if (index < 0) {
      return null;
    }

    final Track previous = _tracks[index];
    final Track updated = previous.copyWith(isFavorite: !previous.isFavorite);
    _tracks[index] = updated;
    _tracksById[trackId] = updated;
    _onMutated();

    final TrackRepository? repository = _trackRepository;

    if (repository == null) {
      return updated.isFavorite;
    }

    final bool persisted = await _enqueueWrite(
      operation: 'persist favorite for $trackId',
      userMessage: 'Could not update favorite for "${updated.title}"',
      action: () => repository.setFavorite(
        trackId,
        isFavorite: updated.isFavorite,
      ),
    );

    if (!persisted) {
      if (!_disposed) {
        final int currentIndex = _tracks.indexWhere(
          (Track item) => item.id == trackId,
        );
        if (currentIndex >= 0 &&
            _tracks[currentIndex].isFavorite == updated.isFavorite) {
          final Track reverted = _tracks[currentIndex].copyWith(
            isFavorite: previous.isFavorite,
          );
          _tracks[currentIndex] = reverted;
          _tracksById[trackId] = reverted;
          _onMutated();
        }
      }
      return null;
    }

    _onTrackPersisted?.call();
    return updated.isFavorite;
  }

  /// Updates in-memory playback counters and persists `last_played_at` /
  /// `play_count` to SQLite when wired.
  void recordTrackPlayback(String trackId) {
    final DateTime now = _clock();
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);

    if (index >= 0) {
      final Track updated = _tracks[index].copyWith(
        lastPlayedAt: now,
        playCount: _tracks[index].playCount + 1,
      );
      _tracks[index] = updated;
      _tracksById[trackId] = updated;
    }

    final TrackRepository? repository = _trackRepository;

    if (repository != null) {
      unawaited(
        _enqueueWrite(
          operation: 'record playback for $trackId',
          userMessage: 'Could not update listening history',
          action: () => repository.recordPlayback(trackId, playedAt: now),
        ),
      );
      _onTrackPersisted?.call();
    }
  }

  /// Waits for all queued track SQLite writes to complete.
  Future<void> flush() => _writeChain;

  /// Marks this catalog disposed so late async callbacks do not mutate state.
  void dispose() {
    _disposed = true;
  }

  /// Rebuilds the O(1) [_tracksById] map from [_tracks].
  void _rebuildIndex() {
    _tracksById
      ..clear()
      ..addEntries(
        _tracks.map(
          (Track track) => MapEntry<String, Track>(track.id, track),
        ),
      );
  }

  /// Appends a track-table mutation to [_writeChain] and returns whether it
  /// succeeded.
  Future<bool> _enqueueWrite({
    required String operation,
    required String userMessage,
    required Future<Object?> Function() action,
  }) {
    final Completer<bool> completer = Completer<bool>();

    _writeChain = _writeChain.then((_) async {
      try {
        await action();
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      } catch (error) {
        if (!_disposed) {
          _onFailure(
            PersistenceFailure(
              operation: operation,
              message: userMessage,
              cause: error,
            ),
          );
        }
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      }
    });

    return completer.future;
  }
}
