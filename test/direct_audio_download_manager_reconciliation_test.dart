import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/persistence_failure.dart';
import 'package:melodica/features/downloads/direct_audio_download_manager.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:melodica/features/downloads/http_audio_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/download_test_fixtures.dart';
import 'support/downloads_test_support.dart';
import 'support/failing_download_repository.dart';
import 'support/gated_audio_downloader.dart';

/// [DownloadRepository] fake counting how often persisted history is loaded.
class _CountingDownloadRepository extends DownloadRepository {
  /// Creates a counting repository over [database].
  _CountingDownloadRepository(super.database);

  /// Number of [getAllDownloads] invocations.
  int loadCount = 0;

  @override
  Future<List<DownloadItem>> getAllDownloads() {
    loadCount += 1;
    return super.getAllDownloads();
  }
}

/// [DownloadStagingStore] whose [exists] probe throws for one path.
///
/// Every other operation delegates to the real temp-dir-backed store passed in,
/// so healthy rows still reconcile and the orphaned-file sweep still runs while
/// [unreadablePath] behaves like an unreadable file.
class _UnreadablePathStagingStore extends DownloadStagingStore {
  /// Creates a store that throws a [FileSystemException] for [unreadablePath].
  _UnreadablePathStagingStore({
    required DownloadStagingStore delegate,
    required this.unreadablePath,
  }) : _delegate = delegate,
       super(stagingDirectoryResolver: delegate.ensureStagingDirectory);

  final DownloadStagingStore _delegate;

  /// Staging path whose existence probe throws like an unreadable file.
  final String unreadablePath;

  @override
  Future<bool> exists(String? stagingPath) async {
    if (stagingPath == unreadablePath) {
      throw const FileSystemException(
        'Permission denied while probing the staging file',
      );
    }

    return _delegate.exists(stagingPath);
  }

  @override
  Future<int> deleteOrphanedFiles(Set<String> referencedPaths) {
    return _delegate.deleteOrphanedFiles(referencedPaths);
  }
}

