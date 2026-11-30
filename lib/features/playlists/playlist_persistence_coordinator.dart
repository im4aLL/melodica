import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/database/playlist_repository.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/models/playlist.dart';

/// Serializes user playlist mutations to [PlaylistRepository] in strict FIFO
/// order so rapid UI actions (such as inline playlist creation followed by
/// immediate track membership saves or reorders) never race in SQLite.
///
/// Failures are surfaced via each method's returned `Future<bool>`,
/// [lastFailure], and the optional [onFailure] callback rather than being
/// swallowed silently.
class PlaylistPersistenceCoordinator {
  /// Creates a [PlaylistPersistenceCoordinator] backed by [repository].
  PlaylistPersistenceCoordinator({
    required this._repository,
    this.onFailure,
  });

  final PlaylistRepository _repository;

  /// Optional listener invoked whenever a queued SQLite playlist write fails.
  final ValueChanged<PersistenceFailure>? onFailure;

  Future<void> _writeChain = Future<void>.value();

  /// Persists a newly created user [playlist] and its initial track IDs.
  ///
  /// Returns `true` when SQLite persisted the playlist, or `false` on failure.
  Future<bool> createPlaylist(Playlist playlist) {
    return _enqueue(
      operation: 'create playlist ${playlist.id}',
      userMessage: 'Could not save playlist "${playlist.name}"',
      action: () => _repository.createPlaylist(
        id: playlist.id,
        name: playlist.name,
        initialTrackIds: playlist.trackIds,
        now: playlist.createdAt,
      ),
    );
  }

  /// Persists a rename of user playlist [playlistId] to [newName].
  ///
  /// Returns `true` when SQLite updated the playlist, or `false` on failure.
  Future<bool> renamePlaylist(
    String playlistId,
    String newName, {
    DateTime? updatedAt,
  }) {
    return _enqueue(
      operation: 'rename playlist $playlistId',
      userMessage: 'Could not rename playlist to "$newName"',
      action: () => _repository.renamePlaylist(
        playlistId,
        newName,
        updatedAt: updatedAt,
      ),
    );
  }

  /// Persists deletion of user playlist [playlistId] without deleting any
  /// underlying audio tracks.
  ///
  /// Returns `true` when SQLite deleted the playlist, or `false` on failure.
  Future<bool> deletePlaylist(String playlistId, {String? playlistName}) {
    final String label = playlistName != null ? '"$playlistName"' : 'playlist';
    return _enqueue(
      operation: 'delete playlist $playlistId',
      userMessage: 'Could not delete $label',
      action: () => _repository.deletePlaylist(playlistId),
    );
  }

  /// Persists a track reorder inside [playlistId] from [oldIndex] to
  /// [newIndex].
  ///
  /// Returns `true` when SQLite persisted the new order, or `false` on failure.
  Future<bool> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex, {
    DateTime? updatedAt,
  }) {
    return _enqueue(
      operation: 'reorder tracks in playlist $playlistId',
      userMessage: 'Could not save playlist order',
      action: () => _repository.reorderPlaylistTracks(
        playlistId,
        oldIndex,
        newIndex,
        updatedAt: updatedAt,
      ),
    );
  }

  /// Persists removal of [trackId] from user playlist [playlistId].
  ///
  /// Returns `true` when SQLite removed the track, or `false` on failure.
  Future<bool> removeTrackFromPlaylist(
    String playlistId,
    String trackId, {
    DateTime? updatedAt,
  }) {
    return _enqueue(
      operation: 'remove track $trackId from playlist $playlistId',
      userMessage: 'Could not remove track from playlist',
      action: () => _repository.removeTrackFromPlaylist(
        playlistId,
        trackId,
        updatedAt: updatedAt,
      ),
    );
  }

  /// Persists synchronized playlist memberships for [trackId] matching
  /// [selectedPlaylistIds].
  ///
  /// Returns `true` when SQLite updated memberships, or `false` on failure.
  Future<bool> setTrackPlaylists(
    String trackId,
    Set<String> selectedPlaylistIds, {
    DateTime? updatedAt,
  }) {
    final Set<String> snapshot = Set<String>.unmodifiable(selectedPlaylistIds);
    return _enqueue(
      operation: 'update playlist memberships for track $trackId',
      userMessage: 'Could not update playlists',
      action: () => _repository.setTrackPlaylists(
        trackId,
        snapshot,
        updatedAt: updatedAt,
      ),
    );
  }

  /// Waits for all queued playlist SQLite writes to complete.
  Future<void> flush() => _writeChain;

  /// Appends [action] to the serialized write chain and returns whether it
  /// succeeded without breaking subsequent queued writes.
  Future<bool> _enqueue({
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
        final PersistenceFailure failure = PersistenceFailure(
          operation: operation,
          message: userMessage,
          cause: error,
        );
        onFailure?.call(failure);
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      }
    });

    return completer.future;
  }
}
