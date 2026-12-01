import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/persistence_failure.dart';
import 'package:melodica/core/platform/downloads/download_notification_service.dart';
import 'package:melodica/features/downloads/direct_audio_download_manager.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:melodica/features/downloads/http_audio_downloader.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/download_test_fixtures.dart';
import 'support/downloads_test_support.dart';
import 'support/failing_download_repository.dart';
import 'support/gated_audio_downloader.dart';
import 'support/gated_download_repository.dart';
import 'support/recording_download_notification_service.dart';
import 'support/throwing_audio_downloader.dart';
import 'support/throwing_download_notification_service.dart';

void main() {
  late Directory stagingDirectory;
  late MelodicaDatabase database;
  late DownloadRepository repository;
  late DownloadStagingStore stagingStore;
  late int clockTick;

  setUpAll(sqfliteFfiInit);

  final List<DirectAudioDownloadManager> createdManagers =
      <DirectAudioDownloadManager>[];

  setUp(() async {
    stagingDirectory = await Directory.systemTemp.createTemp(
      'melodica_downloads_manager_',
    );
    database = MelodicaDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.open();
    repository = DownloadRepository(database);
    stagingStore = createStagingStore(stagingDirectory);
    clockTick = 0;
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

  /// Monotonic timestamp source so newest-first ordering is deterministic.
  DateTime testClock() {
    return DateTime.utc(2026, 5, 1).add(Duration(seconds: clockTick++));
  }

  /// Creates a manager over the shared repository and staging store.
  DirectAudioDownloadManager createManager({
    DownloadRepository? downloadRepository,
    AudioDownloader? downloader,
    DownloadNotificationService notificationService =
        const NoopDownloadNotificationService(),
    int maxConcurrentDownloads = 3,
    Duration notificationThrottleInterval = const Duration(seconds: 1),
  }) {
    final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
      downloadRepository: downloadRepository ?? repository,
      stagingStore: stagingStore,
      downloader: downloader,
      notificationService: notificationService,
      maxConcurrentDownloads: maxConcurrentDownloads,
      notificationThrottleInterval: notificationThrottleInterval,
      clock: testClock,
    );
    createdManagers.add(manager);
    addTearDown(() async {
      await manager.dispose();
      await manager.flushPendingWrites();
    });
    return manager;
  }

  /// Returns the manager item matching [id], failing when absent.
  DownloadItem itemOf(DirectAudioDownloadManager manager, String id) {
    return findDownloadItem(manager.items, id)!;
  }

  /// Builds a completed result naming [fileName] and [bytesLength] bytes.
  HttpAudioDownloadResult completedResult(
    String fileName, {
    int bytesLength = 1000,
    String? stagingPath,
  }) {
    return HttpAudioDownloadResult.completed(
      stagingPath: stagingPath,
      suggestedFileName: fileName,
      bytesReceived: bytesLength,
      totalBytes: bytesLength,
    );
  }

  group('enqueueDownload', () {
    test('persists a downloading row, derives the title, and orders newest first', () async {
      final DirectAudioDownloadManager manager = createManager(
        downloader: GatedAudioDownloader(),
      );

      final DownloadItem first = await manager.enqueueDownload(
        'https://cdn.example.org/audio/first_track.mp3',
      );
      final DownloadItem second = await manager.enqueueDownload(
        'https://cdn.example.org/audio/second_track.m4a',
      );

      expect(first.status, DownloadStatus.downloading);
      expect(first.suggestedFileName, 'first_track.mp3');
      expect(first.title, 'First Track');
      expect(first.progress, 0.0);
      expect(first.bytesReceived, 0);
      expect(first.totalBytes, isNull);
      expect(second.title, 'Second Track');
      expect(
        manager.items.map((DownloadItem item) => item.id),
        <String>[second.id, first.id],
      );

      final DownloadItem? persisted = await repository.getDownloadById(
        first.id,
      );
      expect(persisted, isNotNull);
      expect(persisted!.status, DownloadStatus.downloading);
      expect(persisted.url, 'https://cdn.example.org/audio/first_track.mp3');
      expect(
        (await repository.getAllDownloads()).map((DownloadItem item) => item.id),
        <String>[second.id, first.id],
      );
    });

    test('downloads through the real HTTP downloader into readyToSave', () async {
      final HttpServer server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));

      final List<int> body = List<int>.generate(
        24 * 1024,
        (int index) => index % 251,
      );
      server.listen((HttpRequest request) async {
        request.response.headers.contentType = ContentType('audio', 'mpeg');
        request.response.contentLength = body.length;
        request.response.add(body);
        await request.response.close();
      });

      final DirectAudioDownloadManager manager = createManager(
        downloader: HttpAudioDownloader(
          stagingStore: stagingStore,
          progressThrottleInterval: Duration.zero,
        ),
      );
      final String url =
          'http://127.0.0.1:${server.port}/audio/harbor_lights.mp3';
      final DownloadItem enqueued = await manager.enqueueDownload(url);

      await waitUntil(
        () => itemOf(manager, enqueued.id).status == DownloadStatus.readyToSave,
      );

      final DownloadItem ready = itemOf(manager, enqueued.id);
      expect(ready.progress, 1.0);
      expect(ready.bytesReceived, body.length);
      expect(ready.totalBytes, body.length);
      expect(ready.suggestedFileName, 'harbor_lights.mp3');
      expect(ready.title, 'Harbor Lights');
      expect(ready.stagingPath, isNotNull);
      expect(p.dirname(ready.stagingPath!), stagingDirectory.path);
      expect(await File(ready.stagingPath!).readAsBytes(), body);

      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          enqueued.id,
        );
        return stored?.status == DownloadStatus.readyToSave &&
            stored?.stagingPath == ready.stagingPath;
      });

      final DownloadItem persisted = (await repository.getDownloadById(
        enqueued.id,
      ))!;
      expect(persisted.totalBytes, body.length);
      expect(persisted.suggestedFileName, 'harbor_lights.mp3');
    });
  });

  group('queueing and concurrency', () {
    test('runs at most maxConcurrentDownloads and drains the queue in order', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        maxConcurrentDownloads: 2,
      );

      final List<String> ids = <String>[];

      for (int index = 1; index <= 4; index++) {
        final DownloadItem item = await manager.enqueueDownload(
          'https://cdn.example.org/audio/track_$index.mp3',
        );
        ids.add(item.id);
      }

      await waitUntil(() => downloader.startedIds.length == 2);
      expect(downloader.startedIds, <String>[ids[0], ids[1]]);
      expect(downloader.maxObservedConcurrency, 2);

      downloader.finish(ids[0], completedResult('track_1.mp3'));
      await waitUntil(() => downloader.startedIds.length == 3);
      expect(downloader.startedIds, <String>[ids[0], ids[1], ids[2]]);

      downloader.finish(ids[1], completedResult('track_2.mp3'));
      await waitUntil(() => downloader.startedIds.length == 4);
      expect(downloader.startedIds, ids);

      downloader.finish(ids[2], completedResult('track_3.mp3'));
      downloader.finish(ids[3], completedResult('track_4.mp3'));

      await waitUntil(
        () => manager.items.every(
          (DownloadItem item) => item.status == DownloadStatus.readyToSave,
        ),
      );

      expect(downloader.maxObservedConcurrency, 2);
      expect(
        manager.items.map((DownloadItem item) => item.suggestedFileName),
        <String>[
          'track_4.mp3',
          'track_3.mp3',
          'track_2.mp3',
          'track_1.mp3',
        ],
      );
    });
  });

  group('progress streaming', () {
    test('applies live progress, emits snapshots, and persists the result', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/live_wire.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      final List<List<DownloadItem>> emissions = <List<DownloadItem>>[];
      final StreamSubscription<List<DownloadItem>> subscription = manager
          .itemsStream
          .listen(emissions.add);
      addTearDown(subscription.cancel);

      downloader.emitProgress(
        enqueued.id,
        progress: 0.5,
        bytesReceived: 500,
        totalBytes: 1000,
        suggestedFileName: 'live_wire.mp3',
      );

      final DownloadItem updated = itemOf(manager, enqueued.id);
      expect(updated.progress, 0.5);
      expect(updated.bytesReceived, 500);
      expect(updated.totalBytes, 1000);
      expect(updated.stagingPath, isNull);

      await waitUntil(
        () => emissions.any(
          (List<DownloadItem> snapshot) =>
              findDownloadItem(snapshot, enqueued.id)?.progress == 0.5,
        ),
      );

      downloader.finish(
        enqueued.id,
        completedResult('live_wire.mp3', bytesLength: 1000),
      );
      await waitUntil(
        () => itemOf(manager, enqueued.id).status == DownloadStatus.readyToSave,
      );

      final DownloadItem ready = itemOf(manager, enqueued.id);
      expect(ready.progress, 1.0);
      expect(ready.bytesReceived, 1000);
      expect(ready.title, 'Live Wire');

      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          enqueued.id,
        );
        return stored?.status == DownloadStatus.readyToSave &&
            stored?.progress == 1.0 &&
            stored?.bytesReceived == 1000;
      });
    });
  });

  group('cancelDownload', () {
    test('aborts an active download and deletes the partial staging file', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/partial_take.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      final String partialPath = await createStagingFile(
        stagingDirectory,
        'partial_take.mp3',
        bytesLength: 512,
      );
      downloader.emitProgress(
        enqueued.id,
        progress: 0.25,
        bytesReceived: 512,
        totalBytes: 2048,
        suggestedFileName: 'partial_take.mp3',
        stagingPath: partialPath,
      );
      expect(itemOf(manager, enqueued.id).stagingPath, partialPath);

      await manager.cancelDownload(enqueued.id);

      final DownloadItem cancelled = itemOf(manager, enqueued.id);
      expect(cancelled.status, DownloadStatus.cancelled);
      expect(cancelled.progress, 0.0);
      expect(cancelled.bytesReceived, 0);
      expect(cancelled.totalBytes, isNull);
      expect(cancelled.stagingPath, isNull);
      expect(cancelled.errorMessage, isNull);
      expect(File(partialPath).existsSync(), isFalse);
      expect(downloader.cancelledIds, contains(enqueued.id));

      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          enqueued.id,
        );
        return stored?.status == DownloadStatus.cancelled &&
            stored?.stagingPath == null;
      });
    });

    test('cancels a queued download without ever starting it', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        maxConcurrentDownloads: 1,
      );
      final DownloadItem active = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_one.mp3',
      );
      final DownloadItem queued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_two.mp3',
      );
      await waitUntil(() => downloader.startedIds.length == 1);

      await manager.cancelDownload(queued.id);
      expect(itemOf(manager, queued.id).status, DownloadStatus.cancelled);

      downloader.finish(active.id, completedResult('track_one.mp3'));
      await waitUntil(
        () => itemOf(manager, active.id).status == DownloadStatus.readyToSave,
      );

      expect(downloader.startedIds, <String>[active.id]);
    });

    test('is a no-op for non-downloading and unknown items', () async {
      final String readyPath = await createStagingFile(
        stagingDirectory,
        'ready.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_ready',
          suggestedFileName: 'ready.mp3',
          stagingPath: readyPath,
        ),
      );
      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      await manager.cancelDownload('dl_ready');
      await manager.cancelDownload('dl_missing');

      expect(itemOf(manager, 'dl_ready').status, DownloadStatus.readyToSave);
      expect(manager.items, hasLength(1));
    });
  });

  group('retryDownload', () {
    test('requeues failed and cancelled downloads and drops stale staging files', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final String stalePath = await createStagingFile(
        stagingDirectory,
        'stale_failed.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_failed',
          status: DownloadStatus.failed,
          stagingPath: stalePath,
          errorMessage: 'URL returned text/html instead of a direct audio file.',
          progress: 0.0,
          bytesReceived: 0,
          totalBytes: null,
          createdAt: DateTime.utc(2026, 5, 1, 12),
        ),
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_cancelled',
          status: DownloadStatus.cancelled,
          suggestedFileName: 'cancelled_take.mp3',
          progress: 0.0,
          bytesReceived: 0,
          totalBytes: null,
          createdAt: DateTime.utc(2026, 5, 1, 11),
        ),
      );
      await manager.initialize();

      await manager.retryDownload('dl_failed');
      final DownloadItem retried = itemOf(manager, 'dl_failed');
      expect(retried.status, DownloadStatus.downloading);
      expect(retried.errorMessage, isNull);
      expect(retried.stagingPath, isNull);
      expect(retried.progress, 0.0);
      expect(File(stalePath).existsSync(), isFalse);

      await manager.retryDownload('dl_cancelled');
      expect(itemOf(manager, 'dl_cancelled').status, DownloadStatus.downloading);

      await waitUntil(() => downloader.startedIds.length == 2);
      downloader.finish('dl_failed', completedResult('track.mp3'));
      await waitUntil(
        () => itemOf(manager, 'dl_failed').status == DownloadStatus.readyToSave,
      );
    });

    test('is a no-op for readyToSave, saved, and unknown items', () async {
      final String readyPath = await createStagingFile(
        stagingDirectory,
        'ready.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_ready',
          suggestedFileName: 'ready.mp3',
          stagingPath: readyPath,
        ),
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_saved',
          status: DownloadStatus.saved,
          suggestedFileName: 'saved.mp3',
          createdAt: DateTime.utc(2026, 5, 1, 11),
        ),
      );
      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      await manager.retryDownload('dl_ready');
      await manager.retryDownload('dl_saved');
      await manager.retryDownload('dl_missing');

      expect(itemOf(manager, 'dl_ready').status, DownloadStatus.readyToSave);
      expect(itemOf(manager, 'dl_saved').status, DownloadStatus.saved);
      expect(manager.items, hasLength(2));
    });
  });

  group('dismissDownload', () {
    test('aborts an active download and removes its row and staged bytes', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/active_dismiss.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      final String stagingPath = await createStagingFile(
        stagingDirectory,
        'active_dismiss.mp3',
        bytesLength: 300,
      );
      downloader.emitProgress(
        enqueued.id,
        progress: 0.3,
        bytesReceived: 300,
        totalBytes: 1000,
        suggestedFileName: 'active_dismiss.mp3',
        stagingPath: stagingPath,
      );
      expect(itemOf(manager, enqueued.id).stagingPath, stagingPath);

      await manager.dismissDownload(enqueued.id);

      expect(findDownloadItem(manager.items, enqueued.id), isNull);
      expect(File(stagingPath).existsSync(), isFalse);
      expect(downloader.cancelledIds, contains(enqueued.id));
      expect(await repository.getDownloadById(enqueued.id), isNull);
    });

    test('removes a queued download without starting it', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        maxConcurrentDownloads: 1,
      );
      final DownloadItem active = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_one.mp3',
      );
      final DownloadItem queued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_two.mp3',
      );
      await waitUntil(() => downloader.startedIds.length == 1);

      await manager.dismissDownload(queued.id);
      expect(findDownloadItem(manager.items, queued.id), isNull);
      expect(await repository.getDownloadById(queued.id), isNull);

      downloader.finish(active.id, completedResult('track_one.mp3'));
      await waitUntil(
        () => itemOf(manager, active.id).status == DownloadStatus.readyToSave,
      );

      expect(downloader.startedIds, <String>[active.id]);
    });

    test('deletes an orphaned staging file for a finished item', () async {
      final String orphanPath = await createStagingFile(
        stagingDirectory,
        'orphan_saved.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_saved_orphan',
          status: DownloadStatus.saved,
          stagingPath: orphanPath,
          suggestedFileName: 'orphan_saved.mp3',
        ),
      );
      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      await manager.dismissDownload('dl_saved_orphan');

      expect(findDownloadItem(manager.items, 'dl_saved_orphan'), isNull);
      expect(File(orphanPath).existsSync(), isFalse);
      expect(await repository.getDownloadById('dl_saved_orphan'), isNull);
    });
  });

  group('clearAll', () {
    test('cancels active downloads, deletes staging files, and clears history', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final RecordingDownloadNotificationService notification =
          RecordingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
        maxConcurrentDownloads: 1,
      );
      final DownloadItem active = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_one.mp3',
      );
      final DownloadItem queued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_two.mp3',
      );
      await waitUntil(() => downloader.isPending(active.id));

      final String stagingPath = await createStagingFile(
        stagingDirectory,
        'track_one.mp3',
        bytesLength: 128,
      );
      downloader.emitProgress(
        active.id,
        progress: 0.1,
        bytesReceived: 128,
        totalBytes: 1280,
        suggestedFileName: 'track_one.mp3',
        stagingPath: stagingPath,
      );
      await waitUntil(() => itemOf(manager, active.id).stagingPath != null);

      await manager.clearAll();

      expect(manager.items, isEmpty);
      expect(File(stagingPath).existsSync(), isFalse);
      expect(await repository.getAllDownloads(), isEmpty);
      expect(downloader.cancelledIds, contains(active.id));
      expect(downloader.startedIds, <String>[active.id]);
      expect(findDownloadItem(manager.items, queued.id), isNull);
      expect(notification.cancelCount, greaterThan(0));
    });
  });

  group('saveReviewedMetadata', () {
    test('transitions to saved, applies metadata, and persists', () async {
      final String stagingPath = await createStagingFile(
        stagingDirectory,
        'review_me.mp3',
        bytesLength: 2048,
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_review',
          stagingPath: stagingPath,
          suggestedFileName: 'review_me.mp3',
          title: 'Review Me',
          bytesReceived: 2048,
          totalBytes: 2048,
        ),
      );
      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      await manager.saveReviewedMetadata(
        id: 'dl_review',
        title: 'Harbor Lights (Live)',
        artist: 'Aria Solis',
        album: 'Winter Tapes',
        fileName: 'harbor_lights_live.mp3',
      );

      final DownloadItem saved = itemOf(manager, 'dl_review');
      expect(saved.status, DownloadStatus.saved);
      expect(saved.title, 'Harbor Lights (Live)');
      expect(saved.artist, 'Aria Solis');
      expect(saved.album, 'Winter Tapes');
      expect(saved.suggestedFileName, 'harbor_lights_live.mp3');
      expect(saved.progress, 1.0);
      expect(saved.bytesReceived, 2048);
      expect(saved.totalBytes, 2048);
      expect(saved.stagingPath, stagingPath);

      final DownloadItem stored = (await repository.getDownloadById(
        'dl_review',
      ))!;
      expect(stored.status, DownloadStatus.saved);
      expect(stored.title, 'Harbor Lights (Live)');
      expect(stored.artist, 'Aria Solis');
      expect(stored.album, 'Winter Tapes');
      expect(stored.suggestedFileName, 'harbor_lights_live.mp3');
    });

    test('falls back for empty metadata and ignores unknown ids', () async {
      final String stagingPath = await createStagingFile(
        stagingDirectory,
        'old_name.mp3',
        bytesLength: 1024,
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_review',
          stagingPath: stagingPath,
          suggestedFileName: 'old_name.mp3',
          title: 'Old Name',
        ),
      );
      final DirectAudioDownloadManager manager = createManager();
      await manager.initialize();

      await manager.saveReviewedMetadata(
        id: 'dl_review',
        title: '   ',
        artist: '',
        album: '  ',
        fileName: 'fresh_take.m4a',
      );

      final DownloadItem saved = itemOf(manager, 'dl_review');
      expect(saved.title, 'Fresh Take');
      expect(saved.artist, 'Unknown Artist');
      expect(saved.album, 'Unknown Album');
      expect(saved.suggestedFileName, 'fresh_take.m4a');

      await manager.saveReviewedMetadata(
        id: 'dl_unknown',
        title: 'Ghost',
        artist: 'Nobody',
        album: 'Nothing',
        fileName: 'ghost.mp3',
      );

      expect(manager.items, hasLength(1));
      expect(await repository.getDownloadById('dl_unknown'), isNull);
    });
  });

  group('deriveTitleFromFileName', () {
    test('replaces separators and capitalizes words', () {
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName(
          'midnight_drift-mix.mp3',
        ),
        'Midnight Drift Mix',
      );
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName(
          '01_glass-harbor.flac',
        ),
        '01 Glass Harbor',
      );
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName(
          '  spaced__out  .ogg',
        ),
        'Spaced Out',
      );
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName(
          'live_bootleg_set.wav',
        ),
        'Live Bootleg Set',
      );
    });

    test('keeps interior dots and handles missing extensions', () {
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName(
          '01.glass.harbor.flac',
        ),
        '01.glass.harbor',
      );
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName('download'),
        'Download',
      );
    });

    test('falls back to Untitled Track for empty or separator-only names', () {
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName(''),
        'Untitled Track',
      );
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName('   '),
        'Untitled Track',
      );
      expect(
        DirectAudioDownloadManager.deriveTitleFromFileName('___'),
        'Untitled Track',
      );
    });
  });

  group('itemsStream', () {
    test('emits unmodifiable snapshots and closes on dispose', () async {
      final DirectAudioDownloadManager manager = createManager(
        downloader: GatedAudioDownloader(),
      );
      final List<List<DownloadItem>> emissions = <List<DownloadItem>>[];
      final Completer<void> done = Completer<void>();
      manager.itemsStream.listen(emissions.add, onDone: done.complete);

      await manager.enqueueDownload('https://cdn.example.org/audio/streamed.mp3');
      await waitUntil(() => emissions.isNotEmpty);

      final DownloadItem item = manager.items.first;
      expect(
        () => manager.items.add(item),
        throwsUnsupportedError,
        reason: 'items must be an unmodifiable snapshot.',
      );
      expect(
        () => emissions.last.add(item),
        throwsUnsupportedError,
        reason: 'stream snapshots must be unmodifiable.',
      );
      expect(emissions.last, hasLength(1));

      await manager.dispose();
      await done.future.timeout(const Duration(seconds: 5));
    });
  });

  group('notification sync', () {
    test('shows a single active download with percent detail', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final RecordingDownloadNotificationService notification =
          RecordingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
      );
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/lake_side_drift.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      downloader.emitProgress(
        enqueued.id,
        progress: 0.25,
        bytesReceived: 250,
        totalBytes: 1000,
        suggestedFileName: 'lake_side_drift.mp3',
      );

      await waitUntil(
        () => notification.last?.progressPercent == 25,
        reason: 'the 25 percent notification',
      );

      final RecordedDownloadNotification shown = notification.last!;
      expect(shown.activeCount, 1);
      expect(shown.title, 'Downloading audio');
      expect(shown.detail, 'Lake Side Drift - 25%');
      expect(shown.progressPercent, 25);
    });

    test('summarizes multiple downloads and stays indeterminate without totals', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final RecordingDownloadNotificationService notification =
          RecordingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
      );
      final DownloadItem first = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_one.mp3',
      );
      final DownloadItem second = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_two.mp3',
      );

      await waitUntil(
        () => notification.last?.activeCount == 2,
        reason: 'the first aggregate notification',
      );

      final RecordedDownloadNotification indeterminate = notification.last!;
      expect(indeterminate.title, 'Downloading 2 tracks');
      expect(indeterminate.detail, 'Downloading in background');
      expect(indeterminate.progressPercent, isNull);

      await waitUntil(
        () => downloader.isPending(first.id) && downloader.isPending(second.id),
      );
      downloader.emitProgress(
        first.id,
        progress: 0.5,
        bytesReceived: 500,
        totalBytes: 1000,
        suggestedFileName: 'track_one.mp3',
      );
      downloader.emitProgress(
        second.id,
        progress: 0.5,
        bytesReceived: 500,
        totalBytes: 1000,
        suggestedFileName: 'track_two.mp3',
      );

      await waitUntil(
        () => notification.last?.progressPercent == 50,
        reason: 'the 50 percent aggregate notification',
      );

      final RecordedDownloadNotification aggregate = notification.last!;
      expect(aggregate.activeCount, 2);
      expect(aggregate.title, 'Downloading 2 tracks');
      expect(aggregate.detail, '50% overall');
    });

    test('cancels the notification when no download stays active', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final RecordingDownloadNotificationService notification =
          RecordingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
      );
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/track_one.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      downloader.finish(enqueued.id, completedResult('track_one.mp3'));
      await waitUntil(
        () => itemOf(manager, enqueued.id).status == DownloadStatus.readyToSave,
      );

      await waitUntil(() => notification.cancelCount > 0);
    });

    test('dispose cancels the active notification', () async {
      final RecordingDownloadNotificationService notification =
          RecordingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        notificationService: notification,
      );

      await manager.dispose();

      expect(notification.cancelCount, 1);
    });
  });

  group('unexpected downloader failures', () {
    test('maps a thrown downloader error to a failed row without escaping', () async {
      final ThrowingAudioDownloader downloader = ThrowingAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final List<Object> uncaughtErrors = <Object>[];

      late DownloadItem enqueued;

      await runZonedGuarded<Future<void>>(() async {
        enqueued = await manager.enqueueDownload(
          'https://cdn.example.org/audio/explodes.mp3',
        );
        await waitUntil(
          () =>
              findDownloadItem(manager.items, enqueued.id)?.status ==
              DownloadStatus.failed,
        );
        await pumpEventQueue();
      }, (Object error, StackTrace stackTrace) {
        uncaughtErrors.add(error);
      });

      expect(uncaughtErrors, isEmpty);
      expect(downloader.startedIds, <String>[enqueued.id]);

      final DownloadItem failed = itemOf(manager, enqueued.id);
      expect(
        failed.errorMessage,
        'Download failed unexpectedly. Tap Retry to try again.',
      );
      expect(failed.stagingPath, isNull);
      expect(failed.progress, 0.0);
      expect(failed.bytesReceived, 0);
      expect(stagingFilesIn(stagingDirectory), isEmpty);

      await manager.flushPendingWrites();
      final DownloadItem stored = (await repository.getDownloadById(
        enqueued.id,
      ))!;
      expect(stored.status, DownloadStatus.failed);
      expect(
        stored.errorMessage,
        'Download failed unexpectedly. Tap Retry to try again.',
      );
      expect(stored.stagingPath, isNull);
    });
  });

  group('notification failures', () {
    test('keeps the queue draining when the sync throws for a finished download', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final ThrowingDownloadNotificationService notification =
          ThrowingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
        maxConcurrentDownloads: 1,
      );
      final List<Object> uncaughtErrors = <Object>[];

      await runZonedGuarded<Future<void>>(() async {
        final DownloadItem first = await manager.enqueueDownload(
          'https://cdn.example.org/audio/first_guard.mp3',
        );
        final DownloadItem second = await manager.enqueueDownload(
          'https://cdn.example.org/audio/second_guard.mp3',
        );

        await waitUntil(() => downloader.isPending(first.id));
        expect(downloader.startedIds, <String>[first.id]);
        expect(
          downloader.isPending(second.id),
          isFalse,
          reason: 'the second download waits for a free concurrency slot',
        );

        downloader.finish(first.id, completedResult('first_guard.mp3'));
        await waitUntil(
          () => downloader.isPending(second.id),
          reason: 'the queue must keep draining after a failed sync',
        );

        downloader.finish(second.id, completedResult('second_guard.mp3'));
        await waitUntil(
          () => manager.items.every(
            (DownloadItem item) => item.status == DownloadStatus.readyToSave,
          ),
        );
        await pumpEventQueue();
      }, (Object error, StackTrace stackTrace) {
        uncaughtErrors.add(error);
      });

      expect(uncaughtErrors, isEmpty);
      expect(notification.showProgressCount, greaterThan(0));
      expect(downloader.startedIds, hasLength(2));
      expect(
        manager.items.map((DownloadItem item) => item.status).toSet(),
        <DownloadStatus>{DownloadStatus.readyToSave},
      );
      expect(
        manager.items.map((DownloadItem item) => item.suggestedFileName),
        <String>['second_guard.mp3', 'first_guard.mp3'],
      );
    });

    test('contains a throwing sync during enqueue', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final ThrowingDownloadNotificationService notification =
          ThrowingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
      );
      final List<Object> uncaughtErrors = <Object>[];

      late DownloadItem enqueued;

      await runZonedGuarded<Future<void>>(() async {
        enqueued = await manager.enqueueDownload(
          'https://cdn.example.org/audio/enqueue_guard.mp3',
        );
        await pumpEventQueue();
      }, (Object error, StackTrace stackTrace) {
        uncaughtErrors.add(error);
      });

      expect(uncaughtErrors, isEmpty);
      expect(enqueued.status, DownloadStatus.downloading);
      await waitUntil(() => notification.showProgressCount > 0);
      expect(notification.showProgressCount, greaterThan(0));
      expect(itemOf(manager, enqueued.id).status, DownloadStatus.downloading);
      await waitUntil(() => downloader.isPending(enqueued.id));
    });
  });

  group('constructor contract', () {
    test('rejects a non-positive maxConcurrentDownloads before any repository access', () {
      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);

      for (final int invalidConcurrency in <int>[0, -1]) {
        expect(
          () => DirectAudioDownloadManager(
            downloadRepository: failingRepository,
            stagingStore: stagingStore,
            downloader: GatedAudioDownloader(),
            maxConcurrentDownloads: invalidConcurrency,
          ),
          throwsArgumentError,
          reason: 'maxConcurrentDownloads $invalidConcurrency must be rejected',
        );
      }

      expect(
        failingRepository.invocations,
        isEmpty,
        reason: 'a rejected constructor must not touch the repository',
      );
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });
  });

  group('enqueueDownload validation', () {
    test('rejects invalid URLs before touching state or starting a transfer', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );

      for (final String invalidUrl in <String>[
        '',
        '   ',
        'not a url',
        'cdn.example.org/song.mp3',
        'ftp://cdn.example.org/song.mp3',
        'https://www.example.org/watch.html',
        'https://cdn.example.org/audio/clip.m3u8',
      ]) {
        await expectLater(
          manager.enqueueDownload(invalidUrl),
          throwsArgumentError,
          reason: invalidUrl,
        );
      }

      expect(manager.items, isEmpty);
      expect(downloader.startedIds, isEmpty);
      expect(await repository.getAllDownloads(), isEmpty);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('accepts an extensionless direct URL and starts the transfer', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );

      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/stream/1234',
      );

      await waitUntil(() => downloader.isPending(item.id));
      expect(item.status, DownloadStatus.downloading);
      expect(downloader.startedIds, <String>[item.id]);
      expect(await repository.getDownloadById(item.id), isNotNull);
    });
  });

  group('persistence failures', () {
    test('marks the row failed and starts no transfer when the enqueue write fails', () async {
      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
      failingRepository.failNext(DownloadRepositoryOperation.upsertDownload);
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

      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/enqueue_write_failure.mp3',
      );

      expect(item.status, DownloadStatus.failed);
      expect(
        item.errorMessage,
        'Could not save download state. Tap Retry to try again.',
      );
      expect(itemOf(manager, item.id).status, DownloadStatus.failed);
      expect(downloader.startedIds, isEmpty);

      await waitUntil(() => failures.isNotEmpty);
      expect(failures, hasLength(1));
      expect(failures.single.operation, 'enqueue_download');
      expect(
        failures.single.message,
        'Could not save download state. Tap Retry to try again.',
      );
    });

    test('reverts a completed download to failed and deletes the staged file', () async {
      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
      failingRepository.failNext(
        DownloadRepositoryOperation.upsertDownload,
        itemMatches: (DownloadItem item) =>
            item.status == DownloadStatus.readyToSave,
      );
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

      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/complete_write_failure.mp3',
      );
      await waitUntil(() => downloader.isPending(item.id));

      final String stagedPath = await createStagingFile(
        stagingDirectory,
        'complete_write_failure.mp3',
        bytesLength: 256,
      );
      downloader.finish(
        item.id,
        completedResult(
          'complete_write_failure.mp3',
          bytesLength: 256,
          stagingPath: stagedPath,
        ),
      );

      await waitUntil(
        () => itemOf(manager, item.id).status == DownloadStatus.failed,
      );

      final DownloadItem failed = itemOf(manager, item.id);
      expect(
        failed.errorMessage,
        'Could not save completed download. Tap Retry to try again.',
      );
      expect(failed.stagingPath, isNull);
      expect(File(stagedPath).existsSync(), isFalse);

      await waitUntil(() => failures.isNotEmpty);
      expect(failures, hasLength(1));
      expect(failures.single.operation, 'complete_download');
    });

    test('advances in-memory progress silently when the progress write fails', () async {
      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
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

      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/progress_write_failure.mp3',
      );
      await waitUntil(() => downloader.isPending(item.id));

      failingRepository.failNext(DownloadRepositoryOperation.updateProgress);
      downloader.emitProgress(
        item.id,
        progress: 0.5,
        bytesReceived: 500,
        totalBytes: 1000,
        suggestedFileName: 'progress_write_failure.mp3',
      );

      await waitUntil(
        () =>
            failingRepository.invocationsOf(
              DownloadRepositoryOperation.updateProgress,
            ) ==
            1,
      );
      await waitUntil(() => itemOf(manager, item.id).progress == 0.5);

      expect(itemOf(manager, item.id).bytesReceived, 500);
      expect(itemOf(manager, item.id).totalBytes, 1000);
      expect(
        failures,
        isEmpty,
        reason: 'progress write failures stay silent by design',
      );

      await manager.flushPendingWrites();

      final DownloadItem stored = (await repository.getDownloadById(
        item.id,
      ))!;
      expect(stored.status, DownloadStatus.downloading);
      expect(
        stored.progress,
        0.0,
        reason: 'the failed progress write must not change persisted bytes',
      );
      expect(stored.bytesReceived, 0);
      expect(stored.totalBytes, isNull);
      expect(failures, isEmpty);
    });

    test('renames the row in memory when the metadata write fails silently', () async {
      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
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

      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/original_name.mp3',
      );
      await waitUntil(() => downloader.isPending(item.id));
      expect(itemOf(manager, item.id).suggestedFileName, 'original_name.mp3');
      expect(itemOf(manager, item.id).title, 'Original Name');

      failingRepository.failNext(
        DownloadRepositoryOperation.upsertDownload,
        itemMatches: (DownloadItem candidate) =>
            candidate.status == DownloadStatus.downloading &&
            candidate.suggestedFileName == 'renamed_track.mp3',
      );
      downloader.emitProgress(
        item.id,
        progress: 0.4,
        bytesReceived: 400,
        totalBytes: 1000,
        suggestedFileName: 'renamed_track.mp3',
      );

      expect(
        itemOf(manager, item.id).suggestedFileName,
        'renamed_track.mp3',
        reason: 'the reported filename wins over the URL-derived one',
      );
      expect(itemOf(manager, item.id).title, 'Renamed Track');
      expect(itemOf(manager, item.id).progress, 0.4);

      await waitUntil(
        () =>
            failingRepository.invocationsOf(
              DownloadRepositoryOperation.upsertDownload,
            ) ==
            2,
        reason: 'the metadata upsert that follows the enqueue write',
      );
      expect(
        failures,
        isEmpty,
        reason: 'metadata write failures stay silent by design',
      );

      await manager.flushPendingWrites();

      final DownloadItem stored = (await repository.getDownloadById(
        item.id,
      ))!;
      expect(
        stored.suggestedFileName,
        'original_name.mp3',
        reason: 'the failed metadata write must not change the persisted row',
      );
      expect(stored.title, 'Original Name');
      expect(stored.status, DownloadStatus.downloading);
      expect(failures, isEmpty);
    });

    test('keeps in-memory transitions when cancel, retry, dismiss, save, and clear writes fail', () async {
      final String readyPath = await createStagingFile(
        stagingDirectory,
        'save_write_failure.mp3',
      );
      await repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_save_write_failure',
          suggestedFileName: 'save_write_failure.mp3',
          stagingPath: readyPath,
        ),
      );

      final FailingDownloadRepository failingRepository =
          FailingDownloadRepository(database);
      final GatedAudioDownloader downloader = GatedAudioDownloader(
        // Keep the first attempt pending so the only cancel write is the one
        // issued by cancelDownload itself.
        completeOnCancel: false,
      );
      final DirectAudioDownloadManager manager = createManager(
        downloadRepository: failingRepository,
        downloader: downloader,
      );
      final List<PersistenceFailure> failures = <PersistenceFailure>[];
      final StreamSubscription<PersistenceFailure> subscription = manager
          .failureStream
          .listen(failures.add);
      addTearDown(subscription.cancel);

      final List<Object> uncaughtErrors = <Object>[];
      DownloadStatus? statusAfterCancel;
      DownloadStatus? statusAfterRetry;
      String? messageAfterRetry;
      bool removedAfterDismiss = false;
      DownloadStatus? statusAfterSave;
      bool clearedAfterClearAll = false;

      await runZonedGuarded<Future<void>>(() async {
        final DownloadItem active = await manager.enqueueDownload(
          'https://cdn.example.org/audio/cancel_write_failure.mp3',
        );
        await waitUntil(() => downloader.isPending(active.id));

        failingRepository.failNext(
          DownloadRepositoryOperation.upsertDownload,
          itemMatches: (DownloadItem item) =>
              item.status == DownloadStatus.cancelled,
        );
        await manager.cancelDownload(active.id);
        statusAfterCancel = itemOf(manager, active.id).status;

        failingRepository.failNext(
          DownloadRepositoryOperation.upsertDownload,
          itemMatches: (DownloadItem item) =>
              item.status == DownloadStatus.downloading,
        );
        await manager.retryDownload(active.id);
        statusAfterRetry = itemOf(manager, active.id).status;
        messageAfterRetry = itemOf(manager, active.id).errorMessage;

        failingRepository.failNext(
          DownloadRepositoryOperation.deleteDownload,
        );
        await manager.dismissDownload(active.id);
        removedAfterDismiss =
            findDownloadItem(manager.items, active.id) == null;

        failingRepository.failNext(
          DownloadRepositoryOperation.upsertDownload,
          itemMatches: (DownloadItem item) =>
              item.status == DownloadStatus.saved,
        );
        await manager.saveReviewedMetadata(
          id: 'dl_save_write_failure',
          title: 'Save Failure',
          artist: '',
          album: '',
          fileName: 'save_write_failure.mp3',
        );
        statusAfterSave = itemOf(manager, 'dl_save_write_failure').status;

        failingRepository.failNext(
          DownloadRepositoryOperation.clearAllDownloads,
        );
        await manager.clearAll();
        clearedAfterClearAll = manager.items.isEmpty;

        // Release the stale attempt now that the manager no longer tracks it.
        downloader.finishAttempt(
          active.id,
          0,
          const HttpAudioDownloadResult.cancelled(),
        );
      }, (Object error, StackTrace stackTrace) {
        uncaughtErrors.add(error);
      });

      expect(uncaughtErrors, isEmpty);
      expect(statusAfterCancel, DownloadStatus.cancelled);
      expect(statusAfterRetry, DownloadStatus.failed);
      expect(
        messageAfterRetry,
        'Could not restart download. Tap Retry to try again.',
      );
      expect(removedAfterDismiss, isTrue);
      expect(statusAfterSave, DownloadStatus.saved);
      expect(clearedAfterClearAll, isTrue);

      await waitUntil(() => failures.length >= 5);
      expect(
        failures.map((PersistenceFailure failure) => failure.message).toList(),
        <String>[
          'Could not save cancelled download state.',
          'Could not restart download. Tap Retry to try again.',
          'Could not remove download from history.',
          'Could not save track metadata.',
          'Could not clear download history.',
        ],
      );
      expect(
        failures.map((PersistenceFailure failure) => failure.operation)
            .toList(),
        <String>[
          'cancel_download',
          'retry_download',
          'dismiss_download',
          'save_download_metadata',
          'clear_downloads',
        ],
      );
    });
  });

  group('cancel and retry races', () {
    test('recovers when cancel and retry are issued in the same turn', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/race_track.mp3',
      );
      await waitUntil(() => downloader.isPending(item.id));

      final Future<void> cancelFuture = manager.cancelDownload(item.id);
      final Future<void> retryFuture = manager.retryDownload(item.id);
      await Future.wait<void>(<Future<void>>[cancelFuture, retryFuture]);

      await waitUntil(
        () => downloader.startedIds.length == 2,
        reason: 'the retried transfer to start for the same download id',
      );
      expect(downloader.startedIds, <String>[item.id, item.id]);
      expect(itemOf(manager, item.id).status, DownloadStatus.downloading);
      expect(itemOf(manager, item.id).progress, 0.0);
      expect(downloader.isPending(item.id), isTrue);

      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          item.id,
        );
        return stored?.status == DownloadStatus.downloading;
      });

      downloader.finish(item.id, completedResult('race_track.mp3'));
      await waitUntil(
        () => itemOf(manager, item.id).status == DownloadStatus.readyToSave,
      );

      final DownloadItem afterRace = await manager.enqueueDownload(
        'https://cdn.example.org/audio/after_race.mp3',
      );
      await waitUntil(
        () => downloader.isPending(afterRace.id),
        reason: 'the pending queue to keep draining after the race',
      );
      downloader.finish(afterRace.id, completedResult('after_race.mp3'));
      await waitUntil(
        () => itemOf(manager, afterRace.id).status == DownloadStatus.readyToSave,
      );
    });

    test('keeps a same-turn retry a no-op and a later retry working', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/reverse_race.mp3',
      );
      await waitUntil(() => downloader.isPending(item.id));

      final Future<void> retryFuture = manager.retryDownload(item.id);
      final Future<void> cancelFuture = manager.cancelDownload(item.id);
      await Future.wait<void>(<Future<void>>[retryFuture, cancelFuture]);

      await waitUntil(
        () => itemOf(manager, item.id).status == DownloadStatus.cancelled,
      );
      expect(downloader.startedIds, <String>[item.id]);

      await manager.retryDownload(item.id);
      await waitUntil(() => downloader.startedIds.length == 2);
      expect(itemOf(manager, item.id).status, DownloadStatus.downloading);

      downloader.finish(item.id, completedResult('reverse_race.mp3'));
      await waitUntil(
        () => itemOf(manager, item.id).status == DownloadStatus.readyToSave,
      );
    });

    test('ignores a stale attempt result that arrives after a retry', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader(
        completeOnCancel: false,
      );
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
      );
      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/stale_attempt.mp3',
      );
      await waitUntil(() => downloader.isAttemptPending(item.id, 0));

      await manager.cancelDownload(item.id);
      await manager.retryDownload(item.id);

      expect(itemOf(manager, item.id).status, DownloadStatus.downloading);
      expect(downloader.startedIds, <String>[item.id]);

      final String stalePath = await createStagingFile(
        stagingDirectory,
        'stale_attempt_partial.mp3',
        bytesLength: 64,
      );
      downloader.finishAttempt(
        item.id,
        0,
        HttpAudioDownloadResult.completed(
          stagingPath: stalePath,
          suggestedFileName: 'stale_attempt.mp3',
          bytesReceived: 64,
          totalBytes: 64,
        ),
      );

      await waitUntil(
        () => downloader.startedIds.length == 2,
        reason: 'the retried attempt to start after the stale one bails out',
      );
      expect(File(stalePath).existsSync(), isFalse);
      expect(itemOf(manager, item.id).status, DownloadStatus.downloading);
      expect(itemOf(manager, item.id).progress, 0.0);

      downloader.finish(
        item.id,
        completedResult('fresh_attempt.mp3', bytesLength: 512),
      );
      await waitUntil(
        () => itemOf(manager, item.id).status == DownloadStatus.readyToSave,
      );
      expect(itemOf(manager, item.id).suggestedFileName, 'fresh_attempt.mp3');
    });
  });

  group('flushPendingWrites', () {
    test('waits for a gated progress write before completing', () async {
      final GatedDownloadRepository gatedRepository = GatedDownloadRepository(
        database,
      );
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final DirectAudioDownloadManager manager = createManager(
        downloadRepository: gatedRepository,
        downloader: downloader,
      );
      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/gated_write.mp3',
      );
      await waitUntil(() => downloader.isPending(item.id));

      final Completer<void> gate = gatedRepository.gateProgressWrites();
      addTearDown(() {
        if (!gate.isCompleted) {
          gate.complete();
        }
      });

      downloader.emitProgress(
        item.id,
        progress: 0.5,
        bytesReceived: 500,
        totalBytes: 1000,
        suggestedFileName: 'gated_write.mp3',
      );
      await waitUntil(() => gatedRepository.progressWriteCount == 1);

      bool flushed = false;
      final Future<void> flush = manager.flushPendingWrites();
      unawaited(flush.whenComplete(() => flushed = true));

      // One event-loop turn is enough for the flush loop to park on the gated
      // write; no wall-clock sleep is needed to prove it cannot complete.
      await Future<void>.value();
      expect(
        gatedRepository.progressWriteCount,
        1,
        reason: 'only the gated progress write was attempted',
      );
      expect(
        flushed,
        isFalse,
        reason: 'flushPendingWrites must wait for the gated SQLite write',
      );

      gatedRepository.releaseProgressWrites();
      await flush;
      expect(flushed, isTrue);

      final DownloadItem stored = (await repository.getDownloadById(item.id))!;
      expect(stored.progress, 0.5);
      expect(stored.bytesReceived, 500);
      expect(stored.totalBytes, 1000);
    });
  });

  group('notification throttling', () {
    test('throttles rapid progress syncs but always syncs state changes', () async {
      final GatedAudioDownloader downloader = GatedAudioDownloader();
      final RecordingDownloadNotificationService notification =
          RecordingDownloadNotificationService();
      final DirectAudioDownloadManager manager = createManager(
        downloader: downloader,
        notificationService: notification,
        notificationThrottleInterval: const Duration(minutes: 1),
      );

      final DownloadItem item = await manager.enqueueDownload(
        'https://cdn.example.org/audio/throttled_drift.mp3',
      );
      expect(
        notification.shown,
        hasLength(1),
        reason: 'the enqueue sync bypasses throttling',
      );

      await waitUntil(() => downloader.isPending(item.id));

      for (int tick = 1; tick <= 5; tick++) {
        downloader.emitProgress(
          item.id,
          progress: tick / 100,
          bytesReceived: tick * 10,
          suggestedFileName: 'throttled_drift.mp3',
        );
      }

      expect(
        notification.shown,
        hasLength(1),
        reason: 'indeterminate progress inside the throttle window is skipped',
      );

      downloader.emitProgress(
        item.id,
        progress: 0.1,
        bytesReceived: 100,
        totalBytes: 1000,
        suggestedFileName: 'throttled_drift.mp3',
      );

      expect(
        notification.shown,
        hasLength(2),
        reason: 'the first determinate update bypasses throttling',
      );
      expect(notification.last!.progressPercent, 10);

      for (int tick = 2; tick <= 6; tick++) {
        downloader.emitProgress(
          item.id,
          progress: tick / 10,
          bytesReceived: tick * 100,
          totalBytes: 1000,
          suggestedFileName: 'throttled_drift.mp3',
        );
      }

      expect(
        notification.shown,
        hasLength(2),
        reason: 'further progress inside the throttle window is skipped',
      );

      downloader.finish(item.id, completedResult('throttled_drift.mp3'));
      await waitUntil(
        () => itemOf(manager, item.id).status == DownloadStatus.readyToSave,
      );
      await waitUntil(
        () => notification.cancelCount == 1,
        reason: 'the terminal transition to cancel the notification',
      );

      await manager.enqueueDownload(
        'https://cdn.example.org/audio/second_sync.mp3',
      );
      expect(
        notification.shown,
        hasLength(3),
        reason: 'enqueue syncs immediately even inside the throttle window',
      );

      await manager.clearAll();
      expect(notification.cancelCount, greaterThanOrEqualTo(2));

      expect(notification.shown.last.activeCount, 1);
    });
  });
}
