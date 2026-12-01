import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_bottom_nav_bar.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/database/download_repository.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/platform/downloads/download_notification_service.dart';
import 'package:melodica/features/downloads/direct_audio_download_manager.dart';
import 'package:melodica/features/downloads/download_staging_store.dart';
import 'package:melodica/features/downloads/downloads_controller.dart';
import 'package:melodica/features/downloads/downloads_tab_screen.dart';
import 'package:melodica/features/downloads/http_audio_downloader.dart';
import 'package:melodica/features/downloads/widgets/download_url_input.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/download_test_fixtures.dart';
import 'support/downloads_test_support.dart';
import 'support/failing_download_repository.dart';
import 'support/gated_audio_downloader.dart';
import 'support/recording_download_notification_service.dart';

/// Builds the [AudioDownloader] used by a live downloads harness.
typedef LiveDownloaderFactory =
    AudioDownloader Function(DownloadStagingStore stagingStore);

/// Builds the [DownloadRepository] backing a live downloads harness.
typedef LiveDownloadRepositoryFactory =
    DownloadRepository Function(MelodicaDatabase database);

/// Live download stack backed by in-memory SQLite, a temp staging directory,
/// and a gated downloader so transfers stay under test control.
class _LiveDownloadsHarness {
  _LiveDownloadsHarness._({
    required this.tempDir,
    required this.database,
    required this.repository,
    required this.stagingStore,
    required this.gatedDownloader,
    required this.manager,
    required this.controller,
  });

  final Directory tempDir;
  final MelodicaDatabase database;
  final DownloadRepository repository;
  final DownloadStagingStore stagingStore;
  final GatedAudioDownloader gatedDownloader;
  final DirectAudioDownloadManager manager;
  final DownloadsController controller;

  bool _isDisposed = false;

  /// Builds an uninitialized harness so tests control hydration timing.
  ///
  /// When [downloaderFactory] is supplied, the manager uses that downloader
  /// instead of [gatedDownloader], which lets a test drive real HTTP transfers.
  /// When [repositoryFactory] is supplied, it backs the manager instead of a
  /// plain [DownloadRepository], which lets a test inject persistence failures.
  /// When [notificationService] is supplied, the manager reports background
  /// download notifications to it, which lets a test observe lifecycle syncs.
  static Future<_LiveDownloadsHarness> create({
    LiveDownloaderFactory? downloaderFactory,
    LiveDownloadRepositoryFactory? repositoryFactory,
    DownloadNotificationService? notificationService,
  }) async {
    final Directory tempDir = await Directory.systemTemp.createTemp(
      'melodica_live_downloads_',
    );
    final MelodicaDatabase database = MelodicaDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.open();

    final DownloadRepository repository =
        repositoryFactory?.call(database) ?? DownloadRepository(database);
    final DownloadStagingStore stagingStore = createStagingStore(tempDir);
    final GatedAudioDownloader gatedDownloader = GatedAudioDownloader();
    final DirectAudioDownloadManager manager = DirectAudioDownloadManager(
      downloadRepository: repository,
      stagingStore: stagingStore,
      downloader: downloaderFactory?.call(stagingStore) ?? gatedDownloader,
      notificationService:
          notificationService ?? const NoopDownloadNotificationService(),
    );

    return _LiveDownloadsHarness._(
      tempDir: tempDir,
      database: database,
      repository: repository,
      stagingStore: stagingStore,
      gatedDownloader: gatedDownloader,
      manager: manager,
      controller: DownloadsController.live(downloadManager: manager),
    );
  }

  /// Releases the controller, manager, database, and temp directory once.
  Future<void> dispose({bool disposeController = true}) async {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;

    if (disposeController) {
      controller.dispose();
    }

    await manager.dispose();
    await manager.flushPendingWrites();
    await database.close();

    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  }
}

/// Wraps [child] in the Melodica dark theme, a [Scaffold], and the shell scope.
Widget _wrapScreen(Widget child) {
  return MaterialApp(
    theme: MelodicaTheme.dark(),
    home: MelodicaShellScope(
      bottomInset: 140,
      child: Scaffold(body: child),
    ),
  );
}

