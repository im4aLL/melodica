import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/app_settings_repository.dart';
import 'package:melodica/core/database/database_migration.dart';
import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/melodica_schema.dart';
import 'package:melodica/core/database/playback_state_repository.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/sqlite_in_clause.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/platform/metadata/metadata_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Builds a deterministic test [Track] fixture.
Track _buildTrack({
  required String id,
  required String title,
  String artist = 'Aurora Vale',
  String? albumArtist,
  String album = 'Midnight Horizon',
  String? fileName,
  int? mediaStoreId,
  String? contentUri,
  String? filePath,
  int? trackNumber = 1,
  int? discNumber = 1,
  String? artworkCachePath,
  String? paletteId = 'indigo_nocturne',
  bool hasArtwork = true,
  Duration duration = const Duration(minutes: 3, seconds: 42),
  DateTime? dateAdded,
  DateTime? lastPlayedAt,
  int playCount = 0,
  bool isFavorite = false,
  int fileSizeBytes = 8400000,
  DateTime? lastModified,
  bool hasCustomMetadata = false,
}) {
  return Track(
    id: id,
    mediaStoreId: mediaStoreId,
    contentUri: contentUri,
    filePath: filePath,
    fileName: fileName ?? '$id.mp3',
    title: title,
    artist: artist,
    albumArtist: albumArtist,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    artworkCachePath: artworkCachePath,
    paletteId: paletteId,
    hasArtwork: hasArtwork,
    duration: duration,
    dateAdded: dateAdded ?? DateTime.fromMillisecondsSinceEpoch(1732800000000),
    lastPlayedAt: lastPlayedAt,
    playCount: playCount,
    isFavorite: isFavorite,
    fileSizeBytes: fileSizeBytes,
    lastModified: lastModified,
    hasCustomMetadata: hasCustomMetadata,
  );
}

