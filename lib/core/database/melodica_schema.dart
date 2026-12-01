import 'package:sqflite/sqflite.dart';

import 'database_migration.dart';

/// Canonical SQLite table names, index names, and versioned schema migrations
/// for Melodica.
abstract final class MelodicaSchema {
  /// Default SQLite filename inside the application support directory.
  static const String defaultDatabaseFileName = 'melodica.db';

  /// Local audio tracks table name.
  static const String tracksTable = 'tracks';

  /// User playlists table name.
  static const String playlistsTable = 'playlists';

  /// Ordered playlist-to-track join table name.
  static const String playlistTracksTable = 'playlist_tracks';

  /// Single-row persisted playback queue and transport state table name.
  static const String playbackStateTable = 'playback_state';

  /// Direct-URL audio downloads table name.
  static const String downloadsTable = 'downloads';

  /// Key-value application settings table name.
  static const String appSettingsTable = 'app_settings';

  /// Required index names created by schema version 1.
  static const List<String> v1IndexNames = <String>[
    'idx_tracks_album_artist',
    'idx_tracks_artist',
    'idx_tracks_album',
    'idx_tracks_title',
    'idx_tracks_date_added',
    'idx_tracks_last_played_at',
    'idx_tracks_is_favorite',
    'idx_playlists_name',
    'idx_playlist_tracks_playlist_position',
    'idx_playlist_tracks_track_id',
    'idx_downloads_created_at',
    'idx_downloads_status',
  ];

  /// Full ordered list of production schema migrations.
  static final List<DatabaseMigration> migrations =
      List<DatabaseMigration>.unmodifiable(<DatabaseMigration>[
        DatabaseMigration(
          version: 1,
          description:
              'Create tracks, playlists, playlist_tracks, playback_state, and '
              'downloads tables with indexes.',
          migrate: _migrateV1,
        ),
        DatabaseMigration(
          version: 2,
          description:
              'Create app_settings table for persisted user preferences.',
          migrate: _migrateV2,
        ),
      ]);

  /// Current production schema version.
  static int get currentVersion => migrations.last.version;

  /// Applies schema version 1 tables and indexes using [executor].
  static Future<void> _migrateV1(DatabaseExecutor executor) async {
    for (final String statement in _v1Statements) {
      await executor.execute(statement);
    }
  }

  /// Applies schema version 2 tables using [executor].
  static Future<void> _migrateV2(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE $appSettingsTable (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  static const List<String> _v1Statements = <String>[
    '''
    CREATE TABLE $tracksTable (
      id TEXT PRIMARY KEY,
      media_store_id INTEGER,
      content_uri TEXT,
      file_path TEXT,
      file_name TEXT NOT NULL,
      title TEXT NOT NULL,
      artist TEXT NOT NULL,
      album_artist TEXT,
      album TEXT NOT NULL,
      track_number INTEGER,
      disc_number INTEGER,
      duration_ms INTEGER NOT NULL,
      artwork_cache_path TEXT,
      palette_id TEXT,
      has_artwork INTEGER NOT NULL DEFAULT 0,
      date_added INTEGER NOT NULL,
      last_played_at INTEGER,
      play_count INTEGER NOT NULL DEFAULT 0,
      is_favorite INTEGER NOT NULL DEFAULT 0,
      file_size INTEGER NOT NULL DEFAULT 0,
      last_modified INTEGER,
      has_custom_metadata INTEGER NOT NULL DEFAULT 0
    )
    ''',
    'CREATE INDEX idx_tracks_album_artist ON $tracksTable (album_artist)',
    'CREATE INDEX idx_tracks_artist ON $tracksTable (artist)',
    'CREATE INDEX idx_tracks_album ON $tracksTable (album)',
    'CREATE INDEX idx_tracks_title ON $tracksTable (title)',
    'CREATE INDEX idx_tracks_date_added ON $tracksTable (date_added)',
    'CREATE INDEX idx_tracks_last_played_at ON $tracksTable (last_played_at)',
    'CREATE INDEX idx_tracks_is_favorite ON $tracksTable (is_favorite)',
    '''
    CREATE TABLE $playlistsTable (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
    ''',
    'CREATE INDEX idx_playlists_name ON $playlistsTable (name)',
    '''
    CREATE TABLE $playlistTracksTable (
      playlist_id TEXT NOT NULL REFERENCES $playlistsTable(id) ON DELETE CASCADE,
      track_id TEXT NOT NULL REFERENCES $tracksTable(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      added_at INTEGER NOT NULL,
      PRIMARY KEY (playlist_id, track_id)
    )
    ''',
    '''
    CREATE INDEX idx_playlist_tracks_playlist_position
      ON $playlistTracksTable (playlist_id, position)
    ''',
    'CREATE INDEX idx_playlist_tracks_track_id ON $playlistTracksTable (track_id)',
    '''
    CREATE TABLE $playbackStateTable (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      current_track_id TEXT,
      position_ms INTEGER NOT NULL DEFAULT 0,
      shuffle_enabled INTEGER NOT NULL DEFAULT 0,
      repeat_mode TEXT NOT NULL DEFAULT 'off',
      queue_track_ids_json TEXT NOT NULL DEFAULT '[]',
      updated_at INTEGER NOT NULL
    )
    ''',
    '''
    CREATE TABLE $downloadsTable (
      id TEXT PRIMARY KEY,
      url TEXT NOT NULL,
      status TEXT NOT NULL,
      staging_path TEXT,
      suggested_file_name TEXT NOT NULL,
      title TEXT,
      artist TEXT,
      album_artist TEXT,
      album TEXT,
      progress REAL NOT NULL DEFAULT 0.0,
      bytes_received INTEGER NOT NULL DEFAULT 0,
      total_bytes INTEGER,
      error_message TEXT,
      created_at INTEGER NOT NULL
    )
    ''',
    'CREATE INDEX idx_downloads_created_at ON $downloadsTable (created_at)',
    'CREATE INDEX idx_downloads_status ON $downloadsTable (status)',
  ];
}
