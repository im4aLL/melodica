import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/platform/metadata/metadata_models.dart';
import 'package:melodica/core/platform/metadata/metadata_service.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/fake_media_storage_gateway.dart';
import 'support/playback_async_helpers.dart';
import 'support/playback_test_fixtures.dart';
import 'support/recording_playback_state_repository.dart';

class _FakeMetadataService implements MetadataService {
  _FakeMetadataService(this.byUri);

  final Map<String, ExtractedAudioMetadata> byUri;

  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) async {
    if (contentUri == 'corrupt://throw') {
      throw const FormatException('Corrupt audio header');
    }

    return byUri[contentUri] ??
        byUri[filePath] ??
        ExtractedAudioMetadata.empty;
  }

  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async {
    return false;
  }
}

Future<({
  MelodicaDatabase db,
  TrackRepository tracks,
  PlaylistRepository playlists,
})> _openInMemoryDb({bool useNoIsolate = false}) async {
  sqfliteFfiInit();
  final MelodicaDatabase db = MelodicaDatabase(
    databaseFactory:
        useNoIsolate ? databaseFactoryFfiNoIsolate : databaseFactoryFfi,
    databasePath: inMemoryDatabasePath,
  );
  await db.open();
  return (
    db: db,
    tracks: TrackRepository(db),
    playlists: PlaylistRepository(db),
  );
}

/// Builds a scanned MediaStore file fixture for the given [id] and
/// [fileName].
ScannedAudioFile _scannedFile({
  required int id,
  required String fileName,
  int size = 1000,
  DateTime? dateAdded,
  DateTime? lastModified,
}) {
  return ScannedAudioFile(
    mediaStoreId: id,
    contentUri: 'content://media/external/audio/media/$id',
    filePath: '/storage/emulated/0/Music/Melodica/$fileName',
    fileName: fileName,
    fileSizeBytes: size,
    dateAdded: dateAdded ?? DateTime(2026, 11, 20),
    lastModified: lastModified ?? DateTime(2026, 11, 20, 12),
    mimeType: 'audio/mpeg',
  );
}

