import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/artwork/artwork_cache_service.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/metadata_lookup/musicbrainz_lookup_client.dart';
import 'package:melodica/core/models/album_palette.dart';
import 'package:melodica/core/models/download_item.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/media_storage/media_storage_gateway.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/widgets/artwork_frame.dart';
import 'package:melodica/features/downloads/download_save_coordinator.dart';
import 'package:melodica/features/downloads/widgets/review_and_save_sheet.dart';
import 'package:melodica/features/library/track_catalog.dart';
import 'package:melodica/features/library/widgets/edit_track_info_sheet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Valid 1x1 transparent PNG bytes so [MemoryImage] decodes cleanly in widget tests.
final Uint8List _testPngBytes = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Fake [MusicBrainzLookupClient] returning deterministic matches and artwork.
class _FakeMusicBrainzLookupClient extends MusicBrainzLookupClient {
  _FakeMusicBrainzLookupClient({
    this.matches = const <MusicBrainzMatch>[],
    this.coverArtBytes,
    this.searchError,
  });

  final List<MusicBrainzMatch> matches;
  final Uint8List? coverArtBytes;
  final MetadataLookupException? searchError;
  String? lastTitleQuery;
  String? lastArtistQuery;

  @override
  Future<List<MusicBrainzMatch>> searchRecordings({
    required String title,
    String? artist,
    int limit = 5,
  }) async {
    lastTitleQuery = title;
    lastArtistQuery = artist;
    if (searchError != null) {
      throw searchError!;
    }
    return matches;
  }

  @override
  Future<Uint8List?> fetchCoverArt({
    String? releaseId,
    String? releaseGroupId,
    String? artworkUrl,
  }) async {
    return coverArtBytes;
  }
}

