import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/artwork/artwork_cache_service.dart';
import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playback_state_repository.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/persistence_failure.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/media_storage/media_storage_gateway.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/platform/metadata/metadata_models.dart';
import 'package:melodica/core/platform/metadata/metadata_service.dart';
import 'package:melodica/core/widgets/artwork_frame.dart';
import 'package:melodica/features/downloads/audio_downloader.dart';
import 'package:melodica/features/downloads/direct_audio_download_manager.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:melodica/features/downloads/download_title_formatter.dart';
import 'package:melodica/features/downloads/downloads_controller.dart';
import 'package:melodica/features/downloads/downloads_tab_screen.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/downloads_test_support.dart';
import 'support/fake_audio_session_controller.dart';

/// 1x1 transparent PNG bytes for testing embedded artwork rendering/caching.
final Uint8List _samplePngBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2ZkAAAAASUVORK5CYII=',
  ),
);

/// Configurable in-memory [MetadataService] for save-time metadata tests.
class _FakeMetadataService implements MetadataService {
  _FakeMetadataService({
    this.metadataToReturn = ExtractedAudioMetadata.empty,
  });

  ExtractedAudioMetadata metadataToReturn;
  final List<({String filePath, AudioMetadataTagUpdate tags})> writeCalls =
      <({String filePath, AudioMetadataTagUpdate tags})>[];

  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) async {
    return metadataToReturn;
  }

  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async {
    writeCalls.add((filePath: filePath, tags: tags));
    return true;
  }
}

/// Configurable [MediaStorageGateway] supporting collision simulation and
/// low-storage commit failures.
class _RecordingMediaStorageGateway implements MediaStorageGateway {
  final List<ScannedAudioFile> watchedFiles = <ScannedAudioFile>[];
  final List<({String stagingFilePath, String desiredFileName, String? mimeType})>
      commitCalls =
      <({String stagingFilePath, String desiredFileName, String? mimeType})>[];

  final List<({int? mediaStoreId, String? contentUri, String? filePath})>
      deleteCalls =
      <({int? mediaStoreId, String? contentUri, String? filePath})>[];
  Object? commitError;
  int _nextId = 100;

  @override
  String get watchedDirectoryLabel => 'Music/Melodica/';

  @override
  Future<MediaPermissionStatus> checkPermissionStatus() async =>
      MediaPermissionStatus.granted;

  @override
  Future<MediaPermissionStatus> requestPermission() async =>
      MediaPermissionStatus.granted;

  @override
  Future<bool> openAppPermissionSettings() async => true;

  @override
  Future<List<ScannedAudioFile>> scanWatchedFolder() async =>
      List<ScannedAudioFile>.unmodifiable(watchedFiles);

  Completer<void>? commitGate;

  @override
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  }) async {
    commitCalls.add((
      stagingFilePath: stagingFilePath,
      desiredFileName: desiredFileName,
      mimeType: mimeType,
    ));

    if (commitGate != null) {
      await commitGate!.future;
    }

    if (commitError != null) {
      throw commitError!;
    }

    final String resolvedName = _resolveCollision(desiredFileName);
    final int id = _nextId++;
    final int size = File(stagingFilePath).lengthSync();
    final DateTime now = DateTime.utc(2026, 6, 1, 12);
    final String contentUri = 'content://media/external/audio/media/$id';

    watchedFiles.add(
      ScannedAudioFile(
        mediaStoreId: id,
        contentUri: contentUri,
        fileName: resolvedName,
        fileSizeBytes: size,
        dateAdded: now,
        lastModified: now,
        mimeType: mimeType,
      ),
    );

    return CommittedAudioFile(
      resolvedFileName: resolvedName,
      mediaStoreId: id,
      contentUri: contentUri,
      fileSizeBytes: size,
      dateAdded: now,
    );
  }

  @override
  Future<bool> deleteFile({
    int? mediaStoreId,
    String? contentUri,
    String? filePath,
  }) async {
    deleteCalls.add((
      mediaStoreId: mediaStoreId,
      contentUri: contentUri,
      filePath: filePath,
    ));
    return true;
  }

  /// Mimics MediaStore `track.mp3` -> `track (1).mp3` collision resolution.
  String _resolveCollision(String desiredFileName) {
    final Set<String> existing = watchedFiles
        .map((ScannedAudioFile file) => file.fileName.toLowerCase())
        .toSet();
    if (!existing.contains(desiredFileName.toLowerCase())) {
      return desiredFileName;
    }

    final int dotIndex = desiredFileName.lastIndexOf('.');
    final String base =
        dotIndex > 0 ? desiredFileName.substring(0, dotIndex) : desiredFileName;
    final String ext = dotIndex > 0 ? desiredFileName.substring(dotIndex) : '';
    int counter = 1;
    while (true) {
      final String candidate = '$base ($counter)$ext';
      if (!existing.contains(candidate.toLowerCase())) {
        return candidate;
      }
      counter++;
    }
  }
}

