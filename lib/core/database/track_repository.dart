import 'package:sqflite/sqflite.dart';

import '../models/track.dart';
import 'melodica_database.dart';
import 'melodica_schema.dart';
import 'sqlite_in_clause.dart';
import 'track_sql_mapper.dart';

/// Supported SQLite sort orders when querying local tracks.
enum TrackSortOrder {
  /// Alphabetical by track title (case-insensitive A-Z).
  titleAsc,

  /// Most recently added tracks first, with alphabetical tie-breaking.
  recentlyAdded,

  /// Alphabetical by artist (placing `'Unknown Artist'` last), then title.
  artist,
}

/// Typed SQLite repository for reading, indexing, searching, and mutating
/// [Track] records in `tracks`.
class TrackRepository {
  /// Creates a [TrackRepository] backed by [database].
  const TrackRepository(this._database);

  final MelodicaDatabase _database;

  /// Inserts [track] or updates an existing record in-place without triggering
  /// cascading deletes on `playlist_tracks`.
  Future<void> upsertTrack(Track track) async {
    final Database db = await _database.open();
    await db.rawInsert(
      TrackSqlMapper.upsertSql,
      TrackSqlMapper.toUpsertParameters(track),
    );
  }

  /// Inserts or updates every entry in [tracks] atomically inside a single
  /// transaction.
  Future<void> upsertTracks(List<Track> tracks) async {
    if (tracks.isEmpty) {
      return;
    }

    final Database db = await _database.open();
    await db.transaction((Transaction txn) async {
      final Batch batch = txn.batch();

      for (final Track track in tracks) {
        batch.rawInsert(
          TrackSqlMapper.upsertSql,
          TrackSqlMapper.toUpsertParameters(track),
        );
      }

      await batch.commit(noResult: true);
    });
  }

