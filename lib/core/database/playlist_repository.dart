import 'package:sqflite/sqflite.dart';

import '../models/playlist.dart';
import '../models/track.dart';
import 'melodica_database.dart';
import 'melodica_schema.dart';
import 'playlist_tracks_dao.dart';
import 'sqlite_in_clause.dart';
import 'track_sql_mapper.dart';

/// Typed SQLite repository for user playlists and ordered playlist track
/// memberships across `playlists` and `playlist_tracks`.
class PlaylistRepository {
  /// Creates a [PlaylistRepository] backed by [database].
  const PlaylistRepository(this._database);

  final MelodicaDatabase _database;

  /// Creates and persists a new user [Playlist] with [id], [name], and optional
  /// deduplicated [initialTrackIds].
  ///
  /// Throws an [ArgumentError] if [name] is blank after trimming.
  Future<Playlist> createPlaylist({
    required String id,
    required String name,
    List<String> initialTrackIds = const <String>[],
    DateTime? now,
  }) async {
    final String trimmed = name.trim();

    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Playlist name cannot be empty.');
    }

    final DateTime timestamp = now ?? DateTime.now();
    final int timestampMs = timestamp.millisecondsSinceEpoch;
    final List<String> uniqueTrackIds = _deduplicateIds(initialTrackIds);
    final Database db = await _database.open();
    late final List<String> persistedTrackIds;

    await db.transaction((Transaction txn) async {
      await txn.insert(
        MelodicaSchema.playlistsTable,
        <String, Object?>{
          'id': id,
          'name': trimmed,
          'created_at': timestampMs,
          'updated_at': timestampMs,
        },
      );
      persistedTrackIds = await _filterExistingTrackIds(txn, uniqueTrackIds);
      await PlaylistTracksDao.insertInitialTracks(
        txn,
        playlistId: id,
        trackIds: persistedTrackIds,
        addedAtMs: timestampMs,
      );
    });