/// Minimal fake [MediaStorageGateway] for [DownloadSaveCoordinator] tests.
class _FakeMediaStorageGateway implements MediaStorageGateway {
  @override
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  }) async {
    return CommittedAudioFile(
      mediaStoreId: 42,
      contentUri: 'content://media/external/audio/media/42',
      filePath: '/storage/emulated/0/Music/Melodica/$desiredFileName',
      resolvedFileName: desiredFileName,
      dateAdded: DateTime.utc(2026, 1, 15),
      fileSizeBytes: 2048,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Wraps a trigger button in a themed [MaterialApp] for bottom-sheet tests.
Widget _buildSheetHarness({
  required void Function(BuildContext context) onOpen,
}) {
  return MaterialApp(
    theme: MelodicaTheme.light(),
    home: Scaffold(
      body: Builder(
        builder: (BuildContext context) {
          return Center(
            child: ElevatedButton(
              onPressed: () => onOpen(context),
              child: const Text('Open Sheet'),
            ),
          );
        },
      ),
    ),
  );
}

void main() {
  sqfliteFfiInit();

  group('ReviewAndSaveSheet MusicBrainz lookup', () {
    testWidgets(
      'Lookup Info populates fields, updates artwork preview, and passes artworkBytes on Save',
      (WidgetTester tester) async {
        final _FakeMusicBrainzLookupClient lookupClient =
            _FakeMusicBrainzLookupClient(
          matches: const <MusicBrainzMatch>[
            MusicBrainzMatch(
              recordingId: 'rec-1',
              title: 'Instant Crush',
              artist: 'Daft Punk feat. Julian Casablancas',
              album: 'Random Access Memories',
              releaseId: 'rel-1',
              releaseGroupId: 'rg-1',
              releaseDate: '2013-05-17',
            ),
          ],
          coverArtBytes: _testPngBytes,
        );

        String? savedTitle;
        String? savedArtist;
        String? savedAlbum;
        Uint8List? savedArtworkBytes;

        final DownloadItem item = DownloadItem(
          id: 'dl-1',
          url: 'https://example.com/instant_crush.mp3',
          suggestedFileName: 'instant_crush.mp3',
          title: 'instant crush',
          artist: '',
          album: '',
          status: DownloadStatus.readyToSave,
          progress: 1.0,
          bytesReceived: 1024,
          totalBytes: 1024,
          createdAt: DateTime(2026, 1, 1),
        );

        await tester.pumpWidget(
          _buildSheetHarness(
            onOpen: (BuildContext context) {
              unawaited(
                showReviewAndSaveSheet(
                  context: context,
                  item: item,
                  lookupClient: lookupClient,
                  onSave: ({
                    required String title,
                    required String artist,
                    required String album,
                    required String fileName,
                    Uint8List? artworkBytes,
                  }) async {
                    savedTitle = title;
                    savedArtist = artist;
                    savedAlbum = album;
                    savedArtworkBytes = artworkBytes;
                    return null;
                  },
                ),
              );
            },
          ),
        );

        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        expect(find.text('Lookup Info'), findsOneWidget);
        await tester.tap(find.text('Lookup Info'));
        await tester.pumpAndSettle();

        expect(lookupClient.lastTitleQuery, 'instant crush');
        expect(find.text('Instant Crush'), findsOneWidget);
        expect(
          find.text(
            'Daft Punk feat. Julian Casablancas - Random Access Memories - 2013',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Instant Crush'));
        await tester.pumpAndSettle();

        final ArtworkFrame frame = tester.widget<ArtworkFrame>(
          find.byType(ArtworkFrame),
        );
        expect(frame.imageProvider, isA<MemoryImage>());

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(savedTitle, 'Instant Crush');
        expect(savedArtist, 'Daft Punk feat. Julian Casablancas');
        expect(savedAlbum, 'Random Access Memories');
        expect(savedArtworkBytes, _testPngBytes);
      },
    );

    testWidgets('Cancel discards lookup edits and lookup errors render inline',
        (WidgetTester tester) async {
      final _FakeMusicBrainzLookupClient errorClient =
          _FakeMusicBrainzLookupClient(
        searchError: const MetadataLookupException(
          'Could not reach MusicBrainz. Please check your internet connection.',
        ),
      );

      bool didSave = false;

      final DownloadItem item = DownloadItem(
        id: 'dl-2',
        url: 'https://example.com/song.mp3',
        suggestedFileName: 'song.mp3',
        title: 'Song',
        status: DownloadStatus.readyToSave,
        progress: 1.0,
        bytesReceived: 1024,
        totalBytes: 1024,
        createdAt: DateTime(2026, 1, 1),
      );

      await tester.pumpWidget(
        _buildSheetHarness(
          onOpen: (BuildContext context) {
            unawaited(
              showReviewAndSaveSheet(
                context: context,
                item: item,
                lookupClient: errorClient,
                onSave: ({
                  required String title,
                  required String artist,
                  required String album,
                  required String fileName,
                  Uint8List? artworkBytes,
                }) async {
                  didSave = true;
                  return null;
                },
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lookup Info'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Could not reach MusicBrainz. Please check your internet connection.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(didSave, isFalse);
      expect(find.text('Review & Save'), findsNothing);
    });
  });

  group('EditTrackInfoSheet MusicBrainz lookup', () {
    testWidgets(
      'Lookup Info populates fields, updates artwork preview, and passes artworkBytes on Save',
      (WidgetTester tester) async {
        final _FakeMusicBrainzLookupClient lookupClient =
            _FakeMusicBrainzLookupClient(
          matches: const <MusicBrainzMatch>[
            MusicBrainzMatch(
              recordingId: 'rec-2',
              title: 'Starboy',
              artist: 'The Weeknd feat. Daft Punk',
              album: 'Starboy',
              releaseId: 'rel-2',
              releaseGroupId: 'rg-2',
              releaseDate: '2016-11-25',
            ),
          ],
          coverArtBytes: _testPngBytes,
        );

        String? savedTitle;
        String? savedArtist;
        String? savedAlbum;
        Uint8List? savedArtworkBytes;

        final Track track = Track(
          id: 'track-1',
          fileName: 'starboy.mp3',
          title: 'Starboy (Demo)',
          artist: 'The Weeknd',
          album: 'Unknown Album',
          duration: const Duration(minutes: 3, seconds: 50),
          dateAdded: DateTime(2026, 1, 1),
          fileSizeBytes: 5120,
        );

        await tester.pumpWidget(
          _buildSheetHarness(
            onOpen: (BuildContext context) {
              unawaited(
                showEditTrackInfoSheet(
                  context: context,
                  track: track,
                  lookupClient: lookupClient,
                  onSave: ({
                    required String title,
                    required String artist,
                    required String album,
                    Uint8List? artworkBytes,
                  }) async {
                    savedTitle = title;
                    savedArtist = artist;
                    savedAlbum = album;
                    savedArtworkBytes = artworkBytes;
                    return null;
                  },
                ),
              );
            },
          ),
        );

        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Lookup Info'));
        await tester.pumpAndSettle();

        expect(lookupClient.lastTitleQuery, 'Starboy (Demo)');
        expect(lookupClient.lastArtistQuery, 'The Weeknd');
        expect(find.text('Starboy'), findsOneWidget);

        await tester.tap(find.text('Starboy'));
        await tester.pumpAndSettle();

        final ArtworkFrame frame = tester.widget<ArtworkFrame>(
          find.byType(ArtworkFrame),
        );
        expect(frame.imageProvider, isA<MemoryImage>());

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(savedTitle, 'Starboy');
        expect(savedArtist, 'The Weeknd feat. Daft Punk');
        expect(savedAlbum, 'Starboy');
        expect(savedArtworkBytes, _testPngBytes);
      },
    );
  });

  group('Artwork persistence on save', () {
    late Directory tempDir;
    late MelodicaDatabase db;
    late TrackRepository trackRepository;
    late ArtworkCacheService artworkCacheService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('melodica_lookup_test_');
      db = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${tempDir.path}/melodica.db',
      );
      trackRepository = TrackRepository(db);
      artworkCacheService = ArtworkCacheService(
        cacheDirectoryProvider: () async => tempDir,
        imageProcessor: (
          Uint8List rawBytes, {
          required int maxDimension,
          required String label,
        }) async {
          return ProcessedArtwork(
            pngBytes: rawBytes,
            palette: const AlbumPalette(
              id: 'palette-lookup',
              label: 'Lookup Palette',
              primaryAccent: Color(0xFF336699),
              secondaryTint: Color(0xFF99CCFF),
              backdropStart: Color(0xFF112233),
              backdropEnd: Color(0xFF0A141E),
            ),
          );
        },
      );
    });

    tearDown(() async {
      await db.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'TrackCatalog.updateTrackMetadata caches lookup artwork and persists to SQLite',
      () async {
        final Track initial = Track(
          id: 'track-edit-1',
          fileName: 'song.mp3',
          title: 'Old Title',
          artist: 'Old Artist',
          album: 'Old Album',
          duration: const Duration(minutes: 3),
          dateAdded: DateTime.utc(2026, 1, 10),
          fileSizeBytes: 1000,
        );
        await trackRepository.upsertTrack(initial);

        final TrackCatalog catalog = TrackCatalog(
          tracks: <Track>[initial],
          trackRepository: trackRepository,
          artworkCacheService: artworkCacheService,
          onMutated: () {},
          onFailure: (_) {},
        );

        final Track? updated = await catalog.updateTrackMetadata(
          trackId: initial.id,
          title: 'New Title',
          artist: 'New Artist',
          album: 'New Album',
          artworkBytes: _testPngBytes,
        );

        expect(updated, isNotNull);
        expect(updated!.title, 'New Title');
        expect(updated.artist, 'New Artist');
        expect(updated.album, 'New Album');
        expect(updated.hasArtwork, isTrue);
        expect(updated.hasCustomMetadata, isTrue);
        expect(updated.artworkCachePath, isNotNull);
        expect(File(updated.artworkCachePath!).existsSync(), isTrue);
        expect(updated.paletteId, 'palette-lookup');

        final Track? fromDb = await trackRepository.getTrackById(initial.id);
        expect(fromDb, isNotNull);
        expect(fromDb!.artworkCachePath, updated.artworkCachePath);
        expect(fromDb.paletteId, 'palette-lookup');
        expect(fromDb.hasArtwork, isTrue);
        expect(fromDb.hasCustomMetadata, isTrue);
      },
    );

    test(
      'DownloadSaveCoordinator.commitToLibrary caches lookup artworkBytes on saved Track',
      () async {
        final File stagingFile = File('${tempDir.path}/staged_song.mp3');
        await stagingFile.writeAsBytes(<int>[1, 2, 3, 4]);

        final DownloadSaveCoordinator coordinator = DownloadSaveCoordinator(
          mediaStorageGateway: _FakeMediaStorageGateway(),
          trackRepository: trackRepository,
          artworkCacheService: artworkCacheService,
        );

        final DownloadItem item = DownloadItem(
          id: 'dl-save-1',
          url: 'https://example.com/staged_song.mp3',
          suggestedFileName: 'staged_song.mp3',
          stagingPath: stagingFile.path,
          status: DownloadStatus.readyToSave,
          progress: 1.0,
          bytesReceived: 4,
          totalBytes: 4,
          createdAt: DateTime.utc(2026, 1, 15),
        );

        final DownloadSaveResult result = await coordinator.commitToLibrary(
          item,
          title: 'Looked Up Title',
          artist: 'Looked Up Artist',
          album: 'Looked Up Album',
          fileName: 'staged_song.mp3',
          artworkBytes: _testPngBytes,
        );

        expect(result.isSuccess, isTrue);
        final List<Track> allTracks = await trackRepository.getAllTracks();
        expect(allTracks, hasLength(1));
        final Track saved = allTracks.single;
        expect(saved.title, 'Looked Up Title');
        expect(saved.artist, 'Looked Up Artist');
        expect(saved.album, 'Looked Up Album');
        expect(saved.hasArtwork, isTrue);
        expect(saved.hasCustomMetadata, isTrue);
        expect(saved.artworkCachePath, isNotNull);
        expect(File(saved.artworkCachePath!).existsSync(), isTrue);
        expect(saved.paletteId, 'palette-lookup');
      },
    );
  });
}
