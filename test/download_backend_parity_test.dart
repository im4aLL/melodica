import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/platform/downloads/download_notification_service.dart';
import 'package:melodica/features/downloads/direct_audio_download_manager.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:melodica/features/downloads/downloads_controller.dart';
import 'package:melodica/features/downloads/http_audio_downloader.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/downloads_test_support.dart';
import 'support/gated_audio_downloader.dart';

/// Asserts that [live] and [simulated] project identical user-visible state.
///
/// Both backends must derive cancelled, retried, and saved rows from the same
/// shared transitions, so every field a Download row renders has to match.
void _expectSameProjection(DownloadItem live, DownloadItem simulated) {
  expect(simulated.id, live.id, reason: 'id');
  expect(simulated.url, live.url, reason: 'url');
  expect(simulated.status, live.status, reason: 'status');
  expect(simulated.stagingPath, live.stagingPath, reason: 'stagingPath');
  expect(
    simulated.suggestedFileName,
    live.suggestedFileName,
    reason: 'suggestedFileName',
  );
  expect(simulated.title, live.title, reason: 'title');
  expect(simulated.artist, live.artist, reason: 'artist');
  expect(simulated.albumArtist, live.albumArtist, reason: 'albumArtist');
  expect(simulated.album, live.album, reason: 'album');
  expect(simulated.progress, live.progress, reason: 'progress');
  expect(simulated.bytesReceived, live.bytesReceived, reason: 'bytesReceived');
  expect(simulated.totalBytes, live.totalBytes, reason: 'totalBytes');
  expect(simulated.errorMessage, live.errorMessage, reason: 'errorMessage');
  expect(simulated.createdAt, live.createdAt, reason: 'createdAt');
}

