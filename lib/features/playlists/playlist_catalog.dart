import 'package:flutter/foundation.dart';

import '../../core/database/playlist_repository.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import 'playlist_persistence_coordinator.dart';
import 'playlist_store.dart';

/// Owns user-created playlist state, serialized SQLite persistence, and
/// targeted per-playlist rollback so a failed write never clobbers unrelated
/// concurrent mutations.
class PlaylistCatalog {
  /// Creates a [PlaylistCatalog] with optional SQLite [playlistRepository].
  PlaylistCatalog({
    List<Playlist>? initialPlaylists,
    PlaylistRepository? playlistRepository,
    DateTime Function()? clock,
    required this._onMutated,
    required ValueChanged<PersistenceFailure> onFailure,
  }) : _store = PlaylistStore(initialPlaylists: initialPlaylists),
       _clock = clock ?? DateTime.now,
       _coordinator = playlistRepository != null
           ? PlaylistPersistenceCoordinator(
               repository: playlistRepository,
               onFailure: onFailure,
             )
           : null;

  final PlaylistStore _store;
  final DateTime Function() _clock;
  final VoidCallback _onMutated;
  final PlaylistPersistenceCoordinator? _coordinator;
  bool _disposed = false;

  /// User-created playlists in display order.
  List<Playlist> get userPlaylists => _store.userPlaylists;

  /// Looks up a user playlist directly by [playlistId], or `null` if absent.
  Playlist? findUserPlaylistById(String playlistId) =>
      _store.findUserPlaylistById(playlistId);

  /// Derives standalone fallback smart lists from [tracks] using the shared
  /// recency limit and ordering rules.
  List<Playlist> buildFallbackSmartLists(List<Track> tracks) =>
      _store.buildSmartLists(tracks);

  /// Replaces all stored user playlists with [playlists].
  void replaceAll(List<Playlist> playlists) {
    _store.replaceAll(playlists);
  }

  /// Removes [trackId] from every user playlist in memory.
  void removeTrackFromAll(String trackId) {
    _store.removeTrackFromAll(trackId);
  }

  /// Creates a new user playlist named [name] and awaits SQLite persistence,
  /// rolling back only the created playlist if persistence fails.
  ///
  /// Returns the created [Playlist], or `null` if persistence failed.
  Future<Playlist?> createPlaylist(
    String name, {
    List<String> initialTrackIds = const <String>[],
  }) async {
    final Playlist created = _store.createPlaylist(
      name,
      initialTrackIds: initialTrackIds,
    );
    final bool ok = await _persistWithRollback(
      persist: (PlaylistPersistenceCoordinator coordinator) =>
          coordinator.createPlaylist(created),
      rollback: () => _store.deletePlaylist(created.id),
    );

    return ok ? created : null;
  }

  /// Renames user playlist [playlistId] to [newName] and awaits SQLite
  /// persistence, rolling back only [playlistId]'s name on failure.
  Future<bool> renamePlaylist(String playlistId, String newName) async {
    final Playlist? before = _store.findUserPlaylistById(playlistId);

    if (before == null || !_store.renamePlaylist(playlistId, newName)) {
      return false;
    }

    final String optimisticName = newName.trim();
    return _persistWithRollback(
      persist: (PlaylistPersistenceCoordinator coordinator) =>
          coordinator.renamePlaylist(
            playlistId,
            optimisticName,
            updatedAt: _clock(),
          ),
      rollback: () {
        final Playlist? current = _store.findUserPlaylistById(playlistId);
        if (current == null || current.name != optimisticName) {
          return false;
        }
        _store.upsertUserPlaylist(
          current.copyWith(name: before.name, updatedAt: before.updatedAt),
        );
        return true;
      },
    );
  }

  /// Deletes user playlist [playlistId] without touching audio files and awaits
  /// SQLite persistence, re-inserting only [playlistId] on failure.
  Future<bool> deletePlaylist(String playlistId) async {
    final int previousIndex = _store.indexOfUserPlaylist(playlistId);
    final Playlist? before = _store.findUserPlaylistById(playlistId);

    if (before == null || !_store.deletePlaylist(playlistId)) {
      return false;
    }

    return _persistWithRollback(
      persist: (PlaylistPersistenceCoordinator coordinator) =>
          coordinator.deletePlaylist(playlistId, playlistName: before.name),
      rollback: () {
        if (_store.findUserPlaylistById(playlistId) != null) {
          return false;
        }
        _store.upsertUserPlaylist(before, insertIndex: previousIndex);
        return true;
      },
    );
  }

  /// Reorders a track inside user playlist [playlistId] from [oldIndex] to
  /// [newIndex] and awaits SQLite persistence, restoring only [playlistId]'s
  /// prior track order on failure.
  Future<bool> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final Playlist? before = _store.findUserPlaylistById(playlistId);