void main() {
  late Directory stagingDirectory;
  late MelodicaDatabase database;
  late DownloadRepository repository;
  late DownloadStagingStore stagingStore;

  setUpAll(sqfliteFfiInit);

  final List<DirectAudioDownloadManager> createdManagers =
      <DirectAudioDownloadManager>[];

  setUp(() async {
    stagingDirectory = await Directory.systemTemp.createTemp(
      'melodica_downloads_recovery_',
    );
    database = MelodicaDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.open();
    repository = DownloadRepository(database);
    stagingStore = createStagingStore(stagingDirectory);
  });

  tearDown(() async {
    for (final DirectAudioDownloadManager manager in createdManagers) {
      await manager.flushPendingWrites();
    }
    createdManagers.clear();
    await database.close();

    if (stagingDirectory.existsSync()) {
      await stagingDirectory.delete(recursive: true);
    }
  });

  /// Creates a manager over [downloadRepository] and [store], registering it
  /// for the group teardown flush.
  DirectAudioDownloadManager createManager({
    DownloadRepository? downloadRepository,
    AudioDownloader? downloader,
    DownloadStagingStore? store,
  }) {
    final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
      downloadRepository: downloadRepository ?? repository,
      stagingStore: store ?? stagingStore,
      downloader: downloader,
    );
    createdManagers.add(manager);
    addTearDown(() async {
      await manager.dispose();
      await manager.flushPendingWrites();
    });
    return manager;
  }

  group('startup reconciliation', () {
    test('fails interrupted downloads and deletes partial staging files', () async {
      final String partialPath = await createStagingFile(
        stagingDirectory,
        'interrupted.mp3',
        bytesLength: 400,
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_interrupted',
          status: DownloadStatus.downloading,
          stagingPath: partialPath,
          suggestedFileName: 'interrupted.mp3',
          progress: 0.4,
          bytesReceived: 400,
          totalBytes: 1000,
        ),
      );

      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      final DownloadItem item = findDownloadItem(
        manager.items,
        'dl_interrupted',
      )!;
      expect(item.status, DownloadStatus.failed);
      expect(
        item.errorMessage,
        'Download was interrupted. Tap Retry to download again.',
      );
      expect(item.stagingPath, isNull);
      expect(item.progress, 0.0);
      expect(item.bytesReceived, 0);
      expect(item.totalBytes, isNull);
      expect(File(partialPath).existsSync(), isFalse);

      final DownloadItem stored = (await repository.getDownloadById(
        'dl_interrupted',
      ))!;
      expect(stored.status, DownloadStatus.failed);
      expect(stored.errorMessage, contains('interrupted'));
      expect(stored.stagingPath, isNull);
    });

    test('fails readyToSave rows whose staged file vanished', () async {
      final String missingPath = p.join(stagingDirectory.path, 'gone.mp3');
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_missing',
          stagingPath: missingPath,
          suggestedFileName: 'gone.mp3',
        ),
      );

      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      final DownloadItem item = findDownloadItem(manager.items, 'dl_missing')!;
      expect(item.status, DownloadStatus.failed);
      expect(
        item.errorMessage,
        'Staged audio file is no longer available. Tap Retry to download again.',
      );
      expect(item.stagingPath, isNull);

      final DownloadItem stored = (await repository.getDownloadById(
        'dl_missing',
      ))!;
      expect(stored.status, DownloadStatus.failed);
      expect(stored.stagingPath, isNull);
      expect(stored.errorMessage, contains('no longer available'));
    });

    test('fails readyToSave rows that never got a staging path', () async {
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_null_path',
          stagingPath: null,
          suggestedFileName: 'null_path.mp3',
        ),
      );

      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      final DownloadItem item = findDownloadItem(
        manager.items,
        'dl_null_path',
      )!;
      expect(item.status, DownloadStatus.failed);
      expect(
        item.errorMessage,
        'Staged audio file is no longer available. Tap Retry to download again.',
      );
      expect(item.stagingPath, isNull);

      final DownloadItem stored = (await repository.getDownloadById(
        'dl_null_path',
      ))!;
      expect(stored.status, DownloadStatus.failed);
      expect(stored.stagingPath, isNull);
    });

    test('contains an unreadable staging path and still loads history', () async {
      final String healthyPath = await createStagingFile(
        stagingDirectory,
        'readable_row.mp3',
      );
      final String unreadablePath = p.join(
        stagingDirectory.path,
        'unreadable_row.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_readable',
          stagingPath: healthyPath,
          suggestedFileName: 'readable_row.mp3',
        ),
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_unreadable',
          stagingPath: unreadablePath,
          suggestedFileName: 'unreadable_row.mp3',
        ),
      );

      final DirectAudioDownloadManager manager = createManager(
        store: _UnreadablePathStagingStore(
          delegate: stagingStore,
          unreadablePath: unreadablePath,
        ),
      );

      await manager.initialize();

      expect(manager.hasInitialized, isTrue);
      expect(
        manager.initializationError,
        isNull,
        reason: 'one unreadable path must not abort history hydration',
      );
      expect(
        manager.items.map((DownloadItem item) => item.id),
        containsAll(<String>['dl_readable', 'dl_unreadable']),
      );

      final DownloadItem healthy = findDownloadItem(
        manager.items,
        'dl_readable',
      )!;
      expect(healthy.status, DownloadStatus.readyToSave);
      expect(healthy.stagingPath, healthyPath);
      expect(
        File(healthyPath).existsSync(),
        isTrue,
        reason: 'the orphan sweep must keep referenced staging files',
      );

      final DownloadItem unreadable = findDownloadItem(
        manager.items,
        'dl_unreadable',
      )!;
      expect(unreadable.status, DownloadStatus.failed);
      expect(
        unreadable.errorMessage,
        'Staged audio file is no longer available. Tap Retry to download again.',
      );
      expect(unreadable.stagingPath, isNull);

      final DownloadItem stored = (await repository.getDownloadById(
        'dl_unreadable',
      ))!;
      expect(stored.status, DownloadStatus.failed);
      expect(stored.stagingPath, isNull);
      expect(stored.errorMessage, contains('no longer available'));
    });

    test('contains an interrupted-row write failure and still loads every row', () async {
      final String partialPath = await createStagingFile(
        stagingDirectory,
        'contained_interrupted.mp3',
        bytesLength: 400,
      );
      final String healthyPath = await createStagingFile(
        stagingDirectory,
        'contained_healthy.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_contained_interrupted',
          status: DownloadStatus.downloading,
          stagingPath: partialPath,
          suggestedFileName: 'contained_interrupted.mp3',
          progress: 0.4,
          bytesReceived: 400,
          totalBytes: 1000,
        ),
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_contained_healthy',
          stagingPath: healthyPath,
          suggestedFileName: 'contained_healthy.mp3',
        ),
      );

      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
      failingRepository.failNext(
        DownloadRepositoryOperation.upsertDownload,
        itemMatches: (DownloadItem item) =>
            item.id == 'dl_contained_interrupted',
      );

      final DirectAudioDownloadManager manager = createManager(
        downloadRepository: failingRepository,
      );
      final List<PersistenceFailure> failures = <PersistenceFailure>[];
      final StreamSubscription<PersistenceFailure> subscription = manager
          .failureStream
          .listen(failures.add);
      addTearDown(subscription.cancel);

      await manager.initialize();

      expect(manager.hasInitialized, isTrue);
      expect(manager.initializationError, isNull);
      expect(
        manager.items.map((DownloadItem item) => item.id),
        containsAll(<String>[
          'dl_contained_interrupted',
          'dl_contained_healthy',
        ]),
      );

      final DownloadItem healthy = findDownloadItem(
        manager.items,
        'dl_contained_healthy',
      )!;
      expect(healthy.status, DownloadStatus.readyToSave);
      expect(healthy.stagingPath, healthyPath);
      expect(File(healthyPath).existsSync(), isTrue);

      final DownloadItem interrupted = findDownloadItem(
        manager.items,
        'dl_contained_interrupted',
      )!;
      expect(interrupted.status, DownloadStatus.failed);
      expect(
        interrupted.errorMessage,
        'Download was interrupted. Tap Retry to download again.',
      );
      expect(interrupted.stagingPath, isNull);
      expect(
        File(partialPath).existsSync(),
        isFalse,
        reason: 'partial files are still removed when the write fails',
      );

      await waitUntil(() => failures.isNotEmpty);
      expect(failures, hasLength(1));
      expect(failures.single.operation, 'reconcile_interrupted_download');
      expect(
        failures.single.message,
        'Could not update interrupted download state.',
      );

      final DownloadItem stored = (await failingRepository.getDownloadById(
        'dl_contained_interrupted',
      ))!;
      expect(
        stored.status,
        DownloadStatus.downloading,
        reason: 'the contained write failure must leave the row untouched',
      );
      expect(stored.stagingPath, partialPath);
      expect(
        failingRepository.invocationsOf(
          DownloadRepositoryOperation.upsertDownload,
        ),
        1,
      );
    });

    test('contains a missing-file write failure and still loads healthy rows', () async {
      final String missingPath = p.join(
        stagingDirectory.path,
        'contained_gone.mp3',
      );
      final String healthyPath = await createStagingFile(
        stagingDirectory,
        'contained_present.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_contained_gone',
          stagingPath: missingPath,
          suggestedFileName: 'contained_gone.mp3',
        ),
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_contained_present',
          stagingPath: healthyPath,
          suggestedFileName: 'contained_present.mp3',
        ),
      );

      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
      failingRepository.failNext(
        DownloadRepositoryOperation.upsertDownload,
        itemMatches: (DownloadItem item) => item.id == 'dl_contained_gone',
      );

      final DirectAudioDownloadManager manager = createManager(
        downloadRepository: failingRepository,
      );
      final List<PersistenceFailure> failures = <PersistenceFailure>[];
      final StreamSubscription<PersistenceFailure> subscription = manager
          .failureStream
          .listen(failures.add);
      addTearDown(subscription.cancel);

      await manager.initialize();

      expect(manager.hasInitialized, isTrue);
      expect(manager.initializationError, isNull);

      final DownloadItem gone = findDownloadItem(
        manager.items,
        'dl_contained_gone',
      )!;
      expect(gone.status, DownloadStatus.failed);
      expect(
        gone.errorMessage,
        'Staged audio file is no longer available. Tap Retry to download again.',
      );
      expect(gone.stagingPath, isNull);

      final DownloadItem present = findDownloadItem(
        manager.items,
        'dl_contained_present',
      )!;
      expect(present.status, DownloadStatus.readyToSave);
      expect(present.stagingPath, healthyPath);
      expect(File(healthyPath).existsSync(), isTrue);

      await waitUntil(() => failures.isNotEmpty);
      expect(failures, hasLength(1));
      expect(failures.single.operation, 'reconcile_missing_staging_file');
      expect(
        failures.single.message,
        'Could not update missing download file state.',
      );

      final DownloadItem stored = (await failingRepository.getDownloadById(
        'dl_contained_gone',
      ))!;
      expect(
        stored.status,
        DownloadStatus.readyToSave,
        reason: 'the contained write failure must leave the row untouched',
      );
      expect(stored.stagingPath, missingPath);
    });

    test('sweeps orphaned staging files while keeping referenced ones', () async {
      final String referencedPath = await createStagingFile(
        stagingDirectory,
        'referenced.mp3',
        bytesLength: 128,
      );
      final String orphanPath = await createStagingFile(
        stagingDirectory,
        'orphan.mp3',
        bytesLength: 64,
      );
      final String interruptedPath = await createStagingFile(
        stagingDirectory,
        'interrupted_partial.mp3',
        bytesLength: 32,
      );

      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_referenced',
          stagingPath: referencedPath,
          suggestedFileName: 'referenced.mp3',
          createdAt: DateTime.utc(2026, 5, 1, 12),
        ),
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_interrupted_sweep',
          status: DownloadStatus.downloading,
          stagingPath: interruptedPath,
          suggestedFileName: 'interrupted_partial.mp3',
          progress: 0.2,
          bytesReceived: 32,
          totalBytes: 160,
          createdAt: DateTime.utc(2026, 5, 1, 11),
        ),
      );

      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      expect(File(referencedPath).existsSync(), isTrue);
      expect(File(orphanPath).existsSync(), isFalse);
      expect(
        File(interruptedPath).existsSync(),
        isFalse,
        reason: 'partial files of interrupted rows are still removed',
      );
      expect(
        findDownloadItem(manager.items, 'dl_referenced')!.status,
        DownloadStatus.readyToSave,
      );
      expect(
        findDownloadItem(manager.items, 'dl_interrupted_sweep')!.status,
        DownloadStatus.failed,
      );
    });

    test('keeps readyToSave rows whose staged file still exists', () async {
      final String presentPath = await createStagingFile(
        stagingDirectory,
        'present.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_present',
          stagingPath: presentPath,
          suggestedFileName: 'present.mp3',
        ),
      );

      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      final DownloadItem item = findDownloadItem(manager.items, 'dl_present')!;
      expect(item.status, DownloadStatus.readyToSave);
      expect(item.stagingPath, presentPath);
      expect(item.errorMessage, isNull);
      expect(File(presentPath).existsSync(), isTrue);

      final DownloadItem stored = (await repository.getDownloadById(
        'dl_present',
      ))!;
      expect(stored.status, DownloadStatus.readyToSave);
      expect(stored.stagingPath, presentPath);
    });

    test('loads history once and returns persisted newest-first order', () async {
      final _CountingDownloadRepository countingRepository =
          _CountingDownloadRepository(database);
      await countingRepository.upsertDownload(
        buildDownloadItem(
          id: 'dl_old',
          suggestedFileName: 'old.mp3',
          createdAt: DateTime.utc(2026, 5, 1, 10),
        ),
      );
      await countingRepository.upsertDownload(
        buildDownloadItem(
          id: 'dl_new',
          suggestedFileName: 'new.mp3',
          createdAt: DateTime.utc(2026, 5, 1, 12),
        ),
      );
      await countingRepository.upsertDownload(
        buildDownloadItem(
          id: 'dl_mid',
          suggestedFileName: 'mid.mp3',
          createdAt: DateTime.utc(2026, 5, 1, 11),
        ),
      );

      final DirectAudioDownloadManager manager = createManager(
        downloadRepository: countingRepository,
      );
      await manager.initialize();
      await manager.initialize();

      expect(countingRepository.loadCount, 1);
      expect(manager.hasInitialized, isTrue);
      expect(
        manager.items.map((DownloadItem item) => item.id),
        <String>['dl_new', 'dl_mid', 'dl_old'],
      );
      expect(await repository.getAllDownloads(), hasLength(3));
    });
  });

  group('initialize recovery', () {
    test('retries after a transient load failure and reports the failure', () async {
      final String readyPath = await createStagingFile(
        stagingDirectory,
        'recovered.mp3',
      );
      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
      await failingRepository.upsertDownload(
        buildDownloadItem(
          id: 'dl_recovered',
          stagingPath: readyPath,
          suggestedFileName: 'recovered.mp3',
        ),
      );
      failingRepository.failNext(DownloadRepositoryOperation.getAllDownloads);

      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloadRepository: failingRepository,
        downloader: downloader,
      );
      final List<PersistenceFailure> failures = <PersistenceFailure>[];
      final StreamSubscription<PersistenceFailure> subscription = manager
          .failureStream
          .listen(failures.add);
      addTearDown(subscription.cancel);

      await expectLater(
        manager.initialize(),
        throwsA(isA<InjectedRepositoryFailure>()),
      );

      expect(manager.hasInitialized, isFalse);
      expect(manager.initializationError, isNotNull);
      expect(manager.items, isEmpty);

      await waitUntil(() => failures.isNotEmpty);
      expect(failures, hasLength(1));
      expect(failures.single.operation, 'initialize_downloads');
      expect(
        failures.single.message,
        'Could not load saved downloads. Please try again.',
      );

      await manager.initialize();

      expect(manager.hasInitialized, isTrue);
      expect(manager.initializationError, isNull);
      expect(
        manager.items.map((DownloadItem item) => item.id),
        <String>['dl_recovered'],
      );
      expect(
        failingRepository.invocationsOf(
          DownloadRepositoryOperation.getAllDownloads,
        ),
        2,
      );

      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/after_recovery.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));
      expect(
        findDownloadItem(manager.items, enqueued.id)?.status,
        DownloadStatus.downloading,
      );
    });
  });
}