/// [MetadataService] that awaits [gate] during [readMetadata] to test
/// cancellation races.
class _GatedMetadataService implements MetadataService {
  _GatedMetadataService({required this.gate});

  final Completer<ExtractedAudioMetadata> gate;
  bool wasCalled = false;

  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) {
    wasCalled = true;
    return gate.future;
  }

  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async => true;
}

/// Immediate single-file [AudioDownloader] for deterministic staging tests.
class _ImmediateAudioDownloader implements AudioDownloader {
  _ImmediateAudioDownloader({
    required this.stagingDirectory,
    this.suggestedFileName = 'downloaded_track.mp3',
  });

  final Directory stagingDirectory;
  final String suggestedFileName;

  @override
  Future<HttpAudioDownloadResult> download({
    required String downloadId,
    required String url,
    required AudioDownloadCancelToken cancelToken,
    required DownloadProgressCallback onProgress,
  }) async {
    final String filePath = p.join(stagingDirectory.path, '$downloadId.mp3');
    await File(filePath).writeAsBytes(List<int>.filled(1024, 7));
    return HttpAudioDownloadResult.completed(
      stagingPath: filePath,
      suggestedFileName: suggestedFileName,
      bytesReceived: 1024,
      totalBytes: 1024,
    );
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('sanitizeDownloadFileName', () {
    test('replaces illegal characters while preserving extension', () {
      expect(
        sanitizeDownloadFileName('My: Track* <Live>? "Mix"|.mp3'),
        'My_ Track_ _Live__ _Mix__.mp3',
      );
      expect(
        sanitizeDownloadFileName('Wait... (Remix).mp3'),
        'Wait... (Remix).mp3',
      );
      expect(
        sanitizeDownloadFileName('...'),
        'downloaded_track.mp3',
      );
      expect(
        sanitizeDownloadFileName('..'),
        'downloaded_track.mp3',
      );
    });
  });

  group('DirectAudioDownloadManager save-time metadata & commit pipeline', () {
    late Directory tempDir;
    late Directory stagingDir;
    late Directory artworkDir;
    late MelodicaDatabase database;
    late DownloadRepository downloadRepository;
    late TrackRepository trackRepository;
    late DownloadStagingStore stagingStore;
    late _FakeMetadataService metadataService;
    late _RecordingMediaStorageGateway mediaGateway;
    late ArtworkCacheService artworkCacheService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('melodica_save_commit_');
      stagingDir = Directory(p.join(tempDir.path, 'staging'));
      artworkDir = Directory(p.join(tempDir.path, 'artwork'));
      await stagingDir.create(recursive: true);

      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.open();

      downloadRepository = DownloadRepository(database);
      trackRepository = TrackRepository(database);
      stagingStore = createStagingStore(stagingDir);
      metadataService = _FakeMetadataService();
      mediaGateway = _RecordingMediaStorageGateway();
      artworkCacheService = ArtworkCacheService(
        cacheDirectoryProvider: () async => artworkDir,
        imageProcessor: (
          Uint8List rawBytes, {
          required int maxDimension,
          required String label,
        }) async {
          return ProcessedArtwork(
            pngBytes: rawBytes,
            palette: MockFixtures.palettes.first,
          );
        },
      );
    });

    tearDown(() async {
      await database.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('reads embedded metadata when entering readyToSave', () async {
      metadataService.metadataToReturn = ExtractedAudioMetadata(
        title: 'Solaris Drift',
        artist: 'Klara Vance',
        albumArtist: 'Klara Vance',
        album: 'Nocturne EP',
        duration: const Duration(minutes: 3, seconds: 42),
        artworkBytes: _samplePngBytes,
        artworkMimeType: 'image/png',
        trackNumber: 2,
        discNumber: 1,
      );

      final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
        downloadRepository: downloadRepository,
        stagingStore: stagingStore,
        downloader: _ImmediateAudioDownloader(
          stagingDirectory: stagingDir,
          suggestedFileName: 'solaris_raw.mp3',
        ),
        metadataService: metadataService,
        mediaStorageGateway: mediaGateway,
        trackRepository: trackRepository,
        artworkCacheService: artworkCacheService,
      );
      addTearDown(manager.dispose);

      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.com/solaris_raw.mp3',
      );
      await waitUntil(
        () => manager.items.first.status == DownloadStatus.readyToSave,
      );

      final DownloadItem ready = manager.items.singleWhere(
        (DownloadItem item) => item.id == enqueued.id,
      );
      expect(ready.title, 'Solaris Drift');
      expect(ready.artist, 'Klara Vance');
      expect(ready.albumArtist, 'Klara Vance');
      expect(ready.album, 'Nocturne EP');
      expect(ready.duration, const Duration(minutes: 3, seconds: 42));
      expect(ready.artworkBytes, _samplePngBytes);
      expect(ready.suggestedFileName, 'solaris_raw.mp3');
    });

    test(
      'saveReviewedMetadata writes tags, commits collision-safe file, persists track with hasCustomMetadata, deletes staging, and survives rescan',
      () async {
        // Pre-populate Music/Melodica/ with track.mp3 to trigger collision -> track (1).mp3.
        mediaGateway.watchedFiles.add(
          ScannedAudioFile(
            mediaStoreId: 50,
            contentUri: 'content://media/external/audio/media/50',
            fileName: 'track.mp3',
            fileSizeBytes: 512,
            dateAdded: DateTime.utc(2026, 5, 1),
          ),
        );

        metadataService.metadataToReturn = ExtractedAudioMetadata(
          title: 'Original Embedded Title',
          artist: 'Original Artist',
          album: 'Original Album',
          duration: const Duration(minutes: 4, seconds: 5),
          artworkBytes: _samplePngBytes,
          artworkMimeType: 'image/png',
        );

        final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
          downloadRepository: downloadRepository,
          stagingStore: stagingStore,
          downloader: _ImmediateAudioDownloader(
            stagingDirectory: stagingDir,
            suggestedFileName: 'track.mp3',
          ),
          metadataService: metadataService,
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
          artworkCacheService: artworkCacheService,
        );
        addTearDown(manager.dispose);

        final DownloadItem enqueued = await manager.enqueueDownload(
          'https://cdn.example.com/track.mp3',
        );
        await waitUntil(
          () => manager.items.first.status == DownloadStatus.readyToSave,
        );

        final String stagingPath = manager.items.single.stagingPath!;
        expect(File(stagingPath).existsSync(), isTrue);

        final String? saveError = await manager.saveReviewedMetadata(
          id: enqueued.id,
          title: 'Edited Title',
          artist: 'Edited Artist',
          album: 'Edited Album',
          fileName: 'track:.mp3',
        );

        expect(saveError, isNull);
        expect(metadataService.writeCalls, hasLength(1));
        expect(metadataService.writeCalls.single.tags.title, 'Edited Title');
        expect(metadataService.writeCalls.single.tags.artist, 'Edited Artist');
        expect(metadataService.writeCalls.single.tags.album, 'Edited Album');

        // Illegal ':' was sanitized before MediaStore commit, then collision resolved.
        expect(mediaGateway.commitCalls, hasLength(1));
        expect(mediaGateway.commitCalls.single.desiredFileName, 'track_.mp3');

        // Now save a second time with 'track.mp3' to verify collision -> 'track (1).mp3'.
        final DownloadItem second = await manager.enqueueDownload(
          'https://cdn.example.com/track.mp3',
        );
        await waitUntil(
          () => manager.items.first.status == DownloadStatus.readyToSave,
        );
        final String? secondError = await manager.saveReviewedMetadata(
          id: second.id,
          title: 'Second Track',
          artist: 'Second Artist',
          album: 'Second Album',
          fileName: 'track.mp3',
        );
        expect(secondError, isNull);

        final DownloadItem savedSecond = manager.items.firstWhere(
          (DownloadItem item) => item.id == second.id,
        );
        expect(savedSecond.status, DownloadStatus.saved);
        expect(savedSecond.suggestedFileName, 'track (1).mp3');
        expect(savedSecond.stagingPath, isNull);
        expect(File(stagingPath).existsSync(), isFalse);

        final List<Track> dbTracks = await trackRepository.getAllTracks();
        final Track committedTrack = dbTracks.firstWhere(
          (Track t) => t.fileName == 'track (1).mp3',
        );
        expect(committedTrack.title, 'Second Track');
        expect(committedTrack.artist, 'Second Artist');
        expect(committedTrack.album, 'Second Album');
        expect(committedTrack.hasCustomMetadata, isTrue);
        expect(committedTrack.hasArtwork, isTrue);
        expect(committedTrack.artworkCachePath, isNotNull);

        // Full library rescan must preserve edited metadata because hasCustomMetadata == true.
        metadataService.metadataToReturn = const ExtractedAudioMetadata(
          title: 'Overwritten By Scanner',
          artist: 'Wrong Scanner Artist',
          album: 'Wrong Scanner Album',
        );
        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
          metadataService: metadataService,
          artworkCacheService: artworkCacheService,
        );
        await syncService.sync();

        final Track afterRescan = (await trackRepository.getTrackById(
          committedTrack.id,
        ))!;
        expect(afterRescan.title, 'Second Track');
        expect(afterRescan.artist, 'Second Artist');
        expect(afterRescan.album, 'Second Album');
        expect(afterRescan.hasCustomMetadata, isTrue);
      },
    );

    test(
      'preserves staging file and readyToSave status on low-storage MediaStore failure',
      () async {
        final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
          downloadRepository: downloadRepository,
          stagingStore: stagingStore,
          downloader: _ImmediateAudioDownloader(
            stagingDirectory: stagingDir,
            suggestedFileName: 'big_track.mp3',
          ),
          metadataService: metadataService,
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
          artworkCacheService: artworkCacheService,
        );
        addTearDown(manager.dispose);

        final List<PersistenceFailure> failures = <PersistenceFailure>[];
        final StreamSubscription<PersistenceFailure> sub =
            manager.failureStream.listen(failures.add);
        addTearDown(sub.cancel);

        final DownloadItem enqueued = await manager.enqueueDownload(
          'https://cdn.example.com/big_track.mp3',
        );
        await waitUntil(
          () => manager.items.first.status == DownloadStatus.readyToSave,
        );

        final String stagingPath = manager.items.single.stagingPath!;
        mediaGateway.commitError = PlatformException(
          code: 'INSUFFICIENT_STORAGE',
          message:
              'Not enough storage space to save this file to Music/Melodica/.',
        );

        final String? error = await manager.saveReviewedMetadata(
          id: enqueued.id,
          title: 'Big Track',
          artist: 'Aria',
          album: 'Horizon',
          fileName: 'big_track.mp3',
        );

        await Future<void>.delayed(Duration.zero);
        expect(
          error,
          'Not enough storage space to save this file to Music/Melodica/.',
        );
        expect(failures, isNotEmpty);
        expect(manager.items.single.status, DownloadStatus.readyToSave);
        expect(manager.items.single.stagingPath, stagingPath);
        expect(File(stagingPath).existsSync(), isTrue);
        expect(await trackRepository.getAllTracks(), isEmpty);
      },
    );

    test(
      'skips writeMetadata when unedited and preserves post-restart trackNumber, discNumber, and albumArtist',
      () async {
        final File stagedFile = File(p.join(stagingDir.path, 'post_restart.mp3'));
        await stagedFile.writeAsBytes(List<int>.filled(1024, 9));

        await downloadRepository.upsertDownload(
          DownloadItem(
            id: 'dl_restart',
            url: 'https://cdn.example.com/post_restart.mp3',
            status: DownloadStatus.readyToSave,
            stagingPath: stagedFile.path,
            suggestedFileName: 'Wait... (Remix).mp3',
            title: 'Original Title',
            artist: 'Original Artist',
            album: 'Original Album',
            progress: 1.0,
            bytesReceived: 1024,
            totalBytes: 1024,
            createdAt: DateTime.utc(2026, 6, 1),
          ),
        );

        metadataService.metadataToReturn = ExtractedAudioMetadata(
          title: 'Original Title',
          artist: 'Original Artist',
          albumArtist: 'Album Collective',
          album: 'Original Album',
          trackNumber: 7,
          discNumber: 2,
          duration: const Duration(minutes: 5, seconds: 10),
          artworkBytes: _samplePngBytes,
          artworkMimeType: 'image/png',
        );

        final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
          downloadRepository: downloadRepository,
          stagingStore: stagingStore,
          metadataService: metadataService,
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
          artworkCacheService: artworkCacheService,
        );
        addTearDown(manager.dispose);
        await manager.initialize();

        // Save with edited title: fallbackMeta must supply trackNumber, discNumber, albumArtist.
        final String? err = await manager.saveReviewedMetadata(
          id: 'dl_restart',
          title: 'Edited Post-Restart Title',
          artist: 'Original Artist',
          album: 'Original Album',
          fileName: 'Wait... (Remix).mp3',
        );
        expect(err, isNull);
        expect(metadataService.writeCalls, hasLength(1));
        expect(metadataService.writeCalls.single.tags.trackNumber, 7);
        expect(metadataService.writeCalls.single.tags.discNumber, 2);
        expect(
          metadataService.writeCalls.single.tags.albumArtist,
          'Album Collective',
        );
        expect(
          mediaGateway.commitCalls.single.desiredFileName,
          'Wait... (Remix).mp3',
        );

        final Track storedTrack = (await trackRepository.getAllTracks()).single;
        expect(storedTrack.trackNumber, 7);
        expect(storedTrack.discNumber, 2);
        expect(storedTrack.albumArtist, 'Album Collective');
        expect(storedTrack.hasCustomMetadata, isTrue);
        expect(manager.items.single.artworkBytes, isNull);

        // Unedited save must skip writeMetadata completely.
        final File uneditedFile = File(p.join(stagingDir.path, 'unedited.mp3'));
        await uneditedFile.writeAsBytes(List<int>.filled(512, 4));
        await downloadRepository.upsertDownload(
          DownloadItem(
            id: 'dl_unedited',
            url: 'https://cdn.example.com/unedited.mp3',
            status: DownloadStatus.readyToSave,
            stagingPath: uneditedFile.path,
            suggestedFileName: 'unedited.mp3',
            title: 'Original Title',
            artist: 'Original Artist',
            album: 'Original Album',
            progress: 1.0,
            bytesReceived: 512,
            totalBytes: 512,
            createdAt: DateTime.utc(2026, 6, 2),
          ),
        );
        final DirectAudioDownloadManager manager2 = DirectAudioDownloadManager(
          downloadRepository: downloadRepository,
          stagingStore: stagingStore,
          metadataService: metadataService,
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
          artworkCacheService: artworkCacheService,
        );
        addTearDown(manager2.dispose);
        await manager2.initialize();

        metadataService.writeCalls.clear();
        final String? uneditedErr = await manager2.saveReviewedMetadata(
          id: 'dl_unedited',
          title: 'Original Title',
          artist: 'Original Artist',
          album: 'Original Album',
          fileName: 'unedited.mp3',
        );
        expect(uneditedErr, isNull);
        expect(metadataService.writeCalls, isEmpty);
      },
    );

    test(
      'ignores concurrent saveReviewedMetadata calls for the same download',
      () async {
        final File stagedFile = File(p.join(stagingDir.path, 'concurrent.mp3'));
        await stagedFile.writeAsBytes(List<int>.filled(1024, 5));

        await downloadRepository.upsertDownload(
          DownloadItem(
            id: 'dl_concurrent',
            url: 'https://cdn.example.com/concurrent.mp3',
            status: DownloadStatus.readyToSave,
            stagingPath: stagedFile.path,
            suggestedFileName: 'concurrent.mp3',
            title: 'Concurrent',
            progress: 1.0,
            bytesReceived: 1024,
            totalBytes: 1024,
            createdAt: DateTime.utc(2026, 6, 1),
          ),
        );

        mediaGateway.commitGate = Completer<void>();

        final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
          downloadRepository: downloadRepository,
          stagingStore: stagingStore,
          metadataService: metadataService,
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
        );
        addTearDown(manager.dispose);
        await manager.initialize();

        final Future<String?> first = manager.saveReviewedMetadata(
          id: 'dl_concurrent',
          title: 'Concurrent',
          artist: 'Artist',
          album: 'Album',
          fileName: 'concurrent.mp3',
        );
        final Future<String?> second = manager.saveReviewedMetadata(
          id: 'dl_concurrent',
          title: 'Concurrent',
          artist: 'Artist',
          album: 'Album',
          fileName: 'concurrent.mp3',
        );

        await waitUntil(() => mediaGateway.commitCalls.isNotEmpty);
        expect(mediaGateway.commitCalls, hasLength(1));

        mediaGateway.commitGate!.complete();
        expect(await first, isNull);
        expect(await second, isNull);
        expect(mediaGateway.commitCalls, hasLength(1));
      },
    );

    test(
      'cancelling while readStagingMetadata is awaiting does not transition to readyToSave',
      () async {
        final Completer<ExtractedAudioMetadata> metadataGate =
            Completer<ExtractedAudioMetadata>();
        final _GatedMetadataService gatedMetadata = _GatedMetadataService(
          gate: metadataGate,
        );

        final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
          downloadRepository: downloadRepository,
          stagingStore: stagingStore,
          downloader: _ImmediateAudioDownloader(
            stagingDirectory: stagingDir,
            suggestedFileName: 'race.mp3',
          ),
          metadataService: gatedMetadata,
          mediaStorageGateway: mediaGateway,
          trackRepository: trackRepository,
        );
        addTearDown(manager.dispose);

        final DownloadItem enqueued = await manager.enqueueDownload(
          'https://cdn.example.com/race.mp3',
        );
        await waitUntil(() => gatedMetadata.wasCalled);

        await manager.cancelDownload(enqueued.id);
        metadataGate.complete(
          const ExtractedAudioMetadata(title: 'Should Be Ignored'),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(manager.items.single.status, DownloadStatus.cancelled);
        expect(
          File(p.join(stagingDir.path, '${enqueued.id}.mp3')).existsSync(),
          isFalse,
        );
      },
    );
  });

  group('ReviewAndSaveSheet & DownloadsTabScreen save integration', () {
    late Directory tempDir;
    late Directory stagingDir;
    late MelodicaDatabase database;
    late DownloadRepository downloadRepository;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;
    late PlaybackStateRepository playbackStateRepository;
    late DownloadStagingStore stagingStore;
    late _FakeMetadataService metadataService;
    late _RecordingMediaStorageGateway mediaGateway;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('melodica_save_ui_');
      stagingDir = Directory(p.join(tempDir.path, 'staging'));
      await stagingDir.create(recursive: true);

      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.open();

      downloadRepository = DownloadRepository(database);
      trackRepository = TrackRepository(database);
      playlistRepository = PlaylistRepository(database);
      playbackStateRepository = PlaybackStateRepository(database);
      stagingStore = createStagingStore(stagingDir);
      metadataService = _FakeMetadataService(
        metadataToReturn: ExtractedAudioMetadata(
          title: 'Lazy Loaded Title',
          artist: 'Lazy Artist',
          album: 'Lazy Album',
          duration: const Duration(minutes: 2, seconds: 15),
          artworkBytes: _samplePngBytes,
          artworkMimeType: 'image/png',
        ),
      );
      mediaGateway = _RecordingMediaStorageGateway();
    });

    tearDown(() async {
      await database.close();
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'Review & Save shows artwork preview, surfaces commit errors without closing, and refreshes Library on Save',
      (WidgetTester tester) async {
        late File stagedFile;
        late DirectAudioDownloadManager manager;
        late DownloadsController downloadsController;
        late MockPlaybackController playbackController;
        late LibraryController libraryController;

        await tester.runAsync(() async {
          stagedFile = File(p.join(stagingDir.path, 'dl_ui.mp3'));
          await stagedFile.writeAsBytes(List<int>.filled(2048, 3));

          await downloadRepository.upsertDownload(
            DownloadItem(
              id: 'dl_ui',
              url: 'https://cdn.example.com/dl_ui.mp3',
              status: DownloadStatus.readyToSave,
              stagingPath: stagedFile.path,
              suggestedFileName: 'dl_ui.mp3',
              title: 'Initial Title',
              progress: 1.0,
              bytesReceived: 2048,
              totalBytes: 2048,
              createdAt: DateTime.utc(2026, 6, 1),
            ),
          );

          manager = DirectAudioDownloadManager(
            downloadRepository: downloadRepository,
            stagingStore: stagingStore,
            metadataService: metadataService,
            mediaStorageGateway: mediaGateway,
            trackRepository: trackRepository,
          );
          downloadsController =
              DownloadsController.live(downloadManager: manager);
          playbackController = MockPlaybackController.live(
            trackRepository: trackRepository,
            playlistRepository: playlistRepository,
            playbackStateRepository: playbackStateRepository,
            audioSessionController: FakeAudioSessionController(),
          );
          final LibrarySyncService syncService = LibrarySyncService(
            mediaStorageGateway: mediaGateway,
            trackRepository: trackRepository,
            metadataService: metadataService,
          );
          libraryController = LibraryController(
            mediaStorageGateway: mediaGateway,
            syncService: syncService,
            trackRepository: trackRepository,
            playlistRepository: playlistRepository,
            playbackController: playbackController,
            initialPermissionStatus: MediaPermissionStatus.granted,
          );

          await downloadsController.initialize();
        });

        addTearDown(() async {
          downloadsController.dispose();
          libraryController.dispose();
          playbackController.dispose();
          await tester.runAsync(() => manager.dispose());
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: MelodicaTheme.dark(),
            home: MelodicaShellScope(
              bottomInset: 0,
              libraryController: libraryController,
              child: Scaffold(
                body: DownloadsTabScreen(controller: downloadsController),
              ),
            ),
          ),
        );
        await tester.pump();
        await pumpUntil(tester, () => downloadsController.items.isNotEmpty);

        await tester.tap(find.text('Review & Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();

        // Lazy-loaded artwork preview should be rendered via MemoryImage on ArtworkFrame.
        final ArtworkFrame artworkFrame = tester.widget<ArtworkFrame>(
          find.byType(ArtworkFrame),
        );
        expect(artworkFrame.imageProvider, isA<MemoryImage>());
        expect(find.textContaining('2:15'), findsOneWidget);

        // Simulate low-storage error on Save: sheet stays open and shows error.
        mediaGateway.commitError = PlatformException(
          code: 'INSUFFICIENT_STORAGE',
          message: 'Not enough storage space.',
        );
        await tester.tap(find.text('Save'));
        await tester.pump();
        await pumpUntil(
          tester,
          () => find.text('Not enough storage space.').evaluate().isNotEmpty,
        );

        expect(find.text('Not enough storage space.'), findsOneWidget);
        expect(find.text('Review & Save'), findsWidgets);
        expect(stagedFile.existsSync(), isTrue);

        // Clear error and save again: sheet closes, Library & Search catalog refreshes.
        mediaGateway.commitError = null;
        await tester.tap(find.text('Save'));
        await tester.pump();
        await pumpUntil(
          tester,
          () => playbackController.tracks.isNotEmpty,
        );

        expect(playbackController.tracks, hasLength(1));
        expect(playbackController.tracks.single.fileName, 'dl_ui.mp3');
        expect(stagedFile.existsSync(), isFalse);

        // Allow background SmartListCatalog SQLite refresh queries to settle.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      },
    );
  });
}