    if (before == null ||
        !_store.reorderTracks(playlistId, oldIndex, newIndex)) {
      return false;
    }

    final List<String> optimisticOrder =
        _store.findUserPlaylistById(playlistId)?.trackIds ?? const <String>[];
    return _persistWithRollback(
      persist: (PlaylistPersistenceCoordinator coordinator) =>
          coordinator.reorderPlaylistTracks(
            playlistId,
            oldIndex,
            newIndex,
            updatedAt: _clock(),
          ),
      rollback: () => _rollbackTracksIfUnchanged(
        playlistId: playlistId,
        expectedTracks: optimisticOrder,
        before: before,
      ),
    );
  }

  /// Removes [trackId] from user playlist [playlistId] and awaits SQLite
  /// persistence, restoring only [playlistId]'s prior tracks on failure.
  Future<bool> removeTrackFromPlaylist(
    String playlistId,
    String trackId,
  ) async {
    final Playlist? before = _store.findUserPlaylistById(playlistId);

    if (before == null ||
        !_store.removeTrackFromPlaylist(playlistId, trackId)) {
      return false;
    }

    final List<String> optimisticTracks =
        _store.findUserPlaylistById(playlistId)?.trackIds ?? const <String>[];
    return _persistWithRollback(
      persist: (PlaylistPersistenceCoordinator coordinator) =>
          coordinator.removeTrackFromPlaylist(
            playlistId,
            trackId,
            updatedAt: _clock(),
          ),
      rollback: () => _rollbackTracksIfUnchanged(
        playlistId: playlistId,
        expectedTracks: optimisticTracks,
        before: before,
      ),
    );
  }

  /// Synchronizes [trackId] membership across all user playlists to match
  /// [selectedPlaylistIds] and awaits SQLite persistence, reverting only the
  /// playlists toggled by this operation if persistence fails.
  Future<bool> setTrackPlaylists(
    String trackId,
    Set<String> selectedPlaylistIds,
  ) async {
    final Map<String, Playlist> beforeById = <String, Playlist>{
      for (final Playlist p in _store.userPlaylists) p.id: p,
    };

    if (!_store.setTrackPlaylists(trackId, selectedPlaylistIds)) {
      return true;
    }

    final Map<String, List<String>> toggledOptimistic = <String, List<String>>{
      for (final Playlist updated in _store.userPlaylists)
        if (beforeById[updated.id] case final Playlist prior
            when !listEquals(prior.trackIds, updated.trackIds))
          updated.id: updated.trackIds,
    };

    return _persistWithRollback(
      persist: (PlaylistPersistenceCoordinator coordinator) =>
          coordinator.setTrackPlaylists(
            trackId,
            selectedPlaylistIds,
            updatedAt: _clock(),
          ),
      rollback: () {
        bool revertedAny = false;

        for (final MapEntry<String, List<String>> entry
            in toggledOptimistic.entries) {
          final Playlist? prior = beforeById[entry.key];
          if (prior != null &&
              _rollbackTracksIfUnchanged(
                playlistId: entry.key,
                expectedTracks: entry.value,
                before: prior,
              )) {
            revertedAny = true;
          }
        }

        return revertedAny;
      },
    );
  }

  /// Waits for all queued playlist SQLite writes to complete.
  Future<void> flush() => _coordinator?.flush() ?? Future<void>.value();

  /// Marks this catalog disposed so late async callbacks do not mutate state.
  void dispose() {
    _disposed = true;
  }

  /// Notifies listeners of an optimistic mutation, persists via [_coordinator],
  /// and runs [rollback] if persistence fails while not disposed.
  Future<bool> _persistWithRollback({
    required Future<bool> Function(PlaylistPersistenceCoordinator coordinator)
    persist,
    required bool Function() rollback,
  }) async {
    _onMutated();

    final PlaylistPersistenceCoordinator? coordinator = _coordinator;

    if (coordinator == null) {
      return true;
    }

    final bool ok = await persist(coordinator);

    if (!ok && !_disposed && rollback()) {
      _onMutated();
    }

    return ok;
  }

  /// Restores [before]'s track list on [playlistId] only when its current
  /// track list still matches [expectedTracks].
  bool _rollbackTracksIfUnchanged({
    required String playlistId,
    required List<String> expectedTracks,
    required Playlist before,
  }) {
    final Playlist? current = _store.findUserPlaylistById(playlistId);
    if (current == null || !listEquals(current.trackIds, expectedTracks)) {
      return false;
    }

    _store.upsertUserPlaylist(
      current.copyWith(trackIds: before.trackIds, updatedAt: before.updatedAt),
    );
    return true;
  }
}
