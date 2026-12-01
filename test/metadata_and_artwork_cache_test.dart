import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/core/artwork/artwork_cache_service.dart';
import 'package:melodica/core/artwork/artwork_palette_extractor.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/fixtures/mock_fixtures.dart';
import 'package:melodica/core/models/album_palette.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/media_storage/media_storage_gateway.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/platform/metadata/android_metadata_service.dart';
import 'package:melodica/core/platform/metadata/metadata_models.dart';
import 'package:melodica/core/platform/metadata/metadata_service.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_models.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/mini_player.dart';
import 'package:melodica/features/player/widgets/now_playing_sheet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Generates a minimal valid RGBA PNG byte buffer in pure Dart without
/// touching `dart:ui` or the Skia raster thread.
Uint8List _createSolidPngBytes({
  required Color color,
  int width = 64,
  int height = 64,
}) {
  final int r = (color.r * 255.0).round() & 0xff;
  final int g = (color.g * 255.0).round() & 0xff;
  final int b = (color.b * 255.0).round() & 0xff;
  final int a = (color.a * 255.0).round() & 0xff;

  final int rowStride = 1 + width * 4;
  final Uint8List raw = Uint8List(rowStride * height);
  for (int y = 0; y < height; y++) {
    final int rowStart = y * rowStride;
    raw[rowStart] = 0; // Filter type 0 (None).
    for (int x = 0; x < width; x++) {
      final int px = rowStart + 1 + x * 4;
      raw[px] = r;
      raw[px + 1] = g;
      raw[px + 2] = b;
      raw[px + 3] = a;
    }
  }

  final BytesBuilder ihdr = BytesBuilder()
    ..add(_uint32be(width))
    ..add(_uint32be(height))
    ..addByte(8) // bit depth
    ..addByte(6) // color type RGBA
    ..addByte(0) // compression
    ..addByte(0) // filter
    ..addByte(0); // interlace

  final Uint8List idat = Uint8List.fromList(zlib.encode(raw));

  final BytesBuilder png = BytesBuilder()
    ..add(const <int>[137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_pngChunk('IHDR', ihdr.toBytes()))
    ..add(_pngChunk('IDAT', idat))
    ..add(_pngChunk('IEND', const <int>[]));
  return png.toBytes();
}

/// Encodes a 32-bit unsigned integer in big-endian byte order.
List<int> _uint32be(int value) => <int>[
      (value >> 24) & 0xff,
      (value >> 16) & 0xff,
      (value >> 8) & 0xff,
      value & 0xff,
    ];

/// Builds a PNG chunk with [type], [data], and its IEEE CRC-32 checksum.
Uint8List _pngChunk(String type, List<int> data) {
  final List<int> typeBytes = type.codeUnits;
  final BytesBuilder body = BytesBuilder()
    ..add(typeBytes)
    ..add(data);
  final Uint8List bodyBytes = body.toBytes();
  final int crc = _crc32(bodyBytes);
  final BytesBuilder chunk = BytesBuilder()
    ..add(_uint32be(data.length))
    ..add(bodyBytes)
    ..add(_uint32be(crc));
  return chunk.toBytes();
}

/// Computes the standard IEEE 802.3 CRC-32 checksum over [bytes].
int _crc32(List<int> bytes) {
  int crc = 0xffffffff;
  for (final int byte in bytes) {
    crc ^= byte;
    for (int i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xedb88320 : (crc >>> 1);
    }
  }
  return crc ^ 0xffffffff;
}

/// In-memory [MediaStorageGateway] fake for deterministic sync and UI tests.
class _FakeMediaStorageGateway implements MediaStorageGateway {
  /// Creates a [_FakeMediaStorageGateway] backed by [files].
  _FakeMediaStorageGateway(this.files);

  /// Mutable list of scanned audio files returned by [scanWatchedFolder].
  final List<ScannedAudioFile> files;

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
      List<ScannedAudioFile>.unmodifiable(files);

  @override
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<bool> deleteFile({
    int? mediaStoreId,
    String? contentUri,
    String? filePath,
  }) async =>
      true;

  @override
  Future<List<PickedLocalAudioFile>> pickLocalAudioFiles() async =>
      const <PickedLocalAudioFile>[];

  @override
  Future<LocalAudioImportResult> importPickedAudioFiles({
    required List<String> sourceUris,
    required bool deleteSourcesAfterImport,
  }) {
    throw UnimplementedError();
  }
}

/// Map-backed [MetadataService] fake keyed by file path or content URI.
class _MapMetadataService implements MetadataService {
  /// Creates a [_MapMetadataService] serving entries from [byPath].
  _MapMetadataService(this.byPath);

  /// Lookup table of embedded metadata by file path or content URI.
  final Map<String, ExtractedAudioMetadata> byPath;

  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) async {
    return byPath[filePath ?? contentUri] ?? ExtractedAudioMetadata.empty;
  }

  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async =>
      false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('AndroidMetadataService', () {
    const MethodChannel channel = MethodChannel('test/melodica_metadata');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('parses embedded tags, slash-delimited numbers, duration, and art',
        () async {
      final Uint8List artBytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        expect(call.method, 'readMetadata');
        return <String, Object?>{
          'title': '  Midnight Echoes ',
          'artist': 'Guest Singer',
          'albumArtist': 'Klara Lindqvist',
          'album': 'Northern Lights',
          'trackNumber': '3/12',
          'discNumber': '2/2',
          'durationMs': 245000,
          'artworkBytes': artBytes,
          'artworkMimeType': 'image/png',
        };
      });

      final AndroidMetadataService service =
          AndroidMetadataService(channel: channel);
      final ExtractedAudioMetadata meta = await service.readMetadata(
        filePath: '/storage/emulated/0/Music/Melodica/song.flac',
      );

      expect(meta.title, 'Midnight Echoes');
      expect(meta.artist, 'Guest Singer');
      expect(meta.albumArtist, 'Klara Lindqvist');
      expect(meta.album, 'Northern Lights');
      expect(meta.trackNumber, 3);
      expect(meta.discNumber, 2);
      expect(meta.duration, const Duration(milliseconds: 245000));
      expect(meta.artworkBytes, artBytes);
      expect(meta.artworkMimeType, 'image/png');
      expect(meta.hasArtwork, isTrue);
    });

    test('returns empty metadata on missing input or platform error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        throw PlatformException(code: 'UNREADABLE', message: 'Bad header');
      });

      final AndroidMetadataService service =
          AndroidMetadataService(channel: channel);

      final ExtractedAudioMetadata noSource = await service.readMetadata();
      expect(noSource.title, isNull);
      expect(noSource.hasArtwork, isFalse);

      final ExtractedAudioMetadata failed = await service.readMetadata(
        contentUri: 'content://media/external/audio/media/99',
      );
      expect(failed.title, isNull);
      expect(failed.hasArtwork, isFalse);
    });
  });

  group('ArtworkPaletteExtractor & AlbumPalette encoding', () {
    test('extracts contrast-safe palette and round-trips via paletteById', () {
      const int width = 16;
      const int height = 16;
      final Uint8List rgba = Uint8List(width * height * 4);

      for (int i = 0; i < width * height; i++) {
        final int offset = i * 4;
        rgba[offset] = 30;
        rgba[offset + 1] = 110;
        rgba[offset + 2] = 220;
        rgba[offset + 3] = 255;
      }

      final AlbumPalette palette = ArtworkPaletteExtractor.extractFromRgba(
        rgbaBytes: rgba,
        width: width,
        height: height,
        label: 'Blue Horizon',
      );

      expect(palette.id, startsWith('pal_v1_'));
      expect(
        ArtworkPaletteExtractor.contrastRatio(
          palette.primaryAccent,
          palette.backdropStart,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        ArtworkPaletteExtractor.contrastRatio(
          palette.primaryAccent,
          palette.backdropEnd,
        ),
        greaterThanOrEqualTo(4.5),
      );

      final AlbumPalette resolved = MockFixtures.paletteById(palette.id);
      expect(resolved.id, palette.id);
      expect(resolved.primaryAccent, palette.primaryAccent);
      expect(resolved.backdropStart, palette.backdropStart);
      expect(resolved.backdropEnd, palette.backdropEnd);
    });
  });

  group('ArtworkCacheService', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('melodica_art_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('downscales artwork, deduplicates by hash, and extracts palette',
        () async {
      final Uint8List pngBytes = _createSolidPngBytes(
        color: const Color(0xFFE04868),
        width: 120,
        height: 120,
      );

      final ArtworkCacheService cacheService = ArtworkCacheService(
        cacheDirectoryProvider: () async => tempDir,
        maxDimension: 64,
      );

      final CachedArtworkResult? first =
          await cacheService.cacheArtworkAndExtractPalette(
        pngBytes,
        label: 'Crimson',
      );
      final CachedArtworkResult? second =
          await cacheService.cacheArtworkAndExtractPalette(
        pngBytes,
        label: 'Crimson',
      );

      expect(first, isNotNull);
      expect(second, isNotNull);
      expect(first!.cachePath, second!.cachePath);
      expect(File(first.cachePath).existsSync(), isTrue);
      expect(first.palette, isNotNull);
      expect(first.palette!.id, startsWith('pal_v1_'));

      final List<FileSystemEntity> files = Directory(
        '${tempDir.path}/${ArtworkCacheService.cacheSubdirectory}',
      ).listSync();
      expect(files.length, 1);
    });

    test('returns null for corrupt or empty artwork bytes', () async {
      final ArtworkCacheService cacheService = ArtworkCacheService(
        cacheDirectoryProvider: () async => tempDir,
      );

      expect(
        await cacheService.cacheArtworkAndExtractPalette(Uint8List(0)),
        isNull,
      );
      expect(
        await cacheService.cacheArtworkAndExtractPalette(
          Uint8List.fromList(<int>[0, 1, 2, 3, 4]),
        ),
        isNull,
      );
    });
  });

  group('Live SQLite Library integration', () {
    testWidgets(
        'syncs real metadata, caches artwork, renders live Library, Artist '
        'Detail, Album Detail, and empty state', (WidgetTester tester) async {
      final Uint8List coverBytes = _createSolidPngBytes(
        color: const Color(0xFF3E8E7E),
        width: 80,
        height: 80,
      );

      final List<ScannedAudioFile> files = <ScannedAudioFile>[
        ScannedAudioFile(
          mediaStoreId: 1,
          fileName: 'disc2_track1.flac',
          filePath: '/music/disc2_track1.flac',
          fileSizeBytes: 1024,
          dateAdded: DateTime(2026, 11, 20),
        ),
        ScannedAudioFile(
          mediaStoreId: 2,
          fileName: 'disc1_track2.mp3',
          filePath: '/music/disc1_track2.mp3',
          fileSizeBytes: 2048,
          dateAdded: DateTime(2026, 11, 21),
        ),
        ScannedAudioFile(
          mediaStoreId: 3,
          fileName: 'loose_single.opus',
          filePath: '/music/loose_single.opus',
          fileSizeBytes: 512,
          dateAdded: DateTime(2026, 11, 22),
        ),
        ScannedAudioFile(
          mediaStoreId: 4,
          fileName: 'untagged_demo.wav',
          filePath: '/music/untagged_demo.wav',
          fileSizeBytes: 4096,
          dateAdded: DateTime(2026, 11, 23),
        ),
      ];

      final _FakeMediaStorageGateway gateway = _FakeMediaStorageGateway(files);
      final _MapMetadataService metadataService = _MapMetadataService(
        <String, ExtractedAudioMetadata>{
          '/music/disc2_track1.flac': ExtractedAudioMetadata(
            title: 'Disc Two Opener',
            artist: 'Guest Vocalist',
            albumArtist: 'Aoi Takahashi',
            album: 'Glass Garden',
            discNumber: 2,
            trackNumber: 1,
            duration: const Duration(minutes: 4, seconds: 10),
            artworkBytes: coverBytes,
          ),
          '/music/disc1_track2.mp3': ExtractedAudioMetadata(
            title: 'Disc One Second',
            artist: 'Aoi Takahashi',
            albumArtist: 'Aoi Takahashi',
            album: 'Glass Garden',
            discNumber: 1,
            trackNumber: 2,
            duration: const Duration(minutes: 3, seconds: 20),
            artworkBytes: coverBytes,
          ),
          '/music/loose_single.opus': const ExtractedAudioMetadata(
            title: 'Harbor Mist',
            artist: 'Aoi Takahashi',
            duration: Duration(minutes: 2, seconds: 50),
          ),
          '/music/untagged_demo.wav': ExtractedAudioMetadata.empty,
        },
      );

      late Directory tempDir;
      late MelodicaDatabase database;
      late TrackRepository trackRepository;
      late PlaylistRepository playlistRepository;
      late LibraryController libraryController;
      late MockPlaybackController playbackController;
      late List<Track> synced;

      await tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('melodica_live_lib_');
        database = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: '${tempDir.path}/melodica.db',
        );
        trackRepository = TrackRepository(database);
        playlistRepository = PlaylistRepository(database);

        final ArtworkCacheService cacheService = ArtworkCacheService(
          cacheDirectoryProvider: () async => tempDir,
          imageProcessor: (
            Uint8List rawBytes, {
            required int maxDimension,
            required String label,
          }) async {
            final String paletteId = AlbumPalette.encodeColors(
              primaryAccent: const Color(0xFF4CD2B5),
              secondaryTint: const Color(0xFF2D7A6B),
              backdropStart: const Color(0xFF102420),
              backdropEnd: const Color(0xFF07100E),
            );
            return ProcessedArtwork(
              pngBytes: rawBytes,
              palette: AlbumPalette(
                id: paletteId,
                label: label,
                primaryAccent: const Color(0xFF4CD2B5),
                secondaryTint: const Color(0xFF2D7A6B),
                backdropStart: const Color(0xFF102420),
                backdropEnd: const Color(0xFF07100E),
              ),
            );
          },
        );

        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
          metadataService: metadataService,
          artworkCacheService: cacheService,
        );
        playbackController = MockPlaybackController(
          tracks: const <Track>[],
          playlists: const <Playlist>[],
          trackRepository: trackRepository,
          initialState: const PlaybackQueueState(
            currentTrackId: null,
            queueTrackIds: <String>[],
            position: Duration.zero,
            isPlaying: false,
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
          ),
        );
        libraryController = LibraryController(
          mediaStorageGateway: gateway,
          syncService: syncService,
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
          playbackController: playbackController,
        );

        await libraryController.initializeAndSync();
        synced = await trackRepository.getAllTracks();
      });

      expect(synced.length, 4);

      final Track untagged = synced.firstWhere(
        (Track t) => t.fileName == 'untagged_demo.wav',
      );
      expect(untagged.title, 'untagged_demo');
      expect(untagged.artist, 'Unknown Artist');
      expect(untagged.album, 'Unknown Album');
      expect(untagged.hasArtwork, isFalse);

      final Track flac = synced.firstWhere(
        (Track t) => t.fileName == 'disc2_track1.flac',
      );
      expect(flac.artworkCachePath, isNotNull);
      expect(flac.paletteId, startsWith('pal_v1_'));

      await tester.pumpWidget(
        MelodicaApp(
          playbackController: playbackController,
          libraryController: libraryController,
        ),
      );
      await tester.pumpAndSettle();

      // Artists segment: Aoi Takahashi (grouped by albumArtist) + Unknown Artist.
      expect(find.text('Aoi Takahashi'), findsAtLeastNWidgets(1));
      expect(find.text('Unknown Artist'), findsAtLeastNWidgets(1));

      // Open Artist Detail for Aoi Takahashi: Albums at top, All Songs below.
      await tester.tap(find.text('Aoi Takahashi').last);
      await tester.pumpAndSettle();

      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('Glass Garden'), findsOneWidget);
      expect(find.text('All Songs'), findsOneWidget);
      expect(find.text('Harbor Mist'), findsOneWidget);
      expect(find.text('untagged_demo'), findsNothing);

      // Open Album Detail for Glass Garden: disc 1 track 2 before disc 2 track 1.
      await tester.tap(find.text('Glass Garden'));
      await tester.pumpAndSettle();

      final double discOneY = tester.getTopLeft(find.text('Disc One Second')).dy;
      final double discTwoY = tester.getTopLeft(find.text('Disc Two Opener')).dy;
      expect(discOneY, lessThan(discTwoY));

      // Removing all files displays the empty Music/Melodica/ state.
      gateway.files.clear();
      await tester.runAsync(() async {
        await libraryController.rescanLibrary();
      });
      await tester.pumpAndSettle();

      // Pop back to Library root to inspect empty state.
      await tester.tap(find.byIcon(Ionicons.arrowBack));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Ionicons.arrowBack));
      await tester.pumpAndSettle();

      expect(find.text('Music/Melodica/ is empty'), findsWidgets);

      playbackController.dispose();
      libraryController.dispose();
      await tester.runAsync(() async {
        await database.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
    });

    testWidgets(
        'extracted pal_v1_ palette dynamically tints MiniPlayer and '
        'NowPlayingSheet', (WidgetTester tester) async {
      final String extractedId = AlbumPalette.encodeColors(
        primaryAccent: const Color(0xFF4CD2B5),
        secondaryTint: const Color(0xFF2D7A6B),
        backdropStart: const Color(0xFF102420),
        backdropEnd: const Color(0xFF07100E),
      );
      final Track track = Track(
        id: 'trk_live_pal',
        fileName: 'harbor.flac',
        title: 'Harbor Glow',
        artist: 'Aoi Takahashi',
        album: 'Glass Garden',
        duration: const Duration(minutes: 3, seconds: 42),
        dateAdded: DateTime(2026, 11, 25),
        paletteId: extractedId,
        hasArtwork: true,
      );
      final MockPlaybackController playbackController = MockPlaybackController(
        tracks: <Track>[track],
        playlists: const <Playlist>[],
        initialState: const PlaybackQueueState(
          currentTrackId: 'trk_live_pal',
          queueTrackIds: <String>['trk_live_pal'],
          position: Duration(seconds: 45),
          isPlaying: true,
          isShuffleEnabled: false,
          repeatMode: PlaybackRepeatMode.off,
        ),
      );

      await tester.pumpWidget(
        MelodicaApp(playbackController: playbackController),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(playbackController.currentPalette.id, extractedId);
      expect(
        playbackController.currentPalette.primaryAccent,
        const Color(0xFF4CD2B5),
      );

      await tester.tap(find.byType(MiniPlayer));
      await tester.pumpAndSettle();

      expect(find.byType(NowPlayingSheet), findsOneWidget);
      expect(find.text('Harbor Glow'), findsWidgets);

      playbackController.dispose();
    });
  });

  group('Review fixes & edge cases', () {
    test(
        'ArtworkPaletteExtractor samples 512x512 2D grid without column '
        'aliasing and keeps monochrome covers neutral', () {
      // 512x512 image where columns x=0 and x=256 are pure black, and all
      // other 510 columns are vivid emerald green.
      const int size = 512;
      final Uint8List asymmetric = Uint8List(size * size * 4);
      for (int y = 0; y < size; y++) {
        for (int x = 0; x < size; x++) {
          final int offset = (y * size + x) * 4;
          if (x == 0 || x == 256) {
            asymmetric[offset] = 0;
            asymmetric[offset + 1] = 0;
            asymmetric[offset + 2] = 0;
          } else {
            asymmetric[offset] = 24;
            asymmetric[offset + 1] = 190;
            asymmetric[offset + 2] = 120;
          }
          asymmetric[offset + 3] = 255;
        }
      }

      final AlbumPalette emerald = ArtworkPaletteExtractor.extractFromRgba(
        rgbaBytes: asymmetric,
        width: size,
        height: size,
        label: 'Asymmetric 512',
      );
      final HSLColor accentHsl = HSLColor.fromColor(emerald.primaryAccent);
      expect(accentHsl.saturation, greaterThan(0.35));
      expect(accentHsl.hue, inInclusiveRange(120.0, 175.0));

      // Pure grayscale 64x64 image should remain neutral (no maroon/red tint).
      const int graySize = 64;
      final Uint8List grayscale = Uint8List(graySize * graySize * 4);
      for (int i = 0; i < graySize * graySize; i++) {
        final int offset = i * 4;
        grayscale[offset] = 128;
        grayscale[offset + 1] = 128;
        grayscale[offset + 2] = 128;
        grayscale[offset + 3] = 255;
      }

      final AlbumPalette mono = ArtworkPaletteExtractor.extractFromRgba(
        rgbaBytes: grayscale,
        width: graySize,
        height: graySize,
        label: 'Monochrome',
      );
      expect(HSLColor.fromColor(mono.backdropStart).saturation, 0.0);
      expect(HSLColor.fromColor(mono.backdropEnd).saturation, 0.0);
      expect(HSLColor.fromColor(mono.primaryAccent).saturation, 0.0);
    });

    test(
        'ArtworkCacheService cold disk-cache hit and 0-byte corrupt file '
        'recovery', () async {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('melodica_cold_cache_');
      try {
        final Uint8List pngBytes = _createSolidPngBytes(
          color: const Color(0xFF4C8DFF),
          width: 64,
          height: 64,
        );

        final ArtworkCacheService writer = ArtworkCacheService(
          cacheDirectoryProvider: () async => tempDir,
        );
        final CachedArtworkResult? written =
            await writer.cacheArtworkAndExtractPalette(pngBytes, label: 'Blue');
        expect(written, isNotNull);
        expect(written!.palette, isNotNull);

        // Cold disk-cache hit from a brand-new service instance.
        final ArtworkCacheService coldReader = ArtworkCacheService(
          cacheDirectoryProvider: () async => tempDir,
        );
        final CachedArtworkResult? coldHit = await coldReader
            .cacheArtworkAndExtractPalette(pngBytes, label: 'Blue');
        expect(coldHit, isNotNull);
        expect(coldHit!.cachePath, written.cachePath);
        expect(coldHit.palette, isNotNull);
        expect(coldHit.palette!.id, written.palette!.id);

        // Truncate cache file to 0 bytes and verify self-healing recovery.
        await File(written.cachePath).writeAsBytes(const <int>[]);
        final ArtworkCacheService healer = ArtworkCacheService(
          cacheDirectoryProvider: () async => tempDir,
        );
        final CachedArtworkResult? healed =
            await healer.cacheArtworkAndExtractPalette(pngBytes, label: 'Blue');
        expect(healed, isNotNull);
        expect(healed!.palette, isNotNull);
        expect(await File(healed.cachePath).length(), greaterThan(0));
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test(
        'LibrarySyncService clears stale artwork on removal/corrupt bytes and '
        're-caches evicted files', () async {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('melodica_sync_art_');
      final MelodicaDatabase database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${tempDir.path}/melodica.db',
      );
      try {
        final TrackRepository trackRepository = TrackRepository(database);
        final Uint8List validPng = _createSolidPngBytes(
          color: const Color(0xFFE07A5F),
          width: 48,
          height: 48,
        );
        final _FakeMediaStorageGateway gateway = _FakeMediaStorageGateway(
          <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 10,
              fileName: 'sunset.mp3',
              filePath: '/music/sunset.mp3',
              fileSizeBytes: 1000,
              dateAdded: DateTime(2026, 11, 20),
            ),
          ],
        );
        final Map<String, ExtractedAudioMetadata> metaMap =
            <String, ExtractedAudioMetadata>{
          '/music/sunset.mp3': ExtractedAudioMetadata(
            title: 'Sunset',
            artist: 'Artist A',
            album: 'Album A',
            artworkBytes: validPng,
          ),
        };
        final ArtworkCacheService cacheService = ArtworkCacheService(
          cacheDirectoryProvider: () async => tempDir,
        );
        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
          metadataService: _MapMetadataService(metaMap),
          artworkCacheService: cacheService,
        );

        final LibrarySyncResult initial = await syncService.sync();
        expect(initial.tracks.single.hasArtwork, isTrue);
        final String initialPath = initial.tracks.single.artworkCachePath!;
        expect(File(initialPath).existsSync(), isTrue);

        // Simulate OS cache eviction without changing audio file metadata.
        await File(initialPath).delete();
        final LibrarySyncResult healed = await syncService.sync();
        expect(healed.updatedCount, 1);
        expect(healed.tracks.single.hasArtwork, isTrue);
        expect(File(healed.tracks.single.artworkCachePath!).existsSync(), isTrue);

        // Replace embedded artwork with corrupt bytes and bump fileSizeBytes.
        gateway.files[0] = ScannedAudioFile(
          mediaStoreId: 10,
          fileName: 'sunset.mp3',
          filePath: '/music/sunset.mp3',
          fileSizeBytes: 1001,
          dateAdded: DateTime(2026, 11, 20),
        );
        metaMap['/music/sunset.mp3'] = ExtractedAudioMetadata(
          title: 'Sunset',
          artist: 'Artist A',
          album: 'Album A',
          artworkBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
        );

        final LibrarySyncResult afterCorrupt = await syncService.sync();
        expect(afterCorrupt.tracks.single.hasArtwork, isFalse);
        expect(afterCorrupt.tracks.single.artworkCachePath, isNull);
        expect(afterCorrupt.tracks.single.paletteId, isNull);
      } finally {
        await database.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test(
        'LibraryController.loadTracks switches SQLite sort order and preserves '
        'in-memory user playlists', () async {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('melodica_sort_playlists_');
      final MelodicaDatabase database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: '${tempDir.path}/melodica.db',
      );
      try {
        final TrackRepository trackRepository = TrackRepository(database);
        final PlaylistRepository playlistRepository =
            PlaylistRepository(database);

        await trackRepository.upsertTracks(<Track>[
          Track(
            id: 't_z',
            fileName: 'z.mp3',
            title: 'Zebra',
            artist: 'Beta',
            album: 'Alb',
            duration: const Duration(minutes: 2),
            dateAdded: DateTime(2026, 11, 25),
          ),
          Track(
            id: 't_a',
            fileName: 'a.mp3',
            title: 'Alpha',
            artist: 'Charlie',
            album: 'Alb',
            duration: const Duration(minutes: 2),
            dateAdded: DateTime(2026, 11, 20),
          ),
        ]);

        final MockPlaybackController playbackController =
            MockPlaybackController(
          tracks: const <Track>[],
          playlists: const <Playlist>[],
          trackRepository: trackRepository,
        );
        final LibraryController libraryController = LibraryController(
          mediaStorageGateway: _FakeMediaStorageGateway(const <ScannedAudioFile>[]),
          syncService: LibrarySyncService(
            mediaStorageGateway:
                _FakeMediaStorageGateway(const <ScannedAudioFile>[]),
            trackRepository: trackRepository,
          ),
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
          playbackController: playbackController,
        );

        await libraryController.loadTracks(sortOrder: SongSortOrder.titleAsc);
        expect(
          playbackController.tracks.map((Track t) => t.title).toList(),
          <String>['Alpha', 'Zebra'],
        );

        // Create an in-memory user playlist, then switch sort order.
        await playbackController.catalog.createPlaylist('Roadtrip');
        expect(playbackController.catalog.userPlaylists.length, 1);

        await libraryController.loadTracks(
          sortOrder: SongSortOrder.recentlyAdded,
        );
        expect(
          playbackController.tracks.map((Track t) => t.title).toList(),
          <String>['Zebra', 'Alpha'],
        );
        expect(playbackController.catalog.userPlaylists.length, 1);
        expect(
          playbackController.catalog.userPlaylists.first.name,
          'Roadtrip',
        );

        await libraryController.loadTracks(sortOrder: SongSortOrder.artist);
        expect(
          playbackController.tracks.map((Track t) => t.artist).toList(),
          <String>['Beta', 'Charlie'],
        );
        expect(playbackController.catalog.userPlaylists.length, 1);

        libraryController.dispose();
        playbackController.dispose();
      } finally {
        await database.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
