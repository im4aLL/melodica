import 'package:sqflite/sqflite.dart';

import 'melodica_schema.dart';
import 'sqlite_in_clause.dart';

/// Encapsulates ordered join-table queries and position maintenance on
/// `playlist_tracks` for `PlaylistRepository`.
abstract final class PlaylistTracksDao {
  /// Inserts deduplicated [trackIds] into [playlistId] at sequential `0..n-1`
  /// positions.
  static Future<void> insertInitialTracks(
    Transaction txn, {
    required String playlistId,
    required List<String> trackIds,
    required int addedAtMs,
  }) async {
    for (int i = 0; i < trackIds.length; i++) {
      await insertTrackAt(
        txn,
        playlistId: playlistId,
        trackId: trackIds[i],
        position: i,
        addedAtMs: addedAtMs,
      );
    }
  }

  /// Inserts a single `(playlist_id, track_id)` membership entry at [position].
  static Future<void> insertTrackAt(
    DatabaseExecutor executor, {
    required String playlistId,
    required String trackId,
    required int position,
    required int addedAtMs,
  }) async {
    await executor.insert(
      MelodicaSchema.playlistTracksTable,
      <String, Object?>{
        'playlist_id': playlistId,
        'track_id': trackId,
        'position': position,
        'added_at': addedAtMs,
      },
    );
  }

  /// Deletes `(playlist_id, track_id)` from `playlist_tracks`.
  static Future<void> deleteTrack(
    DatabaseExecutor executor,
    String playlistId,
    String trackId,
  ) async {
    await executor.delete(
      MelodicaSchema.playlistTracksTable,
      where: 'playlist_id = ? AND track_id = ?',
      whereArgs: <Object?>[playlistId, trackId],
    );
  }

  /// Loads ordered `track_id` values belonging to [playlistId].
  static Future<List<String>> loadTrackIds(
    DatabaseExecutor executor,
    String playlistId,
  ) async {
    final List<Map<String, Object?>> rows = await executor.query(
      MelodicaSchema.playlistTracksTable,
      columns: const <String>['track_id'],
      where: 'playlist_id = ?',
      whereArgs: <Object?>[playlistId],
      orderBy: 'position ASC',
    );

    return rows
        .map((Map<String, Object?> row) => row['track_id']! as String)
        .toList(growable: true);
  }

  /// Batch-loads ordered `track_id` lists keyed by playlist ID for
  /// [playlistIds].
  static Future<Map<String, List<String>>> loadTrackIdsByPlaylist(
    DatabaseExecutor executor,
    List<String> playlistIds,
  ) async {
    if (playlistIds.isEmpty) {
      return const <String, List<String>>{};
    }

    final List<Map<String, Object?>> rows = await SqliteInClause.queryRows(
      executor,
      table: MelodicaSchema.playlistTracksTable,
      column: 'playlist_id',
      ids: playlistIds,
      columns: const <String>['playlist_id', 'track_id'],
      orderBy: 'playlist_id ASC, position ASC',
    );

    final Map<String, List<String>> grouped = <String, List<String>>{};

    for (final Map<String, Object?> row in rows) {
      final String playlistId = row['playlist_id']! as String;
      final String trackId = row['track_id']! as String;
      grouped.putIfAbsent(playlistId, () => <String>[]).add(trackId);
    }

    return grouped;
  }

  /// Computes `MAX(position) + 1` (or `0` when empty) so appended tracks stay
  /// strictly after existing entries even when foreign-key cascade deletes have
  /// left gaps in `position`.
  static Future<int> nextAppendPosition(
    DatabaseExecutor executor,
    String playlistId,
  ) async {
    final List<Map<String, Object?>> rows = await executor.rawQuery(
      '''
      SELECT COALESCE(MAX(position), -1) + 1 AS next_position
      FROM ${MelodicaSchema.playlistTracksTable}
      WHERE playlist_id = ?
      ''',
      <Object?>[playlistId],
    );

    return (rows.first['next_position'] as int?) ?? 0;
  }

  /// Rewrites zero-based `position` values for [orderedTrackIds] in
  /// [playlistId].
  static Future<void> rewritePositions(
    Transaction txn,
    String playlistId,
    List<String> orderedTrackIds,
  ) async {
    final Batch batch = txn.batch();

    for (int i = 0; i < orderedTrackIds.length; i++) {
      batch.update(
        MelodicaSchema.playlistTracksTable,
        <String, Object?>{'position': i},
        where: 'playlist_id = ? AND track_id = ?',
        whereArgs: <Object?>[playlistId, orderedTrackIds[i]],
      );
    }

    await batch.commit(noResult: true);
  }
}