/// Finds the downloads URL text field.
Finder _urlField() {
  return find.descendant(
    of: find.byType(DownloadUrlInput),
    matching: find.byType(TextField),
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('DownloadsController.live manager delegation', () {
    test('reports live state, hydrates items, and notifies listeners', () async {
      final _LiveDownloadsHarness harness = await _LiveDownloadsHarness.create();
      addTearDown(harness.dispose);
      await harness.repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_ready',
          suggestedFileName: 'horizon_pulse.mp3',
          title: 'Horizon Pulse',
          stagingPath: await createStagingFile(
            harness.tempDir,
            'horizon_pulse.mp3',
            bytesLength: 4096,
          ),
          bytesReceived: 4096,
          totalBytes: 4096,
        ),
      );

      expect(harness.controller.isLive, isTrue);
      expect(harness.controller.hasInitialized, isFalse);
      expect(harness.controller.items, isEmpty);

      int notifications = 0;
      harness.controller.addListener(() => notifications += 1);

      await harness.controller.initialize();

      expect(harness.controller.hasInitialized, isTrue);
      expect(notifications, greaterThan(0));
      expect(
        harness.controller.items.map((DownloadItem item) => item.id),
        <String>['dl_ready'],
      );
      expect(harness.controller.items.single.status, DownloadStatus.readyToSave);
    });

    test('forwards manager stream updates into controller items', () async {
      final _LiveDownloadsHarness harness = await _LiveDownloadsHarness.create();
      addTearDown(harness.dispose);
      await harness.controller.initialize();

      final DownloadItem item = await harness.manager.enqueueDownload(
        'https://cdn.example.org/audio/live_wire.mp3',
      );
      await waitUntil(() => harness.controller.items.length == 1);

      expect(harness.controller.items.single.id, item.id);
      expect(harness.controller.items.single.title, 'Live Wire');
      expect(
        harness.controller.items.single.status,
        DownloadStatus.downloading,
      );
    });

    test('submitUrl allows extensionless URLs and rejects non-audio URLs', () async {
      final _LiveDownloadsHarness harness = await _LiveDownloadsHarness.create();
      addTearDown(harness.dispose);
      await harness.controller.initialize();

      expect(
        harness.controller.submitUrl('https://www.example.org/watch.html'),
        contains('Only direct audio file URLs'),
      );
      expect(harness.manager.items, isEmpty);

      expect(
        harness.controller.submitUrl('https://cdn.example.org/stream/1234'),
        isNull,
        reason: 'Live mode inspects Content-Type instead of requiring an '
            'audio extension in the URL path.',
      );

      await waitUntil(() => harness.manager.items.length == 1);
      expect(
        harness.controller.items.single.url,
        'https://cdn.example.org/stream/1234',
      );
    });

    test('cancel, retry, dismiss, and clearAll delegate to the manager', () async {
      final _LiveDownloadsHarness harness = await _LiveDownloadsHarness.create();
      addTearDown(harness.dispose);
      await harness.controller.initialize();

      final DownloadItem first = await harness.manager.enqueueDownload(
        'https://cdn.example.org/audio/first_take.mp3',
      );
      await waitUntil(() => harness.gatedDownloader.isPending(first.id));

      harness.controller.cancelDownload(first.id);
      await waitUntil(
        () =>
            findDownloadItem(harness.controller.items, first.id)?.status ==
            DownloadStatus.cancelled,
      );

      harness.controller.retryDownload(first.id);
      await waitUntil(
        () =>
            findDownloadItem(harness.controller.items, first.id)?.status ==
            DownloadStatus.downloading,
      );
      await waitUntil(() => harness.gatedDownloader.startedIds.length == 2);

      harness.controller.dismissDownload(first.id);
      await waitUntil(
        () => findDownloadItem(harness.controller.items, first.id) == null,
      );
      expect(harness.manager.items, isEmpty);
      expect(await harness.repository.getDownloadById(first.id), isNull);

      final DownloadItem second = await harness.manager.enqueueDownload(
        'https://cdn.example.org/audio/second_take.mp3',
      );
      await waitUntil(() => harness.gatedDownloader.isPending(second.id));

      harness.controller.clearAll();
      await waitUntil(() => harness.controller.items.isEmpty);
      expect(await harness.repository.getAllDownloads(), isEmpty);
    });

    test('saveReviewedMetadata persists a saved item through the manager', () async {
      final _LiveDownloadsHarness harness = await _LiveDownloadsHarness.create();
      addTearDown(harness.dispose);
      await harness.repository.upsertDownload(
        buildDownloadItem(
          id: 'dl_ready',
          suggestedFileName: 'horizon_pulse.mp3',
          title: 'Horizon Pulse',
          stagingPath: await createStagingFile(
            harness.tempDir,
            'horizon_pulse.mp3',
          ),
        ),
      );
      await harness.controller.initialize();

      harness.controller.saveReviewedMetadata(
        id: 'dl_ready',
        title: 'Horizon Pulse (Remastered)',
        artist: 'Aria Solis',
        album: 'Winter Tapes',
        fileName: 'horizon_pulse_remastered.mp3',
      );

      await waitUntil(
        () => harness.controller.items.single.status == DownloadStatus.saved,
      );

      final DownloadItem saved = harness.controller.items.single;
      expect(saved.title, 'Horizon Pulse (Remastered)');
      expect(saved.artist, 'Aria Solis');
      expect(saved.album, 'Winter Tapes');
      expect(saved.suggestedFileName, 'horizon_pulse_remastered.mp3');

      final DownloadItem stored = (await harness.repository.getDownloadById(
        'dl_ready',
      ))!;
      expect(stored.status, DownloadStatus.saved);
      expect(stored.suggestedFileName, 'horizon_pulse_remastered.mp3');
    });

    test('disposes the controller but keeps the shared manager', () async {
      final _LiveDownloadsHarness harness = await _LiveDownloadsHarness.create();
      addTearDown(() => harness.dispose(disposeController: false));
      await harness.controller.initialize();

      harness.controller.dispose();

      final DownloadItem item = await harness.manager.enqueueDownload(
        'https://cdn.example.org/audio/after_dispose.mp3',
      );

      expect(harness.manager.items.single.id, item.id);
      expect(await harness.repository.getDownloadById(item.id), isNotNull);
    });
  });

  group('DownloadsTabScreen live wiring', () {
    late _LiveDownloadsHarness harness;

    setUp(() async {
      harness = await _LiveDownloadsHarness.create();
      addTearDown(harness.dispose);
    });

    /// Enters [url] in the URL field and taps the Download action.
    Future<void> submitUrl(WidgetTester tester, String url) async {
      await tester.enterText(_urlField(), url);
      await tester.tap(find.text('Download'));
      await tester.pump();
    }

    testWidgets('hydrates persisted download history into the tab', (
      WidgetTester tester,
    ) async {
      await tester.runAsync(() async {
        await harness.repository.upsertDownload(
          buildDownloadItem(
            id: 'dl_ready',
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            artist: 'Mateo Alvarez',
            stagingPath: await createStagingFile(
              harness.tempDir,
              'horizon_pulse.mp3',
              bytesLength: 4096,
            ),
            bytesReceived: 4096,
            totalBytes: 4096,
          ),
        );
      });

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: harness.controller)),
      );
      await tester.pump();
      await pumpUntil(tester, () => harness.controller.items.length == 1);
      await tester.pump();

      expect(find.text('Horizon Pulse'), findsOneWidget);
      expect(find.text('Ready to Save'), findsOneWidget);
      expect(find.text('Mateo Alvarez'), findsOneWidget);
      expect(find.text('1 recent transfer'), findsOneWidget);
      expect(find.text('Review & Save'), findsOneWidget);
    });

    testWidgets('renders live progress updates for an active download', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: harness.controller)),
      );
      await tester.pump();
      await pumpUntil(tester, () => harness.controller.hasInitialized);

      await submitUrl(
        tester,
        'https://cdn.example.org/audio/lake_side_drift.mp3',
      );
      await pumpUntil(tester, () => harness.manager.items.length == 1);
      await tester.pump();

      final String id = harness.manager.items.single.id;
      expect(find.text('Lake Side Drift'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);

      await pumpUntil(tester, () => harness.gatedDownloader.isPending(id));
      harness.gatedDownloader.emitProgress(
        id,
        progress: 0.42,
        bytesReceived: 4400000,
        totalBytes: 10000000,
        suggestedFileName: 'lake_side_drift.mp3',
      );
      await tester.pump();

      expect(find.text('42%'), findsOneWidget);
      expect(find.text('4.4 MB / 10.0 MB'), findsOneWidget);
      expect(find.text('Downloading'), findsOneWidget);
    });

    testWidgets('row Cancel, Retry, and Dismiss drive the manager', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: harness.controller)),
      );
      await tester.pump();
      await pumpUntil(tester, () => harness.controller.hasInitialized);

      late DownloadItem item;
      late String stagingPath;

      await tester.runAsync(() async {
        item = await harness.manager.enqueueDownload(
          'https://cdn.example.org/audio/partial_take.mp3',
        );
        stagingPath = await createStagingFile(
          harness.tempDir,
          'partial_take.mp3',
          bytesLength: 2048,
        );
      });
      await pumpUntil(tester, () => harness.gatedDownloader.isPending(item.id));

      harness.gatedDownloader.emitProgress(
        item.id,
        progress: 0.5,
        bytesReceived: 1024,
        totalBytes: 2048,
        suggestedFileName: 'partial_take.mp3',
        stagingPath: stagingPath,
      );
      await tester.pump();
      expect(find.text('50%'), findsOneWidget);
      expect(File(stagingPath).existsSync(), isTrue);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await pumpUntil(
        tester,
        () =>
            findDownloadItem(harness.manager.items, item.id)?.status ==
                DownloadStatus.cancelled &&
            !File(stagingPath).existsSync(),
      );
      await tester.pump();

      expect(find.text('Cancelled'), findsOneWidget);
      expect(File(stagingPath).existsSync(), isFalse);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await pumpUntil(
        tester,
        () =>
            findDownloadItem(harness.manager.items, item.id)?.status ==
            DownloadStatus.downloading,
      );
      await tester.pump();
      expect(find.text('Downloading'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await pumpUntil(
        tester,
        () =>
            findDownloadItem(harness.manager.items, item.id)?.status ==
            DownloadStatus.cancelled,
      );
      await tester.pump();

      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      await pumpUntil(tester, () => harness.manager.items.isEmpty);
      await tester.pump();

      expect(find.text('No downloads yet'), findsOneWidget);
      final DownloadItem? stored = await tester.runAsync<DownloadItem?>(
        () => harness.repository.getDownloadById(item.id),
      );
      expect(stored, isNull);
    });

    testWidgets('rejects non-audio URLs inline without enqueuing', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: harness.controller)),
      );
      await tester.pump();
      await pumpUntil(tester, () => harness.controller.hasInitialized);

      await submitUrl(tester, 'https://www.example.org/watch.html');

      expect(
        find.textContaining('Only direct audio file URLs'),
        findsOneWidget,
      );
      expect(harness.manager.items, isEmpty);
      expect(find.text('No downloads yet'), findsOneWidget);

      await tester.enterText(
        _urlField(),
        'https://cdn.example.org/audio/song.mp3',
      );
      await tester.pump();

      expect(find.textContaining('Only direct audio file URLs'), findsNothing);
    });

    testWidgets('HTML page URL becomes a failed row with actionable copy', (
      WidgetTester tester,
    ) async {
      late HttpServer server;
      late _LiveDownloadsHarness live;

      // TestWidgetsFlutterBinding installs an HttpOverrides that answers every
      // request with HTTP 400; clear it so this test exercises a real socket.
      final HttpOverrides? previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        live = await _LiveDownloadsHarness.create(
          downloaderFactory: (DownloadStagingStore stagingStore) {
            return HttpAudioDownloader(
              stagingStore: stagingStore,
              progressThrottleInterval: Duration.zero,
            );
          },
        );
      });
      addTearDown(() => server.close(force: true));
      addTearDown(live.dispose);

      server.listen((HttpRequest request) async {
        try {
          request.response.headers.contentType = ContentType.html;
          request.response.write('<html><body>Login required</body></html>');
          await request.response.close();
        } on Object {
          // The downloader aborts the socket once it rejects the content type.
        }
      });

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: live.controller)),
      );
      await tester.pump();
      await pumpUntil(tester, () => live.controller.hasInitialized);

      final String url = 'http://127.0.0.1:${server.port}/watch/1234';
      await submitUrl(tester, url);

      String? downloadId;
      await pumpUntil(tester, () {
        final List<DownloadItem> items = live.manager.items;

        if (items.length != 1) {
          return false;
        }

        downloadId = items.single.id;
        return items.single.status == DownloadStatus.failed;
      });

      await tester.pump();

      expect(downloadId, isNotNull);
      expect(find.text('Failed'), findsOneWidget);
      expect(
        find.textContaining('text/html instead of a direct audio file'),
        findsOneWidget,
      );

      final String id = downloadId!;

      // Drive the pending SQLite writes to completion through fake-async pumps
      // before reading the persisted row from the real database.
      bool writesFlushed = false;
      unawaited(
        live.manager.flushPendingWrites().whenComplete(() {
          writesFlushed = true;
        }),
      );
      await pumpUntil(tester, () => writesFlushed);

      final DownloadItem? stored = await tester.runAsync<DownloadItem?>(
        () => live.repository.getDownloadById(id),
      );

      expect(stored, isNotNull);
      expect(stored!.status, DownloadStatus.failed);
      expect(stored.stagingPath, isNull);
      expect(stored.url, url);
      expect(
        stored.errorMessage,
        contains('text/html instead of a direct audio file'),
      );
      expect(stagingFilesIn(live.tempDir), isEmpty);
    });

    testWidgets('Review & Save persists reviewed metadata through the manager', (
      WidgetTester tester,
    ) async {
      await tester.runAsync(() async {
        await harness.repository.upsertDownload(
          buildDownloadItem(
            id: 'dl_ready',
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            stagingPath: await createStagingFile(
              harness.tempDir,
              'horizon_pulse.mp3',
              bytesLength: 4096,
            ),
            bytesReceived: 4096,
            totalBytes: 4096,
          ),
        );
        await harness.manager.initialize();
      });

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: harness.controller)),
      );
      await tester.pump();
      await pumpUntil(tester, () => harness.controller.items.length == 1);

      await tester.tap(find.text('Review & Save'));
      await tester.pumpAndSettle();

      final Finder fields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), 'Horizon Pulse (Remastered)');
      await tester.enterText(fields.at(1), 'Aria Solis');
      await tester.enterText(fields.at(2), 'Winter Tapes');
      await tester.enterText(fields.at(3), 'horizon_pulse_remastered');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      await pumpUntil(
        tester,
        () =>
            findDownloadItem(harness.manager.items, 'dl_ready')?.status ==
            DownloadStatus.saved,
      );
      await tester.pump();

      final DownloadItem saved = findDownloadItem(
        harness.controller.items,
        'dl_ready',
      )!;
      expect(saved.title, 'Horizon Pulse (Remastered)');
      expect(saved.artist, 'Aria Solis');
      expect(saved.album, 'Winter Tapes');
      expect(saved.suggestedFileName, 'horizon_pulse_remastered.mp3');
      // The manager emits saved state on a microtask, so one pump updates the
      // controller and the next rebuilds the listening row.
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);

      final DownloadItem stored = (await tester.runAsync<DownloadItem?>(
        () => harness.repository.getDownloadById('dl_ready'),
      ))!;
      expect(stored.status, DownloadStatus.saved);
      expect(stored.title, 'Horizon Pulse (Remastered)');
      expect(stored.suggestedFileName, 'horizon_pulse_remastered.mp3');
    });
  });

  group('DownloadsTabScreen initialization recovery', () {
    testWidgets('shows the load error state and hydrates history after Retry', (
      WidgetTester tester,
    ) async {
      late _LiveDownloadsHarness live;
      late FailingDownloadRepository failingRepository;

      await tester.runAsync(() async {
        live = await _LiveDownloadsHarness.create(
          repositoryFactory: (MelodicaDatabase database) {
            failingRepository = FailingDownloadRepository(database);
            return failingRepository;
          },
        );
        await live.repository.upsertDownload(
          buildDownloadItem(
            id: 'dl_ready',
            suggestedFileName: 'horizon_pulse.mp3',
            title: 'Horizon Pulse',
            artist: 'Mateo Alvarez',
            stagingPath: await createStagingFile(
              live.tempDir,
              'horizon_pulse.mp3',
              bytesLength: 4096,
            ),
            bytesReceived: 4096,
            totalBytes: 4096,
          ),
        );
      });
      addTearDown(live.dispose);

      failingRepository.failNext(
        DownloadRepositoryOperation.getAllDownloads,
      );

      await tester.pumpWidget(
        _wrapScreen(DownloadsTabScreen(controller: live.controller)),
      );
      await tester.pump();
      await pumpUntil(
        tester,
        () => live.controller.initializationError != null,
      );
      await tester.pump();

      expect(find.text('Could not load downloads'), findsOneWidget);
      expect(
        find.text(
          'Melodica could not open your saved download history. '
          'Tap Retry to try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No downloads yet'), findsNothing);
      expect(live.controller.items, isEmpty);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      await pumpUntil(tester, () => live.controller.items.length == 1);
      await tester.pump();

      expect(live.controller.initializationError, isNull);
      expect(find.text('Could not load downloads'), findsNothing);
      expect(find.text('Horizon Pulse'), findsOneWidget);
      expect(find.text('Ready to Save'), findsOneWidget);
      expect(find.text('Mateo Alvarez'), findsOneWidget);
      expect(
        failingRepository.invocationsOf(
          DownloadRepositoryOperation.getAllDownloads,
        ),
        2,
        reason: 'Retry must re-run hydration after the injected failure',
      );
    });
  });

  group('MelodicaShell download feedback', () {
    testWidgets('surfaces a shell snackbar when the cancel write fails', (
      WidgetTester tester,
    ) async {
      late _LiveDownloadsHarness live;
      late FailingDownloadRepository failingRepository;

      await tester.runAsync(() async {
        live = await _LiveDownloadsHarness.create(
          repositoryFactory: (MelodicaDatabase database) {
            failingRepository = FailingDownloadRepository(database);
            return failingRepository;
          },
        );
      });
      addTearDown(live.dispose);

      await tester.pumpWidget(
        MelodicaApp(downloadsController: live.controller),
      );
      await tester.pump();
      await pumpUntil(tester, () => live.controller.hasInitialized);

      late DownloadItem item;
      await tester.runAsync(() async {
        item = await live.manager.enqueueDownload(
          'https://cdn.example.org/audio/shell_snackbar.mp3',
        );
      });
      await pumpUntil(tester, () => live.gatedDownloader.isPending(item.id));

      await tester.tap(
        find.descendant(
          of: find.byType(MelodicaBottomNavBar),
          matching: find.text('Downloads'),
        ),
      );
      await tester.pumpAndSettle();
      await pumpUntil(tester, () => find.text('Cancel').evaluate().isNotEmpty);

      final ScaffoldMessengerState messenger = ScaffoldMessenger.of(
        tester.element(find.byType(MelodicaBottomNavBar)),
      );
      const String cancelFailureMessage =
          'Could not save cancelled download state.';

      failingRepository.failNext(
        DownloadRepositoryOperation.upsertDownload,
        itemMatches: (DownloadItem candidate) =>
            candidate.status == DownloadStatus.cancelled,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await pumpUntil(
        tester,
        () => find.text(cancelFailureMessage).evaluate().isNotEmpty,
      );

      expect(find.text(cancelFailureMessage), findsOneWidget);
      expect(
        live.controller.initializationError,
        isNull,
        reason: 'a persistence failure is not an initialization failure',
      );

      // Drain the snackbar so its auto-hide timer cannot outlive the test.
      await tester.pumpAndSettle();
      messenger.hideCurrentSnackBar();
      await tester.pumpAndSettle();
    });

    testWidgets('re-syncs the download notification on resume only', (
      WidgetTester tester,
    ) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      final RecordingDownloadNotificationService notifications =
          RecordingDownloadNotificationService();
      late _LiveDownloadsHarness live;

      await tester.runAsync(() async {
        live = await _LiveDownloadsHarness.create(
          notificationService: notifications,
        );
      });
      addTearDown(live.dispose);

      await tester.pumpWidget(
        MelodicaApp(downloadsController: live.controller),
      );
      await tester.pump();
      await pumpUntil(tester, () => live.controller.hasInitialized);

      late DownloadItem item;
      await tester.runAsync(() async {
        item = await live.manager.enqueueDownload(
          'https://cdn.example.org/audio/resume_sync.mp3',
        );
      });
      await pumpUntil(tester, () => live.gatedDownloader.isPending(item.id));
      await pumpUntil(tester, () => notifications.shown.isNotEmpty);

      final int shownBeforeBackgrounding = notifications.shown.length;
      expect(notifications.last!.activeCount, 1);
      expect(notifications.last!.title, 'Downloading audio');

      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.inactive,
      );
      await tester.pump();

      expect(
        notifications.shown.length,
        shownBeforeBackgrounding,
        reason: 'backgrounding must not force a notification sync',
      );

      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await pumpUntil(
        tester,
        () => notifications.shown.length > shownBeforeBackgrounding,
      );

      expect(notifications.last!.activeCount, 1);
      expect(notifications.last!.title, 'Downloading audio');
      expect(notifications.cancelCount, 0);
    });
  });
}
