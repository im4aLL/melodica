import 'package:sqflite/sqflite.dart';

import '../models/download_item.dart';
import 'melodica_database.dart';
import 'melodica_schema.dart';

/// Typed SQLite repository for direct-URL audio downloads in `downloads`.
class DownloadRepository {
  /// Creates a [DownloadRepository] backed by [database].
  const DownloadRepository(this._database);

  final MelodicaDatabase _database;

  static const String _upsertSql = '''
    INSERT INTO ${MelodicaSchema.downloadsTable} (
      id,
      url,
      status,
      staging_path,
      suggested_file_name,
      title,
      artist,
      album_artist,
      album,
      progress,
      bytes_received,
      total_bytes,
      error_message,
      created_at
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO UPDATE SET
      url = excluded.url,
      status = excluded.status,
      staging_path = excluded.staging_path,
      suggested_file_name = excluded.suggested_file_name,
      title = excluded.title,
      artist = excluded.artist,
      album_artist = excluded.album_artist,
      album = excluded.album,
      progress = excluded.progress,
      bytes_received = excluded.bytes_received,
      total_bytes = excluded.total_bytes,
      error_message = excluded.error_message,
      created_at = excluded.created_at
  ''';

  /// Inserts or updates [item] in `downloads`.
  Future<void> upsertDownload(DownloadItem item) async {
    final Database db = await _database.open();
    await db.rawInsert(_upsertSql, _bindParameters(item));
  }

  /// Fetches the [DownloadItem] matching [id], or `null` if absent.
  Future<DownloadItem?> getDownloadById(String id) async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.downloadsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return _itemFromRow(rows.first);
  }

  /// Fetches all download records ordered newest-first (`created_at DESC`).
  Future<List<DownloadItem>> getAllDownloads() async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.downloadsTable,
      orderBy: 'created_at DESC, id ASC',
    );

    return List<DownloadItem>.unmodifiable(rows.map(_itemFromRow));
  }

  /// Fetches download records filtered to [status], ordered newest-first.
  Future<List<DownloadItem>> getDownloadsByStatus(DownloadStatus status) async {
    final Database db = await _database.open();
    final List<Map<String, Object?>> rows = await db.query(
      MelodicaSchema.downloadsTable,
      where: 'status = ?',
      whereArgs: <Object?>[encodeStatus(status)],
      orderBy: 'created_at DESC, id ASC',
    );

    return List<DownloadItem>.unmodifiable(rows.map(_itemFromRow));
  }

  /// Updates live byte transfer progress for download [id], returning `true`
  /// when an existing row was updated.
  Future<bool> updateProgress(
    String id, {
    required double progress,
    required int bytesReceived,
    int? totalBytes,
  }) async {
    final Database db = await _database.open();
    final double clampedProgress = progress.clamp(0.0, 1.0);
    final Map<String, Object?> values = <String, Object?>{
      'progress': clampedProgress,
      'bytes_received': bytesReceived < 0 ? 0 : bytesReceived,
      'total_bytes': ?totalBytes,
    };

    final int updated = await db.update(
      MelodicaSchema.downloadsTable,
      values,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );

    return updated > 0;
  }

  /// Transitions download [id] to [status], optionally updating `staging_path`
  /// or `error_message`.
  Future<bool> updateStatus(
    String id,
    DownloadStatus status, {
    String? stagingPath,
    bool clearStagingPath = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) async {
    final Database db = await _database.open();
    final Map<String, Object?> values = <String, Object?>{
      'status': encodeStatus(status),
    };

    if (clearStagingPath) {
      values['staging_path'] = null;
    } else if (stagingPath != null) {
      values['staging_path'] = stagingPath;
    }

    if (clearErrorMessage) {
      values['error_message'] = null;
    } else if (errorMessage != null) {
      values['error_message'] = errorMessage;
    }

    final int updated = await db.update(
      MelodicaSchema.downloadsTable,
      values,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );

    return updated > 0;
  }

  /// Removes download [id] from history and returns `true` when deleted.
  Future<bool> deleteDownload(String id) async {
    final Database db = await _database.open();
    final int deleted = await db.delete(
      MelodicaSchema.downloadsTable,
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );

    return deleted > 0;
  }

  /// Removes all download history entries and returns the count deleted.
  Future<int> clearAllDownloads() async {
    final Database db = await _database.open();
    return db.delete(MelodicaSchema.downloadsTable);
  }

  /// Encodes [status] into its canonical snake_case SQLite value from
  /// `product.md` Section 6.
  static String encodeStatus(DownloadStatus status) {
    return switch (status) {
      DownloadStatus.downloading => 'downloading',
      DownloadStatus.readyToSave => 'ready_to_save',
      DownloadStatus.saved => 'saved',
      DownloadStatus.cancelled => 'cancelled',
      DownloadStatus.failed => 'failed',
    };
  }

  /// Decodes a canonical SQLite status string into a [DownloadStatus].
  static DownloadStatus decodeStatus(String raw) {
    return switch (raw) {
      'downloading' => DownloadStatus.downloading,
      'ready_to_save' => DownloadStatus.readyToSave,
      'saved' => DownloadStatus.saved,
      'cancelled' => DownloadStatus.cancelled,
      'failed' => DownloadStatus.failed,
      _ => DownloadStatus.failed,
    };
  }

  /// Builds the ordered bind parameter list for [_upsertSql].
  static List<Object?> _bindParameters(DownloadItem item) {
    return <Object?>[
      item.id,
      item.url,
      encodeStatus(item.status),
      item.stagingPath,
      item.suggestedFileName,
      item.title,
      item.artist,
      item.albumArtist,
      item.album,
      item.progress.clamp(0.0, 1.0),
      item.bytesReceived < 0 ? 0 : item.bytesReceived,
      item.totalBytes,
      item.errorMessage,
      item.createdAt.millisecondsSinceEpoch,
    ];
  }

  /// Maps a raw `downloads` [row] into an immutable [DownloadItem].
  static DownloadItem _itemFromRow(Map<String, Object?> row) {
    final num rawProgress = (row['progress'] as num?) ?? 0.0;

    return DownloadItem(
      id: row['id']! as String,
      url: row['url']! as String,
      status: decodeStatus(row['status']! as String),
      stagingPath: row['staging_path'] as String?,
      suggestedFileName: row['suggested_file_name']! as String,
      title: row['title'] as String?,
      artist: row['artist'] as String?,
      albumArtist: row['album_artist'] as String?,
      album: row['album'] as String?,
      progress: rawProgress.toDouble().clamp(0.0, 1.0),
      bytesReceived: (row['bytes_received'] as int?) ?? 0,
      totalBytes: row['total_bytes'] as int?,
      errorMessage: row['error_message'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at']! as int,
      ),
    );
  }
}
