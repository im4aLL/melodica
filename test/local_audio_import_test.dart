import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/library/library_tab_screen.dart';
import 'package:melodica/features/library/widgets/library_feedback.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_media_storage_gateway.dart';

void main() {
  sqfliteFfiInit();

  Future<({
    MelodicaDatabase db,
    FakeMediaStorageGateway gateway,
    MockPlaybackController playbackController,
    LibraryController libraryController,
  })> createHarness({
    List<PickedLocalAudioFile> pickedFiles = const <PickedLocalAudioFile>[],
  }) async {
    final MelodicaDatabase db = MelodicaDatabase(
      databaseFactory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    await db.open();
    final TrackRepository trackRepo = TrackRepository(db);
    final PlaylistRepository playlistRepo = PlaylistRepository(db);
    final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
      permissionStatus: MediaPermissionStatus.granted,
    )..pickedFiles = pickedFiles;
    final LibrarySyncService syncService = LibrarySyncService(
      mediaStorageGateway: gateway,
      trackRepository: trackRepo,
    );
    final MockPlaybackController playbackController = MockPlaybackController(
      tracks: const <Track>[],
    );
    final LibraryController libraryController = LibraryController(
      mediaStorageGateway: gateway,
      syncService: syncService,
      trackRepository: trackRepo,
      playlistRepository: playlistRepo,
      playbackController: playbackController,
      initialPermissionStatus: MediaPermissionStatus.granted,
    );
    await libraryController.initializeAndSync();

    return (
      db: db,
      gateway: gateway,
      playbackController: playbackController,
      libraryController: libraryController,
    );
  }

  group('Local audio import flow (Option B)', () {
    testWidgets(
      'empty library Add songs from local opens confirmation sheet, copies without deleting by default, and syncs library',
      (WidgetTester tester) async {
        final harness = await createHarness(
          pickedFiles: const <PickedLocalAudioFile>[
            PickedLocalAudioFile(
              uri: 'content://downloads/1',
              fileName: 'midnight_drive.mp3',
              fileSizeBytes: 3000,
              isSupported: true,
              canDeleteSource: true,
              mimeType: 'audio/mpeg',
            ),
            PickedLocalAudioFile(
              uri: 'content://downloads/2',
              fileName: 'ocean_air.flac',
              fileSizeBytes: 5000,
              isSupported: true,
              canDeleteSource: true,
              mimeType: 'audio/flac',
            ),
          ],
        );
        addTearDown(() async {
          harness.libraryController.dispose();
          harness.playbackController.dispose();
          await harness.db.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: MelodicaTheme.light(),
            home: Scaffold(
              body: LibraryTabScreen(
                controller: harness.playbackController,
                libraryController: harness.libraryController,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Add songs from local'), findsOneWidget);
        await tester.tap(find.text('Add songs from local'));
        await tester.pumpAndSettle();

        expect(find.text('Import Local Audio'), findsOneWidget);
        expect(find.text('2 songs ready to import'), findsOneWidget);
        expect(find.text('midnight_drive.mp3'), findsOneWidget);
        expect(find.text('ocean_air.flac'), findsOneWidget);

        final CheckboxListTile checkbox = tester.widget<CheckboxListTile>(
          find.byKey(const ValueKey<String>('import_delete_sources_checkbox')),
        );
        expect(checkbox.value, isFalse);

        await tester.tap(find.text('Import 2 Songs'));
        await tester.pumpAndSettle();

        expect(harness.gateway.importCalls.length, 1);
        expect(
          harness.gateway.importCalls.single.deleteSourcesAfterImport,
          isFalse,
        );
        expect(
          harness.gateway.importCalls.single.sourceUris,
          <String>['content://downloads/1', 'content://downloads/2'],
        );
        expect(harness.playbackController.tracks.length, 2);
        expect(find.text('Added 2 songs to Music/Melodica/'), findsOneWidget);
      },
    );

    testWidgets(
      'checking Delete original files passes deleteSourcesAfterImport=true and reports deleted originals',
      (WidgetTester tester) async {
        final harness = await createHarness(
          pickedFiles: const <PickedLocalAudioFile>[
            PickedLocalAudioFile(
              uri: 'content://downloads/10',
              fileName: 'aurora.mp3',
              fileSizeBytes: 2048,
              isSupported: true,
              canDeleteSource: true,
              mimeType: 'audio/mpeg',
            ),
          ],
        );
        addTearDown(() async {
          harness.libraryController.dispose();
          harness.playbackController.dispose();
          await harness.db.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: MelodicaTheme.light(),
            home: Scaffold(
              body: LibraryTabScreen(
                controller: harness.playbackController,
                libraryController: harness.libraryController,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add songs from local'));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('import_delete_sources_checkbox')),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Import 1 Song'));
        await tester.pumpAndSettle();

        expect(harness.gateway.importCalls.length, 1);
        expect(
          harness.gateway.importCalls.single.deleteSourcesAfterImport,
          isTrue,
        );
        expect(
          find.text('Added 1 song (deleted 1 original)'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'disables delete checkbox when picked source files cannot be deleted',
      (WidgetTester tester) async {
        final harness = await createHarness(
          pickedFiles: const <PickedLocalAudioFile>[
            PickedLocalAudioFile(
              uri: 'content://cloud/1',
              fileName: 'cloud_track.mp3',
              fileSizeBytes: 4096,
              isSupported: true,
              canDeleteSource: false,
            ),
          ],
        );
        addTearDown(() async {
          harness.libraryController.dispose();
          harness.playbackController.dispose();
          await harness.db.close();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: MelodicaTheme.light(),
            home: Scaffold(
              body: LibraryTabScreen(
                controller: harness.playbackController,
                libraryController: harness.libraryController,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Add songs from local').first);
        await tester.pumpAndSettle();

        final CheckboxListTile checkbox = tester.widget<CheckboxListTile>(
          find.byKey(const ValueKey<String>('import_delete_sources_checkbox')),
        );
        expect(checkbox.onChanged, isNull);
        expect(
          find.text('Original files from this source cannot be deleted.'),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(harness.gateway.importCalls, isEmpty);
      },
    );
  });

  group('formatLocalAudioImportFeedback', () {
    test('formats partial delete failure, already-in-library, and low storage',
        () {
      expect(
        formatLocalAudioImportFeedback(
          const LocalAudioImportResult(
            importedCount: 3,
            skippedUnsupportedCount: 0,
            skippedAlreadyInLibraryCount: 0,
            failedCount: 0,
            deletedSourceCount: 1,
            failedSourceDeleteCount: 2,
            insufficientStorage: false,
          ),
        ),
        'Added 3 songs (2 originals could not be deleted)',
      );

      expect(
        formatLocalAudioImportFeedback(
          const LocalAudioImportResult(
            importedCount: 0,
            skippedUnsupportedCount: 0,
            skippedAlreadyInLibraryCount: 2,
            failedCount: 0,
            deletedSourceCount: 0,
            failedSourceDeleteCount: 0,
            insufficientStorage: false,
          ),
        ),
        'Selected files are already in Music/Melodica/',
      );

      expect(
        formatLocalAudioImportFeedback(
          const LocalAudioImportResult(
            importedCount: 0,
            skippedUnsupportedCount: 0,
            skippedAlreadyInLibraryCount: 0,
            failedCount: 0,
            deletedSourceCount: 0,
            failedSourceDeleteCount: 0,
            insufficientStorage: true,
          ),
        ),
        'Not enough storage space to import into Music/Melodica/',
      );
    });
  });
}