void main() {
  late Directory stagingDirectory;
  late MelodicaDatabase database;
  late DownloadRepository repository;
  late DownloadStagingStore stagingStore;
  late GatedAudioDownloader downloader;
  late DirectAudioDownloadManager manager;
  late DownloadsController liveController;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    stagingDirectory = await Directory.systemTemp.createTemp(
      'melodica_download_parity_',
    );
    database = MelodicaDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.open();
    repository = DownloadRepository(database);
    stagingStore = createStagingStore(stagingDirectory);
    downloader = GatedAudioDownloader();
    manager = DirectAudioDownloadManager(
      downloadRepository: repository,
      stagingStore: stagingStore,
      downloader: downloader,
      notificationService: const NoopDownloadNotificationService(),
    );
    liveController = DownloadsController.live(downloadManager: manager);
    await liveController.initialize();
  });

  tearDown(() async {
    liveController.dispose();
    await manager.dispose();
    await manager.flushPendingWrites();
    await database.close();

    if (stagingDirectory.existsSync()) {
      await stagingDirectory.delete(recursive: true);
    }
  });

  /// Seeds a simulated controller with a single [snapshot] row.
  ///
  /// [simulationTickDuration] defaults to the controller default and can be
  /// stretched so a test can assert the immediate post-action row before any
  /// simulated progress tick lands.
  DownloadsController seedSimulated(
    DownloadItem snapshot, {
    Duration simulationTickDuration = const Duration(milliseconds: 350),
  }) {
    final DownloadsController controller = DownloadsController(
      initialItems: <DownloadItem>[snapshot],
      simulationTickDuration: simulationTickDuration,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  group('cancel parity', () {
    test('projects identical cancelled rows from both backends', () async {
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/parity_cancel.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      final String partialPath = await createStagingFile(
        stagingDirectory,
        'parity_cancel.mp3',
        bytesLength: 512,
      );
      downloader.emitProgress(
        enqueued.id,
        progress: 0.42,
        bytesReceived: 512,
        totalBytes: 2048,
        suggestedFileName: 'parity_cancel.mp3',
        stagingPath: partialPath,
      );
      await waitUntil(() {
        final DownloadItem? item = findDownloadItem(
          manager.items,
          enqueued.id,
        );
        return item?.stagingPath == partialPath && item?.progress == 0.42;
      });

      final DownloadItem liveSnapshot = findDownloadItem(
        manager.items,
        enqueued.id,
      )!;
      expect(
        liveSnapshot.status,
        DownloadStatus.downloading,
        reason: 'the snapshot must carry stale in-flight state to cancel',
      );
      expect(liveSnapshot.progress, 0.42);
      expect(liveSnapshot.bytesReceived, 512);
      expect(liveSnapshot.totalBytes, 2048);
      expect(liveSnapshot.stagingPath, partialPath);

      final DownloadItem staleErrorSnapshot = liveSnapshot.copyWith(
        errorMessage: 'Previous attempt failed while downloading.',
      );
      expect(
        staleErrorSnapshot.errorMessage,
        isNotNull,
        reason: 'the seed must carry a stale error so cancellation has '
            'something to clear',
      );

      final DownloadsController simulatedController = seedSimulated(
        staleErrorSnapshot,
      );

      liveController.cancelDownload(liveSnapshot.id);
      simulatedController.cancelDownload(liveSnapshot.id);

      await waitUntil(
        () =>
            findDownloadItem(liveController.items, liveSnapshot.id)?.status ==
            DownloadStatus.cancelled,
      );

      DownloadItem? storedCancelled;

      await waitUntil(() async {
        storedCancelled = await repository.getDownloadById(liveSnapshot.id);
        return storedCancelled?.status == DownloadStatus.cancelled &&
            storedCancelled?.stagingPath == null;
      });

      final DownloadItem liveCancelled = findDownloadItem(
        liveController.items,
        liveSnapshot.id,
      )!;
      final DownloadItem simulatedCancelled = simulatedController.items.single;

      _expectSameProjection(liveCancelled, simulatedCancelled);

      for (final DownloadItem cancelled in <DownloadItem>[
        liveCancelled,
        simulatedCancelled,
      ]) {
        expect(cancelled.status, DownloadStatus.cancelled);
        expect(cancelled.progress, 0.0);
        expect(cancelled.bytesReceived, 0);
        expect(cancelled.totalBytes, isNull);
        expect(cancelled.stagingPath, isNull);
        expect(cancelled.errorMessage, isNull);
      }

      expect(
        File(partialPath).existsSync(),
        isFalse,
        reason: 'the live backend still deletes the partial staging file',
      );

      final DownloadItem stored = storedCancelled!;
      expect(stored.status, DownloadStatus.cancelled);
      expect(stored.progress, 0.0);
      expect(stored.bytesReceived, 0);
      expect(stored.totalBytes, isNull);
      expect(stored.stagingPath, isNull);
    });
  });

  group('retry parity', () {
    test('projects identical retried rows from both backends', () async {
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/parity_retry.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      downloader.finish(
        enqueued.id,
        const HttpAudioDownloadResult.failed(
          'Previous attempt failed while downloading.',
        ),
      );
      await waitUntil(() {
        final DownloadItem? item = findDownloadItem(manager.items, enqueued.id);
        return item?.status == DownloadStatus.failed &&
            item?.errorMessage != null;
      });
      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          enqueued.id,
        );
        return stored?.status == DownloadStatus.failed &&
            stored?.errorMessage != null;
      });

      final DownloadItem liveFailed = findDownloadItem(
        manager.items,
        enqueued.id,
      )!;
      expect(
        liveFailed.errorMessage,
        'Previous attempt failed while downloading.',
        reason: 'the live row must carry the failure message a retry clears',
      );

      final DownloadsController simulatedController = seedSimulated(
        liveFailed,
        simulationTickDuration: const Duration(minutes: 1),
      );

      liveController.retryDownload(liveFailed.id);
      simulatedController.retryDownload(liveFailed.id);

      await waitUntil(
        () {
          final DownloadItem? item = findDownloadItem(
            liveController.items,
            liveFailed.id,
          );
          return item?.status == DownloadStatus.downloading &&
              downloader.isAttemptPending(liveFailed.id, 1);
        },
        reason: 'the retried live transfer must start a second attempt',
      );

      final DownloadItem liveRetried = findDownloadItem(
        liveController.items,
        liveFailed.id,
      )!;
      final DownloadItem simulatedRetried = simulatedController.items.single;

      _expectSameProjection(liveRetried, simulatedRetried);

      for (final DownloadItem retried in <DownloadItem>[
        liveRetried,
        simulatedRetried,
      ]) {
        expect(retried.status, DownloadStatus.downloading);
        expect(retried.progress, 0.0);
        expect(retried.bytesReceived, 0);
        expect(retried.totalBytes, isNull);
        expect(retried.stagingPath, isNull);
        expect(retried.errorMessage, isNull);
      }

      final DownloadItem storedRetried = (await repository.getDownloadById(
        liveFailed.id,
      ))!;
      expect(storedRetried.status, DownloadStatus.downloading);
      expect(storedRetried.progress, 0.0);
      expect(storedRetried.bytesReceived, 0);
      expect(storedRetried.totalBytes, isNull);
      expect(storedRetried.stagingPath, isNull);
      expect(storedRetried.errorMessage, isNull);

      downloader.finishAttempt(
        liveFailed.id,
        1,
        const HttpAudioDownloadResult.cancelled(),
      );
      await waitUntil(
        () =>
            findDownloadItem(liveController.items, liveFailed.id)?.status ==
            DownloadStatus.cancelled,
        reason: 'the resolved second attempt must finish before teardown',
      );
    });
  });

  group('save metadata parity', () {
    test('projects identical saved rows from both backends', () async {
      final DownloadItem enqueued = await manager.enqueueDownload(
        'https://cdn.example.org/audio/master_take.mp3',
      );
      await waitUntil(() => downloader.isPending(enqueued.id));

      final String stagedPath = await createStagingFile(
        stagingDirectory,
        'master_take.mp3',
        bytesLength: 4096,
      );
      downloader.finish(
        enqueued.id,
        HttpAudioDownloadResult.completed(
          stagingPath: stagedPath,
          suggestedFileName: 'master_take.mp3',
          bytesReceived: 4096,
          totalBytes: 4096,
        ),
      );
      await waitUntil(
        () =>
            findDownloadItem(manager.items, enqueued.id)?.status ==
            DownloadStatus.readyToSave,
      );
      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          enqueued.id,
        );
        return stored?.status == DownloadStatus.readyToSave;
      });

      final DownloadItem liveSnapshot = findDownloadItem(
        manager.items,
        enqueued.id,
      )!;
      expect(liveSnapshot.stagingPath, stagedPath);
      expect(liveSnapshot.status, DownloadStatus.readyToSave);

      final DownloadsController simulatedController = seedSimulated(
        liveSnapshot,
      );

      liveController.saveReviewedMetadata(
        id: liveSnapshot.id,
        title: '   ',
        artist: '',
        album: '  ',
        fileName: 'renamed_master.mp3',
      );
      simulatedController.saveReviewedMetadata(
        id: liveSnapshot.id,
        title: '   ',
        artist: '',
        album: '  ',
        fileName: 'renamed_master.mp3',
      );

      await waitUntil(
        () =>
            findDownloadItem(liveController.items, liveSnapshot.id)?.status ==
            DownloadStatus.saved,
      );
      await waitUntil(() async {
        final DownloadItem? stored = await repository.getDownloadById(
          liveSnapshot.id,
        );
        return stored?.status == DownloadStatus.saved;
      });

      final DownloadItem liveSaved = findDownloadItem(
        liveController.items,
        liveSnapshot.id,
      )!;
      final DownloadItem simulatedSaved = simulatedController.items.single;

      _expectSameProjection(liveSaved, simulatedSaved);

      for (final DownloadItem saved in <DownloadItem>[
        liveSaved,
        simulatedSaved,
      ]) {
        expect(saved.status, DownloadStatus.saved);
        expect(saved.title, 'Renamed Master');
        expect(saved.artist, 'Unknown Artist');
        expect(saved.album, 'Unknown Album');
        expect(saved.suggestedFileName, 'renamed_master.mp3');
        expect(saved.progress, 1.0);
        expect(saved.bytesReceived, 4096);
        expect(saved.bytesReceived, saved.totalBytes);
        expect(saved.errorMessage, isNull);
      }

      final DownloadItem stored = (await repository.getDownloadById(
        liveSnapshot.id,
      ))!;
      expect(stored.status, DownloadStatus.saved);
      expect(stored.title, 'Renamed Master');
      expect(stored.suggestedFileName, 'renamed_master.mp3');
    });
  });
}