void main() {
  group('LibrarySyncService', () {
    test(
      'inserts new files with metadata/fallbacks, updates modified files preserving user state, and removes deleted files from tracks and playlist_tracks',
      () async {
        final ({
          MelodicaDatabase db,
          TrackRepository tracks,
          PlaylistRepository playlists,
        }) storage = await _openInMemoryDb();
        addTearDown(storage.db.close);

        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          files: <ScannedAudioFile>[
            _scannedFile(id: 1, fileName: 'northern_echoes.mp3', size: 1000),
            _scannedFile(id: 2, fileName: 'loose_single.flac', size: 2000),
            ScannedAudioFile(
              mediaStoreId: 3,
              contentUri: 'corrupt://throw',
              fileName: 'fallback_name.opus',
              fileSizeBytes: 500,
              dateAdded: DateTime.fromMillisecondsSinceEpoch(1700000000000),
            ),
          ],
        );

        final _FakeMetadataService metadata = _FakeMetadataService(
          <String, ExtractedAudioMetadata>{
            'content://media/external/audio/media/1':
                const ExtractedAudioMetadata(
              title: 'Northern Echoes',
              artist: 'Klara Lindqvist',
              album: 'Winter Glass',
              trackNumber: 1,
              duration: Duration(minutes: 4, seconds: 12),
            ),
          },
        );

        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: storage.tracks,
          metadataService: metadata,
        );

        // 1. Initial sync inserts 3 tracks.
        final LibrarySyncResult first = await syncService.sync();
        expect(first.addedCount, 3);
        expect(first.updatedCount, 0);
        expect(first.removedCount, 0);
        expect(first.totalCount, 3);

        final Track? trk1 = await storage.tracks.getTrackById('ms_1');
        expect(trk1?.title, 'Northern Echoes');
        expect(trk1?.artist, 'Klara Lindqvist');

        final Track? trk3 = await storage.tracks.getTrackById('ms_3');
        expect(trk3?.title, 'fallback_name');
        expect(trk3?.artist, 'Unknown Artist');
        expect(trk3?.album, 'Unknown Album');

        // Mark ms_1 favorite and add ms_2 to a playlist to verify preservation/cascade.
        await storage.tracks.setFavorite('ms_1', isFavorite: true);
        await storage.tracks.recordPlayback(
          'ms_1',
          playedAt: DateTime(2026, 11, 25),
        );
        await storage.playlists.createPlaylist(
          id: 'pl_1',
          name: 'Road Trip',
          initialTrackIds: const <String>['ms_1', 'ms_2'],
        );

        // 2. Second sync: ms_1 modified (new size), ms_2 deleted externally, ms_4 added.
        gateway.files
          ..clear()
          ..addAll(<ScannedAudioFile>[
            _scannedFile(
              id: 1,
              fileName: 'northern_echoes.mp3',
              size: 1500,
              lastModified: DateTime(2026, 11, 26),
            ),
            ScannedAudioFile(
              mediaStoreId: 3,
              contentUri: 'corrupt://throw',
              fileName: 'fallback_name.opus',
              fileSizeBytes: 500,
              dateAdded: DateTime.fromMillisecondsSinceEpoch(1700000000000),
            ),
            _scannedFile(id: 4, fileName: 'new_arrival.m4a', size: 3000),
          ]);

        final LibrarySyncResult second = await syncService.sync();
        expect(second.addedCount, 1);
        expect(second.updatedCount, 1);
        expect(second.removedTrackIds, const <String>['ms_2']);
        expect(second.totalCount, 3);

        final Track? updated1 = await storage.tracks.getTrackById('ms_1');
        expect(updated1?.fileSizeBytes, 1500);
        expect(updated1?.isFavorite, isTrue);
        expect(updated1?.playCount, 1);

        expect(await storage.tracks.getTrackById('ms_2'), isNull);
        final Playlist? playlist = await storage.playlists.getPlaylistById('pl_1');
        expect(playlist?.trackIds, const <String>['ms_1']);
      },
    );

    test(
      'deleteTrackFromDevice removes physical file and SQLite/playlist records only when storage deletion succeeds',
      () async {
        final ({
          MelodicaDatabase db,
          TrackRepository tracks,
          PlaylistRepository playlists,
        }) storage = await _openInMemoryDb();
        addTearDown(storage.db.close);

        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          files: <ScannedAudioFile>[
            _scannedFile(id: 10, fileName: 'delete_me.mp3'),
          ],
        );

        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: storage.tracks,
        );
        final LibrarySyncResult synced = await syncService.sync();
        final Track track = synced.tracks.single;

        await storage.playlists.createPlaylist(
          id: 'pl_del',
          name: 'Test List',
          initialTrackIds: <String>[track.id],
        );

        // Cancelled / failed storage delete keeps SQLite intact.
        gateway.deleteResult = false;
        expect(await syncService.deleteTrackFromDevice(track), isFalse);
        expect(await storage.tracks.getTrackById(track.id), isNotNull);

        // Confirmed storage delete removes SQLite track and cascades playlist_tracks.
        gateway.deleteResult = true;
        expect(await syncService.deleteTrackFromDevice(track), isTrue);
        expect(gateway.files, isEmpty);
        expect(await storage.tracks.getTrackById(track.id), isNull);
        final Playlist? playlist =
            await storage.playlists.getPlaylistById('pl_del');
        expect(playlist?.trackIds, isEmpty);
      },
    );
  });

  group('Permission, Sync & Deletion UI Integration', () {
    Future<({
      FakeMediaStorageGateway gateway,
      MockPlaybackController playbackController,
      LibraryController libraryController,
      MelodicaDatabase db,
    })> createWiredControllers({
      required MediaPermissionStatus initialStatus,
      MediaPermissionStatus requestResult = MediaPermissionStatus.granted,
      List<ScannedAudioFile>? files,
    }) async {
      final ({
        MelodicaDatabase db,
        TrackRepository tracks,
        PlaylistRepository playlists,
      }) storage = await _openInMemoryDb(useNoIsolate: true);
      final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
        permissionStatus: initialStatus,
        requestResult: requestResult,
        files: files,
      );
      final LibrarySyncService syncService = LibrarySyncService(
        mediaStorageGateway: gateway,
        trackRepository: storage.tracks,
      );
      final MockPlaybackController playbackController = MockPlaybackController(
        tracks: const <Track>[],
        playlists: const <Playlist>[],
        initialState: const PlaybackQueueState(
          currentTrackId: null,
          queueTrackIds: <String>[],
          position: Duration.zero,
          isPlaying: false,
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
        ),
      );
      final LibraryController libraryController = LibraryController(
        mediaStorageGateway: gateway,
        syncService: syncService,
        trackRepository: storage.tracks,
        playlistRepository: storage.playlists,
        playbackController: playbackController,
        initialPermissionStatus: initialStatus,
      );

      return (
        gateway: gateway,
        playbackController: playbackController,
        libraryController: libraryController,
        db: storage.db,
      );
    }

    testWidgets(
      'shows Permission Needed on denied launch, requests permission on CTA, and auto-syncs when granted',
      (WidgetTester tester) async {
        final wired = await createWiredControllers(
          initialStatus: MediaPermissionStatus.denied,
          requestResult: MediaPermissionStatus.granted,
          files: <ScannedAudioFile>[
            _scannedFile(id: 21, fileName: 'Skyline Drift.mp3'),
          ],
        );
        addTearDown(() async {
          wired.libraryController.dispose();
          wired.playbackController.dispose();
          await wired.db.close();
        });

        await tester.pumpWidget(
          MelodicaApp(
            playbackController: wired.playbackController,
            libraryController: wired.libraryController,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Audio Access Needed'), findsOneWidget);
        expect(find.text('Grant Audio Access'), findsOneWidget);
        expect(wired.gateway.scanCalls, 0);

        await tester.tap(find.text('Grant Audio Access'));
        await tester.pumpAndSettle();

        expect(wired.gateway.requestCalls, 1);
        expect(wired.gateway.scanCalls, 1);
        expect(find.text('1 local track'), findsOneWidget);
      },
    );

    testWidgets(
      'transitions to Permanently Denied, opens App Settings, and auto-syncs on app resume',
      (WidgetTester tester) async {
        final wired = await createWiredControllers(
          initialStatus: MediaPermissionStatus.denied,
          requestResult: MediaPermissionStatus.permanentlyDenied,
          files: <ScannedAudioFile>[
            _scannedFile(id: 31, fileName: 'Harbor Lights.flac'),
          ],
        );
        addTearDown(() async {
          wired.libraryController.dispose();
          wired.playbackController.dispose();
          await wired.db.close();
        });

        await tester.pumpWidget(
          MelodicaApp(
            playbackController: wired.playbackController,
            libraryController: wired.libraryController,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Grant Audio Access'));
        await tester.pumpAndSettle();

        expect(find.text('Permission Permanently Denied'), findsOneWidget);
        expect(find.text('Open App Settings'), findsOneWidget);

        await tester.tap(find.text('Open App Settings'));
        await tester.pumpAndSettle();
        expect(wired.gateway.openSettingsCalls, 1);

        // Simulate user granting permission in Android Settings and returning.
        wired.gateway.permissionStatus = MediaPermissionStatus.granted;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(wired.gateway.scanCalls, 1);
        expect(find.text('1 local track'), findsOneWidget);
      },
    );

    testWidgets(
      'auto-syncs on granted launch, rescans from Library header and Settings, and deletes track from device',
      (WidgetTester tester) async {
        final wired = await createWiredControllers(
          initialStatus: MediaPermissionStatus.granted,
          files: <ScannedAudioFile>[
            _scannedFile(id: 41, fileName: 'First Track.mp3'),
          ],
        );
        addTearDown(() async {
          wired.libraryController.dispose();
          wired.playbackController.dispose();
          await wired.db.close();
        });

        await tester.pumpWidget(
          MelodicaApp(
            playbackController: wired.playbackController,
            libraryController: wired.libraryController,
          ),
        );
        await tester.pumpAndSettle();

        expect(wired.gateway.scanCalls, 1);
        expect(find.text('1 local track'), findsOneWidget);

        // Add another file externally and tap Rescan in Library header.
        wired.gateway.files.add(
          _scannedFile(id: 42, fileName: 'Second Track.m4a'),
        );
        await tester.tap(find.byIcon(Ionicons.refresh));
        await tester.pumpAndSettle();

        expect(wired.gateway.scanCalls, 2);
        expect(find.text('2 local tracks'), findsOneWidget);
        expect(
          find.text('Scanned Music/Melodica/ - 2 local tracks'),
          findsOneWidget,
        );

        // Open Settings and trigger Rescan Library there too.
        await tester.tap(find.byIcon(Ionicons.settingsOutline));
        await tester.pumpAndSettle();

        final Finder rescanRow = find.byKey(
          const ValueKey<String>('settings_rescan_library_row'),
        );
        await tester.scrollUntilVisible(
          rescanRow,
          160,
          scrollable: find.descendant(
            of: find.byKey(const PageStorageKey<String>('settings_screen_scroll')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(rescanRow);
        await tester.pumpAndSettle();
        expect(wired.gateway.scanCalls, 3);

        await tester.tap(find.byIcon(Ionicons.arrowBack));
        await tester.pumpAndSettle();

        // Switch to Songs segment and delete 'First Track' via overflow -> dialog.
        await tester.tap(find.text('Songs'));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();

        await tester.tap(find.text('Delete from Device'));
        await tester.pumpAndSettle();

        expect(find.text('Delete from Device?'), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(wired.gateway.deletedMediaStoreIds, contains(41));
        expect(find.text('1 local track'), findsOneWidget);
        expect(find.text('First Track'), findsNothing);
      },
    );

    test(
      'subfolder filename collisions do not inherit deleted track state and renames update fallback titles',
      () async {
        final ({
          MelodicaDatabase db,
          TrackRepository tracks,
          PlaylistRepository playlists,
        }) storage = await _openInMemoryDb();
        addTearDown(storage.db.close);

        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          files: <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 100,
              contentUri: 'content://media/external/audio/media/100',
              filePath: '/storage/emulated/0/Music/Melodica/AlbumA/01.mp3',
              fileName: '01.mp3',
              fileSizeBytes: 1000,
              dateAdded: DateTime.fromMillisecondsSinceEpoch(1700000000000),
            ),
            ScannedAudioFile(
              mediaStoreId: 200,
              contentUri: 'content://media/external/audio/media/200',
              filePath: '/storage/emulated/0/Music/Melodica/draft.mp3',
              fileName: 'draft.mp3',
              fileSizeBytes: 2000,
              dateAdded: DateTime.fromMillisecondsSinceEpoch(1700000000000),
            ),
          ],
        );

        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: storage.tracks,
        );

        await syncService.sync();
        await storage.tracks.setFavorite('ms_100', isFavorite: true);
        await storage.playlists.createPlaylist(
          id: 'pl_sub',
          name: 'Subfolder Test',
          initialTrackIds: const <String>['ms_100'],
        );

        // Delete AlbumA/01.mp3 and add AlbumB/01.mp3; rename draft.mp3 -> final_cut.mp3.
        gateway.files
          ..clear()
          ..addAll(<ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 101,
              contentUri: 'content://media/external/audio/media/101',
              filePath: '/storage/emulated/0/Music/Melodica/AlbumB/01.mp3',
              fileName: '01.mp3',
              fileSizeBytes: 1200,
              dateAdded: DateTime.fromMillisecondsSinceEpoch(1700000001000),
            ),
            ScannedAudioFile(
              mediaStoreId: 200,
              contentUri: 'content://media/external/audio/media/200',
              filePath: '/storage/emulated/0/Music/Melodica/final_cut.mp3',
              fileName: 'final_cut.mp3',
              fileSizeBytes: 2000,
              dateAdded: DateTime.fromMillisecondsSinceEpoch(1700000000000),
            ),
          ]);

        final LibrarySyncResult second = await syncService.sync();
        expect(second.removedTrackIds, const <String>['ms_100']);
        expect(second.addedCount, 1);
        expect(second.updatedCount, 1);

        final Track? newSubfolderTrack =
            await storage.tracks.getTrackById('ms_101');
        expect(newSubfolderTrack, isNotNull);
        expect(newSubfolderTrack?.isFavorite, isFalse);

        final Playlist? playlist =
            await storage.playlists.getPlaylistById('pl_sub');
        expect(playlist?.trackIds, isEmpty);

        final Track? renamedTrack = await storage.tracks.getTrackById('ms_200');
        expect(renamedTrack?.fileName, 'final_cut.mp3');
        expect(renamedTrack?.title, 'final_cut');
      },
    );

    test('concurrent rescanLibrary calls deduplicate into a single scan',
        () async {
      final wired = await createWiredControllers(
        initialStatus: MediaPermissionStatus.granted,
        files: <ScannedAudioFile>[
          _scannedFile(id: 51, fileName: 'Concurrent.mp3'),
        ],
      );
      addTearDown(() async {
        wired.libraryController.dispose();
        wired.playbackController.dispose();
        await wired.db.close();
      });

      final Completer<void> gate = Completer<void>();
      wired.gateway.scanGate = gate;

      final Future<LibrarySyncResult?> first =
          wired.libraryController.rescanLibrary();
      final Future<LibrarySyncResult?> second =
          wired.libraryController.rescanLibrary();

      await Future<void>.delayed(Duration.zero);
      expect(wired.libraryController.isSyncing, isTrue);

      gate.complete();
      final List<LibrarySyncResult?> results = await Future.wait([first, second]);

      expect(wired.gateway.scanCalls, 1);
      expect(results[0]?.totalCount, 1);
      expect(results[1]?.totalCount, 1);
      expect(wired.libraryController.isSyncing, isFalse);
    });

    testWidgets(
      'does not flash Audio Access Needed before initialization completes and surfaces scan error snackbar',
      (WidgetTester tester) async {
        final wired = await createWiredControllers(
          initialStatus: MediaPermissionStatus.granted,
          files: <ScannedAudioFile>[
            _scannedFile(id: 61, fileName: 'Steady Track.mp3'),
          ],
        );
        addTearDown(() async {
          wired.libraryController.dispose();
          wired.playbackController.dispose();
          await wired.db.close();
        });

        final Completer<void> initGate = Completer<void>();
        wired.gateway.permissionCheckGate = initGate;

        await tester.pumpWidget(
          MelodicaApp(
            playbackController: wired.playbackController,
            libraryController: wired.libraryController,
          ),
        );
        await tester.pump();

        expect(find.text('Audio Access Needed'), findsNothing);
        expect(find.text('Checking library...'), findsOneWidget);

        initGate.complete();
        await tester.pumpAndSettle();

        expect(find.text('1 local track'), findsOneWidget);

        // Trigger a scan failure via Library header refresh button.
        wired.gateway.throwOnScan = true;
        await tester.tap(find.byIcon(Ionicons.refresh));
        await tester.pumpAndSettle();

        expect(wired.libraryController.lastError, isNotNull);
        expect(find.text('Could not scan Music/Melodica/'), findsOneWidget);
      },
    );
  });

  group('cold start restore wiring', () {
    Future<({
      FakeMediaStorageGateway gateway,
      FakeAudioSessionController session,
      RecordingPlaybackStateRepository playbackRepository,
      MockPlaybackController playbackController,
      LibraryController libraryController,
      MelodicaDatabase db,
    })>
    createEngineBackedControllers({
      required MediaPermissionStatus initialStatus,
      List<ScannedAudioFile>? files,
      List<Track> preloadedTracks = const <Track>[],
      PersistedPlaybackState? stored,
      Object? permissionCheckError,
      bool throwOnScan = false,
    }) async {
      final ({
        MelodicaDatabase db,
        TrackRepository tracks,
        PlaylistRepository playlists,
      }) storage = await _openInMemoryDb(useNoIsolate: true);
      final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
        permissionStatus: initialStatus,
        files: files,
      );
      gateway.permissionCheckError = permissionCheckError;
      gateway.throwOnScan = throwOnScan;

      if (preloadedTracks.isNotEmpty) {
        await storage.tracks.upsertTracks(preloadedTracks);
      }

      final FakeAudioSessionController session = FakeAudioSessionController();
      final RecordingPlaybackStateRepository playbackRepository =
          RecordingPlaybackStateRepository(stored: stored);
      final MockPlaybackController playbackController =
          MockPlaybackController.live(
            audioSessionController: session,
            trackRepository: storage.tracks,
            playbackStateRepository: playbackRepository,
            tracks: const <Track>[],
            clock: FakeClock().call,
          );
      final LibraryController libraryController = LibraryController(
        mediaStorageGateway: gateway,
        syncService: LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: storage.tracks,
        ),
        trackRepository: storage.tracks,
        playlistRepository: storage.playlists,
        playbackController: playbackController,
        initialPermissionStatus: initialStatus,
      );

      return (
        gateway: gateway,
        session: session,
        playbackRepository: playbackRepository,
        playbackController: playbackController,
        libraryController: libraryController,
        db: storage.db,
      );
    }

    test('initializeAndSync restores the persisted queue only after the rescan '
        'that makes its tracks resolvable finishes', () async {
      final wired = await createEngineBackedControllers(
        initialStatus: MediaPermissionStatus.granted,
        files: <ScannedAudioFile>[
          _scannedFile(id: 71, fileName: 'Restored.mp3'),
        ],
        stored: PersistedPlaybackState(
          currentTrackId: 'ms_71',
          queueTrackIds: const <String>['ms_71'],
          position: const Duration(seconds: 30),
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      addTearDown(() async {
        wired.libraryController.dispose();
        wired.playbackController.dispose();
        await wired.session.dispose();
        await wired.db.close();
      });

      final Completer<void> scanGate = Completer<void>();
      final Completer<void> scanStarted = Completer<void>();
      wired.gateway
        ..scanGate = scanGate
        ..scanStarted = scanStarted;

      final Future<void> initialization = wired.libraryController
          .initializeAndSync();
      await scanStarted.future;
      expect(wired.session.loadQueueCount, 0);
      expect(wired.playbackRepository.loadCount, 0);

      scanGate.complete();
      await initialization;
      await settlePlaybackAsync();

      expect(wired.session.loadQueueCount, 1);
      expect(wired.session.queueTrackIds, <String>['ms_71']);
      expect(wired.session.lastLoadInitialIndex, 0);
      expect(wired.session.lastLoadInitialPosition,
          const Duration(seconds: 30));
      expect(wired.session.lastLoadAutoPlay, isFalse);
      expect(wired.playbackController.currentTrack?.id, 'ms_71');
      expect(wired.playbackController.tracks.map((Track t) => t.id),
          <String>['ms_71']);
    });

    test('restore still runs when the permission check throws', () async {
      final wired = await createEngineBackedControllers(
        initialStatus: MediaPermissionStatus.granted,
        preloadedTracks: <Track>[buildTestTrack(id: 'seed_1')],
        permissionCheckError: StateError('permission bridge failed'),
        stored: PersistedPlaybackState(
          currentTrackId: 'seed_1',
          queueTrackIds: const <String>['seed_1'],
          position: const Duration(seconds: 12),
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      addTearDown(() async {
        wired.libraryController.dispose();
        wired.playbackController.dispose();
        await wired.session.dispose();
        await wired.db.close();
      });

      await wired.libraryController.initializeAndSync();
      await settlePlaybackAsync();

      expect(wired.libraryController.lastError, isNotNull);
      expect(wired.session.loadQueueCount, 1);
      expect(wired.session.queueTrackIds, <String>['seed_1']);
      expect(wired.session.lastLoadInitialPosition,
          const Duration(seconds: 12));
      expect(wired.session.lastLoadAutoPlay, isFalse);
      expect(wired.playbackController.currentTrack?.id, 'seed_1');
    });

    test('restore still runs after a rescan failure', () async {
      final wired = await createEngineBackedControllers(
        initialStatus: MediaPermissionStatus.granted,
        throwOnScan: true,
        preloadedTracks: <Track>[buildTestTrack(id: 'seed_2')],
        stored: PersistedPlaybackState(
          currentTrackId: 'seed_2',
          queueTrackIds: const <String>['seed_2'],
          position: const Duration(seconds: 9),
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      addTearDown(() async {
        wired.libraryController.dispose();
        wired.playbackController.dispose();
        await wired.session.dispose();
        await wired.db.close();
      });

      await wired.libraryController.initializeAndSync();
      await settlePlaybackAsync();

      expect(wired.libraryController.lastError, isNotNull);
      expect(wired.gateway.scanCalls, 1);
      expect(wired.session.loadQueueCount, 1);
      expect(wired.session.queueTrackIds, <String>['seed_2']);
      expect(wired.session.lastLoadAutoPlay, isFalse);
      expect(wired.playbackController.currentTrack?.id, 'seed_2');
    });
  });
}