  /// Fetches the [Track] matching [id], or `null` if absent.
  Future<Track?> getTrackById(String id) async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return TrackSqlMapper.fromRow(rows.first);
  }

  /// Fetches tracks matching [ids] while preserving the caller's ordering and
  /// omitting any IDs that no longer exist in storage.
  Future<List<Track>> getTracksByIds(List<String> ids) async {
    if (ids.isEmpty) {
      return const <Track>[];
    }

    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await SqliteInClause.queryRows(
      db,
      table: MelodicaSchema.tracksTable,
      column: 'id',
      ids: ids,
    );

    final Map<String, Track> byId = <String, Track>{
      for (final Map<String, Object?> row in rows)
        row['id']! as String: TrackSqlMapper.fromRow(row),
    };

    return List<Track>.unmodifiable(<Track>[
      for (final String id in ids)
        if (byId[id] case final Track track) track,
    ]);
  }

  /// Fetches all indexed tracks ordered according to [sortOrder].
  Future<List<Track>> getAllTracks({
    TrackSortOrder sortOrder = TrackSortOrder.titleAsc,
  }) async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      orderBy: _orderByClause(sortOrder),
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Returns the total number of tracks currently indexed in `tracks`.
  Future<int> countTracks() async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM ${MelodicaSchema.tracksTable}',
    );
    return (result.first['total'] as int?) ?? 0;
  }

  /// Fetches all favorited tracks ordered alphabetically by title.
  Future<List<Track>> getFavoriteTracks() async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      where: 'is_favorite = 1',
      orderBy: 'title COLLATE NOCASE ASC, id ASC',
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Fetches up to [limit] most recently added tracks.
  Future<List<Track>> getRecentlyAddedTracks({int limit = 25}) async {
    if (limit <= 0) {
      return const <Track>[];
    }

    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      orderBy: 'date_added DESC, title COLLATE NOCASE ASC, id ASC',
      limit: limit,
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Fetches up to [limit] most recently played tracks, excluding tracks that
  /// have never been played.
  Future<List<Track>> getRecentlyPlayedTracks({int limit = 25}) async {
    if (limit <= 0) {
      return const <Track>[];
    }

    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      where: 'last_played_at IS NOT NULL',
      orderBy: 'last_played_at DESC, title COLLATE NOCASE ASC, id ASC',
      limit: limit,
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Sets the favorite flag for [trackId] to [isFavorite], returning `true`
  /// when an existing row was updated.
  Future<bool> setFavorite(String trackId, {required bool isFavorite}) async {
    final Database db = await _database.open();
    final int updated = await db.update(
      MelodicaSchema.tracksTable,
      <String, Object?>{'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: <Object?>[trackId],
    );

    return updated > 0;
  }

  /// Atomically toggles `is_favorite` for [trackId] and returns the resulting
  /// state, or `false` if [trackId] does not exist.
  Future<bool> toggleFavorite(String trackId) async {
    final Database db = await _database.open();

    return db.transaction((Transaction txn) async {
      final List<Map<String, Object?>> rows = await txn.query(
        MelodicaSchema.tracksTable,
        columns: const <String>['is_favorite'],
        where: 'id = ?',
        whereArgs: <Object?>[trackId],
        limit: 1,
      );

      if (rows.isEmpty) {
        return false;
      }

      final bool current = ((rows.first['is_favorite'] as int?) ?? 0) != 0;
      final bool next = !current;

      await txn.update(
        MelodicaSchema.tracksTable,
        <String, Object?>{'is_favorite': next ? 1 : 0},
        where: 'id = ?',
        whereArgs: <Object?>[trackId],
      );

      return next;
    });
  }

  /// Increments `play_count` and sets `last_played_at` for [trackId].
  ///
  /// Returns `true` when [trackId] exists and was updated.
  Future<bool> recordPlayback(String trackId, {DateTime? playedAt}) async {
    final Database db = await _database.open();
    final int timestampMs = (playedAt ?? DateTime.now()).millisecondsSinceEpoch;
    final int updated = await db.rawUpdate(
      '''
      UPDATE ${MelodicaSchema.tracksTable}
      SET play_count = play_count + 1,
          last_played_at = ?
      WHERE id = ?
      ''',
      <Object?>[timestampMs, trackId],
    );

    return updated > 0;
  }

  /// Performs a case-insensitive substring search across `title`, `artist`,
  /// `album_artist`, and `album`.
  ///
  /// Note: SQLite's built-in `LIKE` operator performs ASCII-only case folding
  /// unless the ICU extension is loaded, so non-ASCII letters match
  /// case-sensitively.
  Future<List<Track>> searchTracks(String query, {int? limit}) async {
    final String trimmed = query.trim();

    if (trimmed.isEmpty) {
      return const <Track>[];
    }

    final String pattern = '%${TrackSqlMapper.escapeLikeWildcards(trimmed)}%';
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      where: r'''
        title LIKE ? ESCAPE '\'
        OR artist LIKE ? ESCAPE '\'
        OR album_artist LIKE ? ESCAPE '\'
        OR album LIKE ? ESCAPE '\'
      ''',
      whereArgs: <Object?>[pattern, pattern, pattern, pattern],
      orderBy: 'title COLLATE NOCASE ASC, id ASC',
      limit: limit,
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Returns up to [limit] tracks whose effective album artist matches [query]
  /// using case-insensitive substring matching.
  ///
  /// Grouped album and song counts derived from these rows are exact up to
  /// [limit] matching rows and truncated beyond it.
  ///
  /// Note: SQLite's built-in `LIKE` operator performs ASCII-only case folding.
  Future<List<Track>> searchTracksByArtist(String query, {int? limit}) async {
    final String trimmed = query.trim();

    if (trimmed.isEmpty) {
      return const <Track>[];
    }

    final String pattern = '%${TrackSqlMapper.escapeLikeWildcards(trimmed)}%';
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      where: r'''
        (
          CASE
            WHEN TRIM(COALESCE(album_artist, '')) != '' THEN album_artist
            WHEN TRIM(artist) != '' THEN artist
            ELSE 'Unknown Artist'
          END
        ) LIKE ? ESCAPE '\'
      ''',
      whereArgs: <Object?>[pattern],
      orderBy: 'title COLLATE NOCASE ASC, id ASC',
      limit: limit,
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Returns up to [limit] non-single tracks belonging to named albums whose
  /// title or effective album artist matches [query] using case-insensitive
  /// substring matching.
  ///
  /// Grouped album track lists and counts derived from these rows are exact up
  /// to [limit] matching rows and truncated beyond it.
  ///
  /// Note: SQLite's built-in `LIKE` and `LOWER` operators perform ASCII-only
  /// case folding.
  Future<List<Track>> searchTracksByAlbum(String query, {int? limit}) async {
    final String trimmed = query.trim();

    if (trimmed.isEmpty) {
      return const <Track>[];
    }

    final String pattern = '%${TrackSqlMapper.escapeLikeWildcards(trimmed)}%';
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.tracksTable,
      where: r'''
        TRIM(album) != ''
        AND LOWER(TRIM(album)) != 'unknown album'
        AND (
          album LIKE ? ESCAPE '\'
          OR (
            CASE
              WHEN TRIM(COALESCE(album_artist, '')) != '' THEN album_artist
              WHEN TRIM(artist) != '' THEN artist
              ELSE 'Unknown Artist'
            END
          ) LIKE ? ESCAPE '\'
        )
      ''',
      whereArgs: <Object?>[pattern, pattern],
      orderBy: 'album COLLATE NOCASE ASC, disc_number ASC, track_number ASC, title COLLATE NOCASE ASC, id ASC',
      limit: limit,
    );

    return List<Track>.unmodifiable(rows.map(TrackSqlMapper.fromRow));
  }

  /// Deletes the track matching [id] (cascading to `playlist_tracks`) and
  /// returns `true` when a row was removed.
  Future<bool> deleteTrack(String id) async {
    final Database db = await _database.open();
    final int deleted = await db.delete(
      MelodicaSchema.tracksTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );

    return deleted > 0;
  }

  /// Deletes all tracks matching [ids] atomically inside a transaction and
  /// returns the number of removed rows.
  Future<int> deleteTracksByIds(Iterable<String> ids) async {
    final Database db = await _database.open();

    return SqliteInClause.deleteRows(
      db,
      table: MelodicaSchema.tracksTable,
      column: 'id',
      ids: ids,
    );
  }

  /// Builds the SQL `ORDER BY` clause for [sortOrder].
  static String _orderByClause(TrackSortOrder sortOrder) {
    return switch (sortOrder) {
      TrackSortOrder.titleAsc => 'title COLLATE NOCASE ASC, id ASC',
      TrackSortOrder.recentlyAdded =>
        'date_added DESC, title COLLATE NOCASE ASC, id ASC',
      TrackSortOrder.artist => '''
        CASE
          WHEN LOWER(TRIM(artist)) = 'unknown artist' OR TRIM(artist) = ''
          THEN 1
          ELSE 0
        END ASC,
        artist COLLATE NOCASE ASC,
        title COLLATE NOCASE ASC,
        id ASC
      ''',
    };
  }
}