    return Playlist(
      id: id,
      name: trimmed,
      kind: PlaylistKind.user,
      trackIds: List<String>.unmodifiable(persistedTrackIds),
      createdAt: timestamp,
      updatedAt: timestamp,
    );
  }

  /// Fetches all user playlists in creation order with their ordered track IDs.
  Future<List<Playlist>> getAllPlaylists() async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.playlistsTable,
      orderBy: 'created_at ASC, id ASC',
    );

    return _hydratePlaylists(db, rows);
  }

  /// Fetches the user playlist matching [id], or `null` if it does not exist.
  Future<Playlist?> getPlaylistById(String id) async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.playlistsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    final List<String> trackIds = await PlaylistTracksDao.loadTrackIds(db, id);
    return _playlistFromRow(rows.first, trackIds);
  }

  /// Fetches the ordered [Track] instances belonging to [playlistId].
  Future<List<Track>> getTracksForPlaylist(String playlistId) async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.rawQuery(
      '''
      SELECT t.*
      FROM ${MelodicaSchema.playlistTracksTable} pt
      INNER JOIN ${MelodicaSchema.tracksTable} t ON t.id = pt.track_id
      WHERE pt.playlist_id = ?
      ORDER BY pt.position ASC
      ''',
      <Object?>[playlistId],
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Renames playlist [id] to [newName] and updates `updated_at`.
  ///
  /// Returns `false` if [newName] is blank or [id] does not exist.
  Future<bool> renamePlaylist(
    String id,
    String newName, {
    DateTime? updatedAt,
  }) async {
    final String trimmed = newName.trim();

    if (trimmed.isEmpty) {
      return false;
    }

    final Database db = await _database.open();
    final int timestampMs = (updatedAt ?? DateTime.now()).millisecondsSinceEpoch;
    final int updated = await db.update(
      MelodicaSchema.playlistsTable,
      <String, Object?>{
        'name': trimmed,
        'updated_at': timestampMs,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );

    return updated > 0;
  }

  /// Deletes playlist [id] (cascading to `playlist_tracks` without deleting
  /// underlying tracks) and returns `true` when removed.
  Future<bool> deletePlaylist(String id) async {
    final Database db = await _database.open();
    final int deleted = await db.delete(
      MelodicaSchema.playlistsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );

    return deleted > 0;
  }

  /// Appends [trackId] to the end of [playlistId] if not already present.
  ///
  /// Returns `true` when [trackId] was newly added.
  Future<bool> addTrackToPlaylist(
    String playlistId,
    String trackId, {
    DateTime? addedAt,
  }) async {
    final Database db = await _database.open();
    final int timestampMs = (addedAt ?? DateTime.now()).millisecondsSinceEpoch;

    return db.transaction((Transaction txn) async {
      if (!await _playlistExists(txn, playlistId)) {
        return false;
      }

      final List<String> existing = await PlaylistTracksDao.loadTrackIds(
        txn,
        playlistId,
      );

      if (existing.contains(trackId)) {
        return false;
      }

      final int nextPosition = await PlaylistTracksDao.nextAppendPosition(
        txn,
        playlistId,
      );
      await PlaylistTracksDao.insertTrackAt(
        txn,
        playlistId: playlistId,
        trackId: trackId,
        position: nextPosition,
        addedAtMs: timestampMs,
      );
      await _touchPlaylist(txn, playlistId, timestampMs);
      return true;
    });
  }

  /// Removes [trackId] from [playlistId] and compacts remaining `position`
  /// indices starting from `0`.
  Future<bool> removeTrackFromPlaylist(
    String playlistId,
    String trackId, {
    DateTime? updatedAt,
  }) async {
    final Database db = await _database.open();
    final int timestampMs = (updatedAt ?? DateTime.now()).millisecondsSinceEpoch;

    return db.transaction((Transaction txn) async {
      final List<String> current = await PlaylistTracksDao.loadTrackIds(
        txn,
        playlistId,
      );

      if (!current.remove(trackId)) {
        return false;
      }

      await PlaylistTracksDao.deleteTrack(txn, playlistId, trackId);
      await PlaylistTracksDao.rewritePositions(txn, playlistId, current);
      await _touchPlaylist(txn, playlistId, timestampMs);
      return true;
    });
  }

  /// Moves the track at [oldIndex] to [newIndex] within [playlistId] and
  /// persists normalized `0..n-1` positions.
  Future<bool> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex, {
    DateTime? updatedAt,
  }) async {
    final Database db = await _database.open();
    final int timestampMs = (updatedAt ?? DateTime.now()).millisecondsSinceEpoch;

    return db.transaction((Transaction txn) async {
      final List<String> ordered = await PlaylistTracksDao.loadTrackIds(
        txn,
        playlistId,
      );

      if (oldIndex < 0 ||
          oldIndex >= ordered.length ||
          newIndex < 0 ||
          newIndex >= ordered.length ||
          oldIndex == newIndex) {
        return false;
      }

      final String movedId = ordered.removeAt(oldIndex);
      ordered.insert(newIndex, movedId);

      await PlaylistTracksDao.rewritePositions(txn, playlistId, ordered);
      await _touchPlaylist(txn, playlistId, timestampMs);
      return true;
    });
  }

  /// Synchronizes [trackId] membership across all user playlists so it is
  /// present in every playlist whose ID is in [selectedPlaylistIds] and absent
  /// from all others.
  Future<bool> setTrackPlaylists(
    String trackId,
    Set<String> selectedPlaylistIds, {
    DateTime? updatedAt,
  }) async {
    final Database db = await _database.open();
    final int timestampMs = (updatedAt ?? DateTime.now()).millisecondsSinceEpoch;

    return db.transaction((Transaction txn) async {
      final List<Map<String, Object?>> playlistRows = await txn.query(
        MelodicaSchema.playlistsTable,
        columns: const <String>['id'],
        orderBy: 'created_at ASC, id ASC',
      );

      if (playlistRows.isEmpty) {
        return false;
      }

      final List<String> allPlaylistIds = playlistRows
          .map((Map<String, Object?> row) => row['id']! as String)
          .toList(growable: false);
      final Map<String, List<String>> trackIdsByPlaylist =
          await PlaylistTracksDao.loadTrackIdsByPlaylist(txn, allPlaylistIds);
      bool changed = false;

      for (final String playlistId in allPlaylistIds) {
        final List<String> trackIds =
            trackIdsByPlaylist[playlistId] ?? <String>[];
        final bool shouldContain = selectedPlaylistIds.contains(playlistId);
        final bool currentlyContains = trackIds.contains(trackId);

        if (shouldContain && !currentlyContains) {
          final int nextPosition = await PlaylistTracksDao.nextAppendPosition(
            txn,
            playlistId,
          );
          await PlaylistTracksDao.insertTrackAt(
            txn,
            playlistId: playlistId,
            trackId: trackId,
            position: nextPosition,
            addedAtMs: timestampMs,
          );
          await _touchPlaylist(txn, playlistId, timestampMs);
          changed = true;
        } else if (!shouldContain && currentlyContains) {
          trackIds.remove(trackId);
          await PlaylistTracksDao.deleteTrack(txn, playlistId, trackId);
          await PlaylistTracksDao.rewritePositions(txn, playlistId, trackIds);
          await _touchPlaylist(txn, playlistId, timestampMs);
          changed = true;
        }
      }

      return changed;
    });
  }

  /// Performs a case-insensitive substring search across user playlist names,
  /// optionally capped at [limit] rows.
  Future<List<Playlist>> searchPlaylists(String query, {int? limit}) async {
    final String trimmed = query.trim();

    if (trimmed.isEmpty) {
      return const <Playlist>[];
    }

    final String pattern = '%${TrackSqlMapper.escapeLikeWildcards(trimmed)}%';
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.playlistsTable,
      where: r"name LIKE ? ESCAPE '\'",
      whereArgs: <Object?>[pattern],
      orderBy: 'name COLLATE NOCASE ASC, id ASC',
      limit: limit,
    );

    return _hydratePlaylists(db, rows);
  }

  /// Hydrates `playlists` [rows] with their ordered `track_id` lists.
  static Future<List<Playlist>> _hydratePlaylists(
    DatabaseExecutor executor,
    List<Map<String, Object?>> rows,
  ) async {
    if (rows.isEmpty) {
      return const <Playlist>[];
    }

    final Map<String, List<String>> trackIdsByPlaylist =
        await PlaylistTracksDao.loadTrackIdsByPlaylist(
          executor,
          rows
              .map((Map<String, Object?> row) => row['id']! as String)
              .toList(growable: false),
        );

    return List<Playlist>.unmodifiable(
      rows.map(
        (Map<String, Object?> row) => _playlistFromRow(
          row,
          trackIdsByPlaylist[row['id']! as String] ?? const <String>[],
        ),
      ),
    );
  }

  /// Filters [trackIds] to IDs that currently exist in `tracks` while
  /// preserving order so stale IDs from raced deletions do not violate the
  /// `playlist_tracks.track_id` foreign key.
  static Future<List<String>> _filterExistingTrackIds(
    DatabaseExecutor executor,
    List<String> trackIds,
  ) async {
    if (trackIds.isEmpty) {
      return const <String>[];
    }

    final List<Map<String, Object?>> rows = await SqliteInClause.queryRows(
      executor,
      table: MelodicaSchema.tracksTable,
      column: 'id',
      ids: trackIds,
      columns: const <String>['id'],
    );
    final Set<String> existing = <String>{
      for (final Map<String, Object?> row in rows) row['id']! as String,
    };

    return trackIds
        .where(existing.contains)
        .toList(growable: false);
  }

  /// Checks whether a row with [playlistId] exists in `playlists`.
  static Future<bool> _playlistExists(
    DatabaseExecutor executor,
    String playlistId,
  ) async {
    final List<Map<String, Object?>> rows = await executor.query(
      MelodicaSchema.playlistsTable,
      columns: const <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[playlistId],
      limit: 1,
    );

    return rows.isNotEmpty;
  }

  /// Updates `updated_at` on [playlistId] to [timestampMs].
  static Future<void> _touchPlaylist(
    DatabaseExecutor executor,
    String playlistId,
    int timestampMs,
  ) async {
    await executor.update(
      MelodicaSchema.playlistsTable,
      <String, Object?>{'updated_at': timestampMs},
      where: 'id = ?',
      whereArgs: <Object?>[playlistId],
    );
  }

  /// Deduplicates [ids] while preserving first-seen order.
  static List<String> _deduplicateIds(List<String> ids) {
    final Set<String> seen = <String>{};
    final List<String> unique = <String>[];

    for (final String id in ids) {
      if (seen.add(id)) {
        unique.add(id);
      }
    }

    return unique;
  }

  /// Maps a raw `playlists` [row] and ordered [trackIds] into a [Playlist].
  static Playlist _playlistFromRow(
    Map<String, Object?> row,
    List<String> trackIds,
  ) {
    return Playlist(
      id: row['id']! as String,
      name: row['name']! as String,
      kind: PlaylistKind.user,
      trackIds: List<String>.unmodifiable(trackIds),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row['updated_at']! as int),
    );
  }
}
