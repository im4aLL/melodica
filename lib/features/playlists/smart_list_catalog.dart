import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/database/track_repository.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import 'smart_lists_query_service.dart';

/// Owns the live SQLite smart-list snapshot, memoized standalone fallback, and
/// epoch-guarded refresh lifecycle.
class SmartListCatalog {
  /// Creates a [SmartListCatalog] backed by optional [trackRepository].
  SmartListCatalog({
    TrackRepository? trackRepository,
    required this._awaitTrackWrites,
    required this._buildFallback,
    required this._onUpdated,
    required this._onFailure,
  }) : _queryService = trackRepository != null
           ? SmartListsQueryService(trackRepository: trackRepository)
           : null;

  final SmartListsQueryService? _queryService;
  final Future<void> Function() _awaitTrackWrites;
  final List<Playlist> Function() _buildFallback;
  final VoidCallback _onUpdated;
  final ValueChanged<PersistenceFailure> _onFailure;

  SmartListsSnapshot? _liveSnapshot;
  List<Playlist>? _cachedFallback;
  int _cachedFallbackVersion = -1;
  final Set<Future<void>> _activeRefreshes = <Future<void>>{};
  int _refreshEpoch = 0;
  bool _disposed = false;

  /// Returns the live SQLite smart lists when loaded, or memoized fallback
  /// smart lists keyed by [catalogVersion] in standalone mode.
  List<Playlist> smartLists(int catalogVersion) {
    final SmartListsSnapshot? live = _liveSnapshot;

    if (live != null) {
      return live.playlists;
    }

    return _fallbackLists(catalogVersion);
  }

  /// Looks up a built-in smart list by [playlistId], or `null` if not a smart
  /// list.
  Playlist? findById(String playlistId, int catalogVersion) {
    if (!SmartListsSnapshot.allIds.contains(playlistId)) {
      return null;
    }

    final Playlist? live = _liveSnapshot?.findById(playlistId);

    if (live != null) {
      return live;
    }

    for (final Playlist fallback in _fallbackLists(catalogVersion)) {
      if (fallback.id == playlistId) {
        return fallback;
      }
    }

    return null;
  }

  /// Returns the SQLite-resolved tracks for smart list [playlistId], or `null`
  /// when no live snapshot has been loaded yet.
  List<Track>? liveTracksForId(String playlistId) =>
      _liveSnapshot?.tracksForId(playlistId);

  /// Schedules an asynchronous SQLite refresh while retaining any existing
  /// [_liveSnapshot] so the UI never flickers to the fallback list.
  void scheduleRefresh() {
    if (_queryService == null || _disposed) {
      return;
    }

    unawaited(refresh());
  }

  /// Refreshes Favorites, Recently Added, and Recently Played directly from
  /// SQLite after awaiting any queued track writes.
  ///
  /// Tracks itself in [_activeRefreshes] so [flush] covers both scheduled and
  /// direct refresh calls.
  Future<void> refresh() {
    final SmartListsQueryService? service = _queryService;

    if (service == null || _disposed) {
      return Future<void>.value();
    }

    final Future<void> run = _runRefresh(service);
    _activeRefreshes.add(run);
    unawaited(run.whenComplete(() => _activeRefreshes.remove(run)));
    return run;
  }

  /// Waits until all in-flight and newly scheduled smart-list refreshes have
  /// settled.
  Future<void> flush() async {
    while (_activeRefreshes.isNotEmpty) {
      await Future.wait(_activeRefreshes.toList(growable: false));
    }
  }

  /// Marks this catalog disposed so late async callbacks do not mutate state.
  void dispose() {
    _disposed = true;
  }

  /// Executes a single epoch-guarded SQLite smart-list load, reporting errors
  /// via [_onFailure] while retaining the previous snapshot.
  Future<void> _runRefresh(SmartListsQueryService service) async {
    final int requestEpoch = ++_refreshEpoch;

    try {
      await _awaitTrackWrites();

      if (_disposed || requestEpoch != _refreshEpoch) {
        return;
      }

      final SmartListsSnapshot snapshot = await service.load();

      if (_disposed || requestEpoch != _refreshEpoch) {
        return;
      }

      _liveSnapshot = snapshot;
      _onUpdated();
    } catch (error) {
      if (!_disposed && requestEpoch == _refreshEpoch) {
        _onFailure(
          PersistenceFailure(
            operation: 'refresh smart lists',
            message: 'Could not refresh smart lists',
            cause: error,
          ),
        );
      }
    }
  }

  /// Returns memoized fallback smart lists rebuilt only when [catalogVersion]
  /// advances.
  List<Playlist> _fallbackLists(int catalogVersion) {
    if (_cachedFallback == null || _cachedFallbackVersion != catalogVersion) {
      _cachedFallback = _buildFallback();
      _cachedFallbackVersion = catalogVersion;
    }

    return _cachedFallback!;
  }
}