/// Queries column names declared on [tableName] via `PRAGMA table_info`.
Future<Set<String>> _readTableColumns(Database db, String tableName) async {
  final List<Map<String, Object?>> rows = await db.rawQuery(
    'PRAGMA table_info($tableName)',
  );
  return rows
      .map((Map<String, Object?> row) => row['name']! as String)
      .toSet();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('MelodicaDatabase schema, indexes, restarts & migrations', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('melodica_db_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'initializes v1 tables, columns, indexes, and foreign_keys pragma',
      () async {
        final String dbPath = p.join(tempDir.path, 'schema_check.db');
        final MelodicaDatabase database = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
        );
        addTearDown(database.close);

        final Database db = await database.open();
        final List<Database> concurrentHandles = await Future.wait(
          <Future<Database>>[database.open(), database.open()],
        );
        expect(identical(concurrentHandles[0], db), isTrue);
        expect(identical(concurrentHandles[1], db), isTrue);

        expect(database.isOpen, isTrue);
        expect(database.schemaVersion, MelodicaSchema.currentVersion);
        expect(database.schemaVersion, 2);

        final List<Map<String, Object?>> fkPragma = await db.rawQuery(
          'PRAGMA foreign_keys',
        );
        expect(fkPragma.single['foreign_keys'], 1);

        final Set<String> trackColumns = await _readTableColumns(
          db,
          MelodicaSchema.tracksTable,
        );
        expect(
          trackColumns,
          containsAll(<String>[
            'id',
            'media_store_id',
            'content_uri',
            'file_path',
            'file_name',
            'title',
            'artist',
            'album_artist',
            'album',
            'track_number',
            'disc_number',
            'duration_ms',
            'artwork_cache_path',
            'date_added',
            'last_played_at',
            'play_count',
            'is_favorite',
            'file_size',
            'last_modified',
            'has_custom_metadata',
          ]),
        );

        final Set<String> playlistColumns = await _readTableColumns(
          db,
          MelodicaSchema.playlistsTable,
        );
        expect(
          playlistColumns,
          containsAll(<String>['id', 'name', 'created_at', 'updated_at']),
        );

        final Set<String> playlistTrackColumns = await _readTableColumns(
          db,
          MelodicaSchema.playlistTracksTable,
        );
        expect(
          playlistTrackColumns,
          containsAll(
            <String>['playlist_id', 'track_id', 'position', 'added_at'],
          ),
        );

        final Set<String> playbackColumns = await _readTableColumns(
          db,
          MelodicaSchema.playbackStateTable,
        );
        expect(
          playbackColumns,
          containsAll(<String>[
            'current_track_id',
            'position_ms',
            'shuffle_enabled',
            'repeat_mode',
            'queue_track_ids_json',
            'updated_at',
          ]),
        );

        final Set<String> downloadColumns = await _readTableColumns(
          db,
          MelodicaSchema.downloadsTable,
        );
        expect(
          downloadColumns,
          containsAll(<String>[
            'id',
            'url',
            'status',
            'staging_path',
            'suggested_file_name',
            'progress',
            'error_message',
            'created_at',
          ]),
        );

        final Set<String> settingsColumns = await _readTableColumns(
          db,
          MelodicaSchema.appSettingsTable,
        );
        expect(
          settingsColumns,
          containsAll(<String>['key', 'value', 'updated_at']),
        );

        final List<Map<String, Object?>> indexRows = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'index'",
        );
        final Set<String> indexNames = indexRows
            .map((Map<String, Object?> row) => row['name']! as String)
            .toSet();
        expect(indexNames, containsAll(MelodicaSchema.v1IndexNames));
      },
    );

    test('survives close and reopen across simulated app restarts', () async {
      final String dbPath = p.join(tempDir.path, 'restart_test.db');

      final MelodicaDatabase firstSession = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
      );
      final TrackRepository firstTracks = TrackRepository(firstSession);
      final PlaylistRepository firstPlaylists = PlaylistRepository(
        firstSession,
      );
      final PlaybackStateRepository firstPlayback = PlaybackStateRepository(
        firstSession,
      );
      final DownloadRepository firstDownloads = DownloadRepository(
        firstSession,
      );

      final Track seededTrack = _buildTrack(
        id: 'trk_restart',
        title: 'Solstice Echo',
        isFavorite: true,
      );
      await firstTracks.upsertTrack(seededTrack);
      await firstPlaylists.createPlaylist(
        id: 'pl_restart',
        name: 'Night Drive',
        initialTrackIds: const <String>['trk_restart'],
      );
      await firstPlayback.savePlaybackState(
        PersistedPlaybackState(
          currentTrackId: 'trk_restart',
          queueTrackIds: const <String>['trk_restart'],
          position: const Duration(seconds: 94),
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.all,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(1732900000000),
        ),
      );
      await firstDownloads.upsertDownload(
        DownloadItem(
          id: 'dl_restart',
          url: 'https://cdn.example.com/solstice.flac',
          status: DownloadStatus.readyToSave,
          stagingPath: '/tmp/staging/solstice.flac',
          suggestedFileName: 'solstice.flac',
          progress: 1.0,
          bytesReceived: 24000000,
          totalBytes: 24000000,
          createdAt: DateTime.fromMillisecondsSinceEpoch(1732900000000),
        ),
      );
      await firstSession.close();
      expect(firstSession.isOpen, isFalse);

      final MelodicaDatabase secondSession = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: dbPath,
      );
      addTearDown(secondSession.close);

      final Track? restoredTrack =
          await TrackRepository(secondSession).getTrackById('trk_restart');
      final Playlist? restoredPlaylist = await PlaylistRepository(
        secondSession,
      ).getPlaylistById('pl_restart');
      final PersistedPlaybackState? restoredState =
          await PlaybackStateRepository(secondSession).loadPlaybackState();
      final DownloadItem? restoredDownload = await DownloadRepository(
        secondSession,
      ).getDownloadById('dl_restart');

      expect(restoredTrack?.title, 'Solstice Echo');
      expect(restoredTrack?.isFavorite, isTrue);
      expect(restoredPlaylist?.name, 'Night Drive');
      expect(restoredPlaylist?.trackIds, const <String>['trk_restart']);
      expect(restoredState?.currentTrackId, 'trk_restart');
      expect(restoredState?.position, const Duration(seconds: 94));
      expect(restoredState?.isShuffleEnabled, isTrue);
      expect(restoredState?.repeatMode, PlaybackRepeatMode.all);
      expect(restoredDownload?.status, DownloadStatus.readyToSave);
      expect(restoredDownload?.stagingPath, '/tmp/staging/solstice.flac');
    });

    test(
      'MelodicaMigrationRunner validates versions and upgrades v1 -> v2 cleanly',
      () async {
        expect(
          () => MelodicaMigrationRunner(const <DatabaseMigration>[]),
          throwsArgumentError,
        );
        expect(
          () => MelodicaMigrationRunner(<DatabaseMigration>[
            MelodicaSchema.migrations.first,
            DatabaseMigration(
              version: 3,
              description: 'Skipped version 2',
              migrate: (_) async {},
            ),
          ]),
          throwsArgumentError,
        );

        final String dbPath = p.join(tempDir.path, 'upgrade_test.db');
        final MelodicaDatabase v1Db = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
          migrations: <DatabaseMigration>[MelodicaSchema.migrations.first],
        );
        await TrackRepository(
          v1Db,
        ).upsertTrack(_buildTrack(id: 'trk_v1', title: 'Kept Across Upgrade'));
        await v1Db.close();

        final MelodicaDatabase v2Db = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
          migrations: MelodicaSchema.migrations,
        );
        final AppSettingsRepository v2Settings = AppSettingsRepository(v2Db);
        expect(await v2Settings.loadThemeMode(), ThemeMode.dark);
        await v2Settings.saveThemeMode(ThemeMode.light);
        await v2Db.close();

        int v3RunCount = 0;
        final List<DatabaseMigration> v3Migrations = <DatabaseMigration>[
          ...MelodicaSchema.migrations,
          DatabaseMigration(
            version: 3,
            description: 'Add app_kv_store table for future schema evolution',
            migrate: (DatabaseExecutor executor) async {
              v3RunCount += 1;
              await executor.execute(
                'CREATE TABLE app_kv_store (key TEXT PRIMARY KEY, value TEXT)',
              );
            },
          ),
        ];

        final MelodicaDatabase upgradedDb = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: dbPath,
          migrations: v3Migrations,
        );
        addTearDown(upgradedDb.close);

        final Database raw = await upgradedDb.open();
        expect(v3RunCount, 1);

        final List<Map<String, Object?>> versionRow = await raw.rawQuery(
          'PRAGMA user_version',
        );
        expect(versionRow.single['user_version'], 3);

        final Set<String> kvColumns = await _readTableColumns(
          raw,
          'app_kv_store',
        );
        expect(kvColumns, containsAll(<String>['key', 'value']));

        final Track? preserved = await TrackRepository(
          upgradedDb,
        ).getTrackById('trk_v1');
        expect(preserved?.title, 'Kept Across Upgrade');
        expect(
          await AppSettingsRepository(upgradedDb).loadThemeMode(),
          ThemeMode.light,
        );
      },
    );
  });

  group('TrackRepository', () {
    late MelodicaDatabase database;
    late TrackRepository repository;

    setUp(() {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      repository = TrackRepository(database);
    });

    tearDown(() async {
      await database.close();
    });

    test('round-trips all Track fields and updates in-place safely', () async {
      final DateTime added = DateTime.fromMillisecondsSinceEpoch(1732800123000);
      final DateTime modified = DateTime.fromMillisecondsSinceEpoch(
        1732805000000,
      );
      final DateTime played = DateTime.fromMillisecondsSinceEpoch(
        1732810000000,
      );

      final Track original = _buildTrack(
        id: 'trk_full',
        mediaStoreId: 4096,
        contentUri: 'content://media/external/audio/media/4096',
        filePath: '/storage/emulated/0/Music/Melodica/velvet_rain.flac',
        fileName: 'velvet_rain.flac',
        title: 'Velvet Rain',
        artist: 'Kaito Mori feat. Sena',
        albumArtist: 'Kaito Mori',
        album: 'Nocturnes',
        trackNumber: 4,
        discNumber: 2,
        artworkCachePath: '/data/user/0/com.melodica.app/cache/art_a1.jpg',
        paletteId: 'crimson_velvet',
        hasArtwork: true,
        duration: const Duration(minutes: 5, seconds: 17, milliseconds: 450),
        dateAdded: added,
        lastPlayedAt: played,
        playCount: 7,
        isFavorite: true,
        fileSizeBytes: 31250000,
        lastModified: modified,
        hasCustomMetadata: true,
      );

      await repository.upsertTrack(original);
      final Track? loaded = await repository.getTrackById('trk_full');

      expect(loaded, isNotNull);
      expect(loaded!.id, original.id);
      expect(loaded.mediaStoreId, 4096);
      expect(loaded.contentUri, 'content://media/external/audio/media/4096');
      expect(
        loaded.filePath,
        '/storage/emulated/0/Music/Melodica/velvet_rain.flac',
      );
      expect(loaded.fileName, 'velvet_rain.flac');
      expect(loaded.title, 'Velvet Rain');
      expect(loaded.artist, 'Kaito Mori feat. Sena');
      expect(loaded.albumArtist, 'Kaito Mori');
      expect(loaded.effectiveAlbumArtist, 'Kaito Mori');
      expect(loaded.album, 'Nocturnes');
      expect(loaded.trackNumber, 4);
      expect(loaded.discNumber, 2);
      expect(
        loaded.artworkCachePath,
        '/data/user/0/com.melodica.app/cache/art_a1.jpg',
      );
      expect(loaded.paletteId, 'crimson_velvet');
      expect(loaded.hasArtwork, isTrue);
      expect(
        loaded.duration,
        const Duration(minutes: 5, seconds: 17, milliseconds: 450),
      );
      expect(loaded.dateAdded, added);
      expect(loaded.lastPlayedAt, played);
      expect(loaded.playCount, 7);
      expect(loaded.isFavorite, isTrue);
      expect(loaded.fileSizeBytes, 31250000);
      expect(loaded.lastModified, modified);
      expect(loaded.hasCustomMetadata, isTrue);
    });

    test(
      'supports sorting, queue ID resolution, favorites, playback history, and wildcard-safe search',
      () async {
        final Track t1 = _buildTrack(
          id: 'trk_1',
          title: 'Zephyr',
          artist: 'Unknown Artist',
          album: 'Loose_Demo%Mix',
          dateAdded: DateTime.fromMillisecondsSinceEpoch(1000),
          isFavorite: false,
        );
        final Track t2 = _buildTrack(
          id: 'trk_2',
          title: 'Amber Sky',
          artist: 'Boreal',
          album: 'Horizons',
          dateAdded: DateTime.fromMillisecondsSinceEpoch(3000),
          isFavorite: true,
        );
        final Track t3 = _buildTrack(
          id: 'trk_3',
          title: 'Driftwood',
          artist: 'Astrid',
          albumArtist: 'Astrid Collective',
          album: 'Tides',
          dateAdded: DateTime.fromMillisecondsSinceEpoch(2000),
          isFavorite: false,
        );

        await repository.upsertTracks(<Track>[t1, t2, t3]);
        expect(await repository.countTracks(), 3);

        final List<Track> byTitle = await repository.getAllTracks(
          sortOrder: TrackSortOrder.titleAsc,
        );
        expect(
          byTitle.map((Track t) => t.id).toList(),
          const <String>['trk_2', 'trk_3', 'trk_1'],
        );

        final List<Track> byRecent = await repository.getRecentlyAddedTracks(
          limit: 2,
        );
        expect(
          byRecent.map((Track t) => t.id).toList(),
          const <String>['trk_2', 'trk_3'],
        );

        final List<Track> byArtist = await repository.getAllTracks(
          sortOrder: TrackSortOrder.artist,
        );
        expect(
          byArtist.map((Track t) => t.id).toList(),
          const <String>['trk_3', 'trk_2', 'trk_1'],
        );

        final List<Track> queueOrdered = await repository.getTracksByIds(
          const <String>['trk_3', 'missing_id', 'trk_1'],
        );
        expect(
          queueOrdered.map((Track t) => t.id).toList(),
          const <String>['trk_3', 'trk_1'],
        );

        expect(await repository.toggleFavorite('trk_1'), isTrue);
        expect(await repository.setFavorite('trk_2', isFavorite: false), isTrue);
        final List<Track> favorites = await repository.getFavoriteTracks();
        expect(
          favorites.map((Track t) => t.id).toList(),
          const <String>['trk_1'],
        );

        await repository.recordPlayback(
          'trk_3',
          playedAt: DateTime.fromMillisecondsSinceEpoch(5000),
        );
        await repository.recordPlayback(
          'trk_1',
          playedAt: DateTime.fromMillisecondsSinceEpoch(9000),
        );
        await repository.recordPlayback(
          'trk_1',
          playedAt: DateTime.fromMillisecondsSinceEpoch(12000),
        );

        final List<Track> recentPlayed =
            await repository.getRecentlyPlayedTracks();
        expect(
          recentPlayed.map((Track t) => t.id).toList(),
          const <String>['trk_1', 'trk_3'],
        );
        expect(recentPlayed.first.playCount, 2);

        final List<Track> albumArtistMatches = await repository.searchTracks(
          'collective',
        );
        expect(
          albumArtistMatches.map((Track t) => t.id).toList(),
          const <String>['trk_3'],
        );

        final List<Track> literalWildcardMatches =
            await repository.searchTracks('Demo%Mix');
        expect(
          literalWildcardMatches.map((Track t) => t.id).toList(),
          const <String>['trk_1'],
        );

        expect(
          await repository.deleteTracksByIds(const <String>['trk_1', 'trk_2']),
          2,
        );
        expect(await repository.countTracks(), 1);
      },
    );

    test(
      'chunks > 1100 IDs safely across getTracksByIds and deleteTracksByIds',
      () async {
        expect(
          () => SqliteInClause.chunk(<int>[1, 2], batchSize: 0),
          throwsArgumentError,
        );

        const int totalCount = 1205;
        final List<Track> largeCatalog = List<Track>.generate(
          totalCount,
          (int index) => _buildTrack(
            id: 'bulk_trk_$index',
            title: 'Bulk Track $index',
          ),
          growable: false,
        );

        await repository.upsertTracks(largeCatalog);
        expect(await repository.countTracks(), totalCount);

        final List<String> reversedWithMissingAndDuplicate = <String>[
          'bulk_trk_0',
          for (int i = totalCount - 1; i >= 0; i--) 'bulk_trk_$i',
          'missing_bulk_id',
        ];
        final List<Track> resolved = await repository.getTracksByIds(
          reversedWithMissingAndDuplicate,
        );

        expect(resolved.length, totalCount + 1);
        expect(resolved.first.id, 'bulk_trk_0');
        expect(resolved[1].id, 'bulk_trk_${totalCount - 1}');
        expect(resolved.last.id, 'bulk_trk_0');

        final List<String> deleteIds = List<String>.generate(
          1150,
          (int index) => 'bulk_trk_$index',
          growable: false,
        );
        final int deletedCount = await repository.deleteTracksByIds(deleteIds);
        expect(deletedCount, 1150);
        expect(await repository.countTracks(), totalCount - 1150);
      },
    );
  });

  group('PlaylistRepository & Foreign Key Cascades', () {
    late MelodicaDatabase database;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;

    setUp(() async {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      trackRepository = TrackRepository(database);
      playlistRepository = PlaylistRepository(database);

      await trackRepository.upsertTracks(<Track>[
        _buildTrack(id: 'trk_a', title: 'Alpha'),
        _buildTrack(id: 'trk_b', title: 'Beta'),
        _buildTrack(id: 'trk_c', title: 'Gamma'),
      ]);
    });

    tearDown(() async {
      await database.close();
    });

    test(
      'creates, renames, reorders, compacts positions, and syncs memberships',
      () async {
        await expectLater(
          () => playlistRepository.createPlaylist(id: 'pl_bad', name: '   '),
          throwsArgumentError,
        );

        final Playlist created = await playlistRepository.createPlaylist(
          id: 'pl_1',
          name: '  Late Night  ',
          initialTrackIds: const <String>['trk_a', 'trk_b', 'trk_a'],
        );
        expect(created.name, 'Late Night');
        expect(created.trackIds, const <String>['trk_a', 'trk_b']);

        expect(await playlistRepository.addTrackToPlaylist('pl_1', 'trk_c'), isTrue);
        expect(
          await playlistRepository.addTrackToPlaylist('pl_1', 'trk_c'),
          isFalse,
        );

        expect(
          await playlistRepository.reorderPlaylistTracks('pl_1', 0, 2),
          isTrue,
        );
        final List<Track> orderedTracks =
            await playlistRepository.getTracksForPlaylist('pl_1');
        expect(
          orderedTracks.map((Track t) => t.id).toList(),
          const <String>['trk_b', 'trk_c', 'trk_a'],
        );

        expect(
          await playlistRepository.removeTrackFromPlaylist('pl_1', 'trk_c'),
          isTrue,
        );
        final Database raw = await database.open();
        final List<Map<String, Object?>> rawPositions = await raw.query(
          MelodicaSchema.playlistTracksTable,
          where: 'playlist_id = ?',
          whereArgs: const <Object?>['pl_1'],
          orderBy: 'position ASC',
        );
        expect(
          rawPositions.map((Map<String, Object?> r) => r['position']).toList(),
          const <int>[0, 1],
        );

        await playlistRepository.createPlaylist(id: 'pl_2', name: 'Morning Run');
        await playlistRepository.setTrackPlaylists(
          'trk_c',
          const <String>{'pl_1', 'pl_2'},
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_1'))!.trackIds,
          const <String>['trk_b', 'trk_a', 'trk_c'],
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_2'))!.trackIds,
          const <String>['trk_c'],
        );

        expect(
          await playlistRepository.renamePlaylist('pl_2', 'Sunrise Run'),
          isTrue,
        );
        final List<Playlist> matches = await playlistRepository.searchPlaylists(
          'sunrise',
        );
        expect(matches.single.id, 'pl_2');
      },
    );

    test(
      'preserves playlist_tracks on track upsert and cascades on track or playlist delete',
      () async {
        await playlistRepository.createPlaylist(
          id: 'pl_cascade',
          name: 'Cascade Check',
          initialTrackIds: const <String>['trk_a', 'trk_b', 'trk_c'],
        );

        await expectLater(
          () => playlistRepository.addTrackToPlaylist(
            'pl_cascade',
            'nonexistent_track',
          ),
          throwsA(isA<DatabaseException>()),
        );

        // Updating a track via upsertTrack must NOT trigger ON DELETE CASCADE.
        await trackRepository.upsertTrack(
          _buildTrack(id: 'trk_a', title: 'Alpha Remastered'),
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_cascade'))!.trackIds,
          const <String>['trk_a', 'trk_b', 'trk_c'],
        );

        // Deleting middle track trk_b leaves positions [0, 2]; appending a new
        // track must still place it strictly after trk_c.
        expect(await trackRepository.deleteTrack('trk_b'), isTrue);
        await trackRepository.upsertTrack(
          _buildTrack(id: 'trk_d', title: 'Delta'),
        );
        expect(
          await playlistRepository.addTrackToPlaylist('pl_cascade', 'trk_d'),
          isTrue,
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_cascade'))!.trackIds,
          const <String>['trk_a', 'trk_c', 'trk_d'],
        );

        // Deleting a playlist removes playlist_tracks while preserving tracks.
        expect(await playlistRepository.deletePlaylist('pl_cascade'), isTrue);
        final Database raw = await database.open();
        final List<Map<String, Object?>> joinRows = await raw.query(
          MelodicaSchema.playlistTracksTable,
        );
        expect(joinRows, isEmpty);
        expect(await trackRepository.getTrackById('trk_c'), isNotNull);
      },
    );

    test(
      'handles > 1100 playlists cleanly across getAllPlaylists and setTrackPlaylists',
      () async {
        const int playlistCount = 1120;
        final Database raw = await database.open();

        await raw.transaction((Transaction txn) async {
          final Batch batch = txn.batch();

          for (int i = 0; i < playlistCount; i++) {
            final String playlistId = 'bulk_pl_$i';
            batch.insert(
              MelodicaSchema.playlistsTable,
              <String, Object?>{
                'id': playlistId,
                'name': 'Playlist $i',
                'created_at': 1000 + i,
                'updated_at': 1000 + i,
              },
            );
            batch.insert(
              MelodicaSchema.playlistTracksTable,
              <String, Object?>{
                'playlist_id': playlistId,
                'track_id': 'trk_a',
                'position': 0,
                'added_at': 1000 + i,
              },
            );
            batch.insert(
              MelodicaSchema.playlistTracksTable,
              <String, Object?>{
                'playlist_id': playlistId,
                'track_id': 'trk_b',
                'position': 1,
                'added_at': 1000 + i,
              },
            );
          }

          await batch.commit(noResult: true);
        });

        final List<Playlist> allLoaded =
            await playlistRepository.getAllPlaylists();
        expect(allLoaded.length, playlistCount);
        expect(allLoaded.first.trackIds, const <String>['trk_a', 'trk_b']);
        expect(allLoaded.last.trackIds, const <String>['trk_a', 'trk_b']);

        // Keep trk_a only in bulk_pl_0 and bulk_pl_1119; remove from all others
        // and verify position compaction leaves trk_b at position 0.
        final bool updated = await playlistRepository.setTrackPlaylists(
          'trk_a',
          const <String>{'bulk_pl_0', 'bulk_pl_1119'},
        );
        expect(updated, isTrue);

        expect(
          (await playlistRepository.getPlaylistById('bulk_pl_0'))!.trackIds,
          const <String>['trk_a', 'trk_b'],
        );
        expect(
          (await playlistRepository.getPlaylistById('bulk_pl_1119'))!.trackIds,
          const <String>['trk_a', 'trk_b'],
        );
        expect(
          (await playlistRepository.getPlaylistById('bulk_pl_550'))!.trackIds,
          const <String>['trk_b'],
        );
      },
    );
  });

  group('PlaybackStateRepository', () {
    late MelodicaDatabase database;
    late PlaybackStateRepository repository;

    setUp(() {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      repository = PlaybackStateRepository(database);
    });

    tearDown(() async {
      await database.close();
    });

    test('enforces single-row persistence and clears state cleanly', () async {
      expect(await repository.loadPlaybackState(), isNull);

      const PlaybackQueueState liveFirst = PlaybackQueueState(
        currentTrackId: 'trk_1',
        queueTrackIds: <String>['trk_1', 'trk_2'],
        position: Duration(seconds: 48),
        isPlaying: true,
        isShuffleEnabled: false,
        repeatMode: PlaybackRepeatMode.one,
      );
      await repository.savePlaybackState(
        PersistedPlaybackState.fromQueueState(
          liveFirst,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(10000),
        ),
      );

      await repository.savePlaybackState(
        PersistedPlaybackState(
          currentTrackId: 'trk_2',
          queueTrackIds: const <String>['trk_1', 'trk_2', 'trk_3'],
          position: const Duration(minutes: 2, seconds: 5),
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.all,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(20000),
        ),
      );

      final Database raw = await database.open();
      final List<Map<String, Object?>> allRows = await raw.query(
        MelodicaSchema.playbackStateTable,
      );
      expect(allRows.length, 1);

      await expectLater(
        () => raw.insert(
          MelodicaSchema.playbackStateTable,
          <String, Object?>{
            'id': 2,
            'position_ms': 0,
            'shuffle_enabled': 0,
            'repeat_mode': 'off',
            'queue_track_ids_json': '[]',
            'updated_at': 30000,
          },
        ),
        throwsA(isA<DatabaseException>()),
      );

      final PersistedPlaybackState? loaded =
          await repository.loadPlaybackState();
      expect(loaded, isNotNull);
      expect(loaded!.currentTrackId, 'trk_2');
      expect(loaded.queueTrackIds, const <String>['trk_1', 'trk_2', 'trk_3']);
      expect(loaded.position, const Duration(minutes: 2, seconds: 5));
      expect(loaded.isShuffleEnabled, isTrue);
      expect(loaded.repeatMode, PlaybackRepeatMode.all);

      final PlaybackQueueState restoredQueueState = loaded.toQueueState();
      expect(restoredQueueState.isPlaying, isFalse);
      expect(restoredQueueState.currentTrackId, 'trk_2');

      await repository.clearPlaybackState();
      expect(await repository.loadPlaybackState(), isNull);
    });

    test('savePosition updates only the active track, position, and '
        'timestamp while preserving the queue metadata', () async {
      await repository.savePlaybackState(
        PersistedPlaybackState(
          currentTrackId: 'trk_1',
          queueTrackIds: const <String>['trk_1', 'trk_2', 'trk_3'],
          position: const Duration(seconds: 15),
          isShuffleEnabled: true,
          repeatMode: PlaybackRepeatMode.all,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(10000),
        ),
      );

      final DateTime updatedAt =
          DateTime.fromMillisecondsSinceEpoch(25000);
      final bool updated = await repository.savePosition(
        currentTrackId: 'trk_2',
        position: const Duration(seconds: 90),
        updatedAt: updatedAt,
      );

      expect(updated, isTrue);

      final PersistedPlaybackState? loaded =
          await repository.loadPlaybackState();
      expect(loaded, isNotNull);
      expect(loaded!.currentTrackId, 'trk_2');
      expect(loaded.position, const Duration(seconds: 90));
      expect(loaded.updatedAt, updatedAt);
      expect(loaded.queueTrackIds, const <String>['trk_1', 'trk_2', 'trk_3']);
      expect(loaded.isShuffleEnabled, isTrue);
      expect(loaded.repeatMode, PlaybackRepeatMode.all);
    });

    test('savePosition returns false and creates no row before a full save',
        () async {
      expect(await repository.loadPlaybackState(), isNull);

      final bool updated = await repository.savePosition(
        currentTrackId: 'trk_1',
        position: const Duration(seconds: 20),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(30000),
      );

      expect(updated, isFalse);
      expect(await repository.loadPlaybackState(), isNull);
    });
  });

  group('DownloadRepository & Platform Contracts', () {
    late MelodicaDatabase database;
    late DownloadRepository repository;

    setUp(() {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      repository = DownloadRepository(database);
    });

    tearDown(() async {
      await database.close();
    });

    test(
      'persists download lifecycle, snake_case statuses, progress, and cleanup',
      () async {
        final DownloadItem first = DownloadItem(
          id: 'dl_1',
          url: 'https://cdn.example.com/track_one.mp3',
          status: DownloadStatus.downloading,
          stagingPath: '/tmp/staging/dl_1.part',
          suggestedFileName: 'track_one.mp3',
          title: 'Track One',
          artist: 'Nora',
          albumArtist: 'Nora Ensemble',
          album: 'Sketches',
          progress: 0.25,
          bytesReceived: 2500000,
          totalBytes: 10000000,
          createdAt: DateTime.fromMillisecondsSinceEpoch(1000),
        );
        final DownloadItem second = DownloadItem(
          id: 'dl_2',
          url: 'https://cdn.example.com/broken.mp3',
          status: DownloadStatus.failed,
          suggestedFileName: 'broken.mp3',
          errorMessage: 'Expected direct audio Content-Type, received text/html.',
          createdAt: DateTime.fromMillisecondsSinceEpoch(2000),
        );

        await repository.upsertDownload(first);
        await repository.upsertDownload(second);

        final List<DownloadItem> ordered = await repository.getAllDownloads();
        expect(
          ordered.map((DownloadItem d) => d.id).toList(),
          const <String>['dl_2', 'dl_1'],
        );

        expect(
          await repository.updateProgress(
            'dl_1',
            progress: 1.0,
            bytesReceived: 10000000,
            totalBytes: 10000000,
          ),
          isTrue,
        );
        expect(
          await repository.updateStatus(
            'dl_1',
            DownloadStatus.readyToSave,
            stagingPath: '/tmp/staging/track_one.mp3',
          ),
          isTrue,
        );

        final Database raw = await database.open();
        final List<Map<String, Object?>> rawReady = await raw.query(
          MelodicaSchema.downloadsTable,
          where: 'id = ?',
          whereArgs: const <Object?>['dl_1'],
        );
        expect(rawReady.single['status'], 'ready_to_save');

        final List<DownloadItem> readyItems =
            await repository.getDownloadsByStatus(DownloadStatus.readyToSave);
        expect(readyItems.single.id, 'dl_1');
        expect(readyItems.single.albumArtist, 'Nora Ensemble');
        expect(readyItems.single.stagingPath, '/tmp/staging/track_one.mp3');

        expect(
          await repository.updateStatus(
            'dl_1',
            DownloadStatus.saved,
            clearStagingPath: true,
          ),
          isTrue,
        );
        expect((await repository.getDownloadById('dl_1'))!.stagingPath, isNull);

        expect(await repository.deleteDownload('dl_2'), isTrue);
        expect(await repository.clearAllDownloads(), 1);
        expect(await repository.getAllDownloads(), isEmpty);
      },
    );

    test('platform data contracts expose expected properties cleanly', () {
      expect(ExtractedAudioMetadata.empty.hasArtwork, isFalse);

      final ExtractedAudioMetadata withArt = ExtractedAudioMetadata(
        title: 'Horizon',
        artworkBytes: Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF]),
        artworkMimeType: 'image/jpeg',
      );
      expect(withArt.hasArtwork, isTrue);

      final ScannedAudioFile scanned = ScannedAudioFile(
        mediaStoreId: 12,
        contentUri: 'content://media/external/audio/media/12',
        fileName: 'horizon.mp3',
        fileSizeBytes: 5120000,
        dateAdded: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      expect(scanned.fileName, 'horizon.mp3');

      final CommittedAudioFile committed = CommittedAudioFile(
        resolvedFileName: 'horizon (1).mp3',
        fileSizeBytes: 5120000,
        dateAdded: DateTime.fromMillisecondsSinceEpoch(2000),
      );
      expect(committed.resolvedFileName, 'horizon (1).mp3');

      const MediaBrowseNode playlistsTab = MediaBrowseNode(
        id: CarBrowseNodeIds.playlists,
        title: 'Playlists',
        isPlayable: false,
        isBrowsable: true,
      );
      expect(playlistsTab.isBrowsable, isTrue);
      expect(playlistsTab.isPlayable, isFalse);
    });
  });
}
