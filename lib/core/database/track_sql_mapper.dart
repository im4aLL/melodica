import '../models/track.dart';
import 'melodica_schema.dart';

/// Maps [Track] domain models to and from `tracks` SQLite rows and provides
/// SQL-safe `LIKE` wildcard escaping shared across repositories.
abstract final class TrackSqlMapper {
  /// Parameterized SQLite `INSERT ... ON CONFLICT(id) DO UPDATE` statement that
  /// updates existing track rows in-place without triggering `ON DELETE CASCADE`
  /// on `playlist_tracks`.
  static const String upsertSql = '''
    INSERT INTO ${MelodicaSchema.tracksTable} (
      id,
      media_store_id,
      content_uri,
      file_path,
      file_name,
      title,
      artist,
      album_artist,
      album,
      track_number,
      disc_number,
      duration_ms,
      artwork_cache_path,
      palette_id,
      has_artwork,
      date_added,
      last_played_at,
      play_count,
      is_favorite,
      file_size,
      last_modified,
      has_custom_metadata
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO UPDATE SET
      media_store_id = excluded.media_store_id,
      content_uri = excluded.content_uri,
      file_path = excluded.file_path,
      file_name = excluded.file_name,
      title = excluded.title,
      artist = excluded.artist,
      album_artist = excluded.album_artist,
      album = excluded.album,
      track_number = excluded.track_number,
      disc_number = excluded.disc_number,
      duration_ms = excluded.duration_ms,
      artwork_cache_path = excluded.artwork_cache_path,
      palette_id = excluded.palette_id,
      has_artwork = excluded.has_artwork,
      date_added = excluded.date_added,
      last_played_at = excluded.last_played_at,
      play_count = excluded.play_count,
      is_favorite = excluded.is_favorite,
      file_size = excluded.file_size,
      last_modified = excluded.last_modified,
      has_custom_metadata = excluded.has_custom_metadata
  ''';

  /// Builds the ordered SQLite bind parameter list matching [upsertSql].
  static List<Object?> toUpsertParameters(Track track) {
    return <Object?>[
      track.id,
      track.mediaStoreId,
      track.contentUri,
      track.filePath,
      track.fileName,
      track.title,
      track.artist,
      track.albumArtist,
      track.album,
      track.trackNumber,
      track.discNumber,
      track.duration.inMilliseconds,
      track.artworkCachePath,
      track.paletteId,
      track.hasArtwork ? 1 : 0,
      track.dateAdded.millisecondsSinceEpoch,
      track.lastPlayedAt?.millisecondsSinceEpoch,
      track.playCount,
      track.isFavorite ? 1 : 0,
      track.fileSizeBytes,
      track.lastModified?.millisecondsSinceEpoch,
      track.hasCustomMetadata ? 1 : 0,
    ];
  }

  /// Maps a raw SQLite `tracks` [row] into an immutable [Track] domain model.
  static Track fromRow(Map<String, Object?> row) {
    final int? lastPlayedMs = row['last_played_at'] as int?;
    final int? lastModifiedMs = row['last_modified'] as int?;

    return Track(
      id: row['id']! as String,
      mediaStoreId: row['media_store_id'] as int?,
      contentUri: row['content_uri'] as String?,
      filePath: row['file_path'] as String?,
      fileName: row['file_name']! as String,
      title: row['title']! as String,
      artist: row['artist']! as String,
      albumArtist: row['album_artist'] as String?,
      album: row['album']! as String,
      trackNumber: row['track_number'] as int?,
      discNumber: row['disc_number'] as int?,
      artworkCachePath: row['artwork_cache_path'] as String?,
      paletteId: row['palette_id'] as String?,
      hasArtwork: ((row['has_artwork'] as int?) ?? 0) != 0,
      duration: Duration(milliseconds: (row['duration_ms'] as int?) ?? 0),
      dateAdded: DateTime.fromMillisecondsSinceEpoch(
        row['date_added']! as int,
      ),
      lastPlayedAt: lastPlayedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastPlayedMs),
      playCount: (row['play_count'] as int?) ?? 0,
      isFavorite: ((row['is_favorite'] as int?) ?? 0) != 0,
      fileSizeBytes: (row['file_size'] as int?) ?? 0,
      lastModified: lastModifiedMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastModifiedMs),
      hasCustomMetadata: ((row['has_custom_metadata'] as int?) ?? 0) != 0,
    );
  }

  /// Escapes `\`, `%`, and `_` so literal user search text can be safely used
  /// inside `LIKE ... ESCAPE '\'` predicates.
  static String escapeLikeWildcards(String input) {
    return input
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }
}
