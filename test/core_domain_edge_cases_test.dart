import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/melodica_schema.dart';
import 'package:melodica/core/database/playback_state_repository.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/car_media_browse_catalog.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/platform/metadata/metadata_models.dart';
import 'package:melodica/core/platform/metadata/metadata_service.dart';
import 'package:melodica/features/downloads/download_title_formatter.dart';
import 'package:melodica/features/library/library_models.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/fake_media_storage_gateway.dart';

/// Builds a deterministic [Track] fixture for domain unit tests.
Track _track({
  required String id,
  required String title,
  String artist = 'Aurora Vale',
  String? albumArtist,
  String album = 'Midnight Horizon',
  String? fileName,
  int? trackNumber,
  int? discNumber,
  Duration duration = const Duration(minutes: 3, seconds: 30),
  DateTime? dateAdded,
  DateTime? lastPlayedAt,
  bool isFavorite = false,
}) {
  return Track(
    id: id,
    fileName: fileName ?? '$id.mp3',
    title: title,
    artist: artist,
    albumArtist: albumArtist,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    duration: duration,
    dateAdded: dateAdded ?? DateTime.utc(2026, 11, 1),
    lastPlayedAt: lastPlayedAt,
    isFavorite: isFavorite,
  );
}

/// Map-backed [MetadataService] fake keyed by content URI or file path.
class _MapMetadataService implements MetadataService {
  /// Creates a [_MapMetadataService] backed by [entries].
  const _MapMetadataService(this.entries);

  /// Lookup table of embedded metadata by content URI or file path.
  final Map<String, ExtractedAudioMetadata> entries;

  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) async {
    return entries[contentUri] ??
        entries[filePath] ??
        ExtractedAudioMetadata.empty;
  }

  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async => false;
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('Metadata grouping & fallback rules', () {
    test(
      'Track.effectiveAlbumArtist prefers non-empty albumArtist and falls back to artist',
      () {
        final Track withAlbumArtist = _track(
          id: 't1',
          title: 'Duet',
          artist: 'Guest Vocalist',
          albumArtist: '  Klara Lindqvist  ',
        );
        final Track withNullAlbumArtist = _track(
          id: 't2',
          title: 'Solo',
          artist: 'Klara Lindqvist',
          albumArtist: null,
        );
        final Track withBlankAlbumArtist = _track(
          id: 't3',
          title: 'Acoustic',
          artist: 'Mateo Alvarez',
          albumArtist: '   ',
        );

        expect(withAlbumArtist.effectiveAlbumArtist, 'Klara Lindqvist');
        expect(withNullAlbumArtist.effectiveAlbumArtist, 'Klara Lindqvist');
        expect(withBlankAlbumArtist.effectiveAlbumArtist, 'Mateo Alvarez');
      },
    );

    test(
      'groups featured-artist collaborations under shared albumArtist and keeps separate artists when albumArtist is absent',
      () {
        final List<Track> tracks = <Track>[
          _track(
            id: 't1',
            title: 'Opening',
            artist: 'Aurora feat. Sol',
            albumArtist: 'Aurora',
            album: 'Solstice',
            trackNumber: 1,
          ),
          _track(
            id: 't2',
            title: 'Interlude',
            artist: 'Aurora feat. Kaito',
            albumArtist: 'Aurora',
            album: 'Solstice',
            trackNumber: 2,
          ),
          _track(
            id: 't3',
            title: 'Independent',
            artist: 'Guest Soloist',
            albumArtist: null,
            album: 'Solo EP',
            trackNumber: 1,
          ),
        ];

        final List<ArtistSummary> artists = LibraryCatalog.groupArtists(tracks);

        expect(
          artists.map((ArtistSummary a) => a.name).toList(),
          <String>['Aurora', 'Guest Soloist'],
        );
        expect(artists.first.albums.single.title, 'Solstice');
        expect(artists.first.albums.single.tracks.length, 2);
        expect(artists.last.albums.single.title, 'Solo EP');
      },
    );

    test(
      'orders multi-disc album tracks by disc, track number, and alphabetical title fallback',
      () {
        final List<Track> tracks = <Track>[
          _track(
            id: 'd2_t1',
            title: 'Disc Two Opener',
            album: 'Anthology',
            discNumber: 2,
            trackNumber: 1,
          ),
          _track(
            id: 'd1_unnumbered_z',
            title: 'Zeta Bonus',
            album: 'Anthology',
            discNumber: 1,
            trackNumber: null,
          ),
          _track(
            id: 'd1_unnumbered_a',
            title: 'Alpha Bonus',
            album: 'Anthology',
            discNumber: null,
            trackNumber: null,
          ),
          _track(
            id: 'd1_t2',
            title: 'Second Song',
            album: 'Anthology',
            discNumber: null,
            trackNumber: 2,
          ),
          _track(
            id: 'd1_t1',
            title: 'First Song',
            album: 'Anthology',
            discNumber: 1,
            trackNumber: 1,
          ),
        ];

        final AlbumSummary album = LibraryCatalog.groupAlbums(tracks).single;

        expect(
          album.tracks.map((Track t) => t.id).toList(),
          <String>[
            'd1_t1',
            'd1_t2',
            'd1_unnumbered_a',
            'd1_unnumbered_z',
            'd2_t1',
          ],
        );
      },
    );

    test(
      'treats empty, whitespace, and case-insensitive Unknown Album as loose singles',
      () {
        final List<Track> tracks = <Track>[
          _track(id: 's1', title: 'Blank Album', album: '   '),
          _track(id: 's2', title: 'Lowercase Unknown', album: 'unknown album'),
          _track(id: 's3', title: 'Empty Album', album: ''),
          _track(id: 'a1', title: 'Named Track', album: 'Named Album'),
        ];

        final List<AlbumSummary> albums = LibraryCatalog.groupAlbums(tracks);
        final ArtistSummary artist = LibraryCatalog.groupArtists(tracks).single;

        expect(albums.map((AlbumSummary a) => a.title).toList(), <String>[
          'Named Album',
        ]);
        expect(artist.looseSongs.length, 3);
        expect(artist.allSongs.length, 4);
        expect(artist.allSongs.first.id, 'a1');
      },
    );

    test(
      'LibrarySyncService falls back to multi-dot/extensionless filenames and Unknown Artist/Album for blank tags',
      () async {
        final MelodicaDatabase db = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        addTearDown(db.close);
        final TrackRepository trackRepository = TrackRepository(db);

        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          files: <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 1,
              contentUri: 'content://media/external/audio/media/1',
              fileName: 'my.song.v2.flac',
              fileSizeBytes: 1024,
              dateAdded: DateTime.utc(2026, 11, 20),
            ),
            ScannedAudioFile(
              mediaStoreId: 2,
              contentUri: 'content://media/external/audio/media/2',
              fileName: 'raw_voice_memo',
              fileSizeBytes: 512,
              dateAdded: DateTime.utc(2026, 11, 21),
            ),
          ],
        );
        final _MapMetadataService metadata = _MapMetadataService(
          <String, ExtractedAudioMetadata>{
            'content://media/external/audio/media/1':
                const ExtractedAudioMetadata(
                  title: '   ',
                  artist: '  ',
                  album: '',
                ),
            'content://media/external/audio/media/2':
                ExtractedAudioMetadata.empty,
          },
        );

        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
          metadataService: metadata,
        );

        await syncService.sync();

        final Track first = (await trackRepository.getTrackById('ms_1'))!;
        final Track second = (await trackRepository.getTrackById('ms_2'))!;

        expect(first.title, 'my.song.v2');
        expect(first.artist, 'Unknown Artist');
        expect(first.album, 'Unknown Album');
        expect(second.title, 'raw_voice_memo');
        expect(second.artist, 'Unknown Artist');
        expect(second.album, 'Unknown Album');
      },
    );
  });

  group('Duplicate filename collision resolver & sanitization', () {
    test(
      'sanitizeDownloadFileName strips illegal characters, control bytes, and invalid dot names',
      () {
        expect(
          sanitizeDownloadFileName('dir/sub\\song:1*?"<>|\x00\x1F.mp3'),
          'dir_sub_song_1________.mp3',
        );
        expect(
          sanitizeDownloadFileName('   ...leading and trailing...   .flac'),
          'leading and trailing.flac',
        );
        expect(
          sanitizeDownloadFileName('   ', fallback: 'custom.ogg'),
          'custom.ogg',
        );
        expect(
          sanitizeDownloadFileName('.', fallback: 'custom.ogg'),
          'custom.ogg',
        );
        expect(
          sanitizeDownloadFileName('..', fallback: 'custom.ogg'),
          'custom.ogg',
        );
      },
    );

    test(
      'resolveUniqueDownloadFileName appends incremental suffixes case-insensitively',
      () {
        expect(
          resolveUniqueDownloadFileName(
            'track.mp3',
            existingFileNames: const <String>[],
          ),
          'track.mp3',
        );
        expect(
          resolveUniqueDownloadFileName(
            'track.mp3',
            existingFileNames: const <String>['TRACK.MP3'],
          ),
          'track (1).mp3',
        );
        expect(
          resolveUniqueDownloadFileName(
            'track.mp3',
            existingFileNames: const <String>[
              'track.mp3',
              'track (1).mp3',
              'TRACK (2).MP3',
            ],
          ),
          'track (3).mp3',
        );
        // Fills the lowest available suffix slot when a gap exists.
        expect(
          resolveUniqueDownloadFileName(
            'track.mp3',
            existingFileNames: const <String>['track.mp3', 'track (2).mp3'],
          ),
          'track (1).mp3',
        );
      },
    );

    test(
      'resolveUniqueDownloadFileName preserves multi-dot extensions, handles extensionless names, and sanitizes before collision check',
      () {
        expect(
          resolveUniqueDownloadFileName(
            'archive.tar.flac',
            existingFileNames: const <String>['archive.tar.flac'],
          ),
          'archive.tar (1).flac',
        );
        expect(
          resolveUniqueDownloadFileName(
            'voice_memo',
            existingFileNames: const <String>['voice_memo'],
          ),
          'voice_memo (1)',
        );
        expect(
          resolveUniqueDownloadFileName(
            'track:.mp3',
            existingFileNames: const <String>['track_.mp3'],
          ),
          'track_ (1).mp3',
        );
      },
    );
  });

  group('Playlist reordering & stale-track cleanup edge cases', () {
    late MelodicaDatabase db;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;

    setUp(() async {
      db = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      trackRepository = TrackRepository(db);
      playlistRepository = PlaylistRepository(db);

      await trackRepository.upsertTracks(<Track>[
        _track(id: 'trk_1', title: 'One'),
        _track(id: 'trk_2', title: 'Two'),
        _track(id: 'trk_3', title: 'Three'),
      ]);
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'reorderPlaylistTracks handles upward moves, downward moves, no-ops, and out-of-bounds indices',
      () async {
        await playlistRepository.createPlaylist(
          id: 'pl_order',
          name: 'Order Check',
          initialTrackIds: const <String>['trk_1', 'trk_2', 'trk_3'],
        );

        // Move upward: index 2 -> 0.
        expect(
          await playlistRepository.reorderPlaylistTracks('pl_order', 2, 0),
          isTrue,
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_order'))!.trackIds,
          <String>['trk_3', 'trk_1', 'trk_2'],
        );

        // Move downward: index 0 -> 2.
        expect(
          await playlistRepository.reorderPlaylistTracks('pl_order', 0, 2),
          isTrue,
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_order'))!.trackIds,
          <String>['trk_1', 'trk_2', 'trk_3'],
        );

        // Same-index no-op and out-of-bounds indices return false.
        expect(
          await playlistRepository.reorderPlaylistTracks('pl_order', 1, 1),
          isFalse,
        );
        expect(
          await playlistRepository.reorderPlaylistTracks('pl_order', -1, 1),
          isFalse,
        );
        expect(
          await playlistRepository.reorderPlaylistTracks('pl_order', 0, 5),
          isFalse,
        );
        expect(
          await playlistRepository.reorderPlaylistTracks('missing_pl', 0, 1),
          isFalse,
        );
      },
    );

    test(
      'stale-track cleanup via LibrarySyncService removes deleted files from playlists and keeps reorder coherent',
      () async {
        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          files: <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 11,
              fileName: 'first.mp3',
              fileSizeBytes: 1000,
              dateAdded: DateTime.utc(2026, 11, 1),
            ),
            ScannedAudioFile(
              mediaStoreId: 12,
              fileName: 'second.mp3',
              fileSizeBytes: 1000,
              dateAdded: DateTime.utc(2026, 11, 2),
            ),
            ScannedAudioFile(
              mediaStoreId: 13,
              fileName: 'third.mp3',
              fileSizeBytes: 1000,
              dateAdded: DateTime.utc(2026, 11, 3),
            ),
          ],
        );
        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
        );

        await syncService.sync();
        await playlistRepository.createPlaylist(
          id: 'pl_stale',
          name: 'Stale Cleanup',
          initialTrackIds: const <String>['ms_11', 'ms_12', 'ms_13'],
        );

        // Remove middle file externally and rescan.
        gateway.files.removeWhere((ScannedAudioFile f) => f.mediaStoreId == 12);
        final LibrarySyncResult rescan = await syncService.sync();

        expect(rescan.removedTrackIds, contains('ms_12'));
        expect(
          (await playlistRepository.getPlaylistById('pl_stale'))!.trackIds,
          <String>['ms_11', 'ms_13'],
        );

        // Reordering remaining items succeeds cleanly.
        expect(
          await playlistRepository.reorderPlaylistTracks('pl_stale', 1, 0),
          isTrue,
        );
        expect(
          (await playlistRepository.getPlaylistById('pl_stale'))!.trackIds,
          <String>['ms_13', 'ms_11'],
        );
      },
    );
  });

  group('Up Next queue mutations & playback_state serialization', () {
    test(
      'MockPlaybackController supports Play Next, Add to Queue, reorder, and remove without interrupting playback',
      () async {
        final List<Track> tracks = <Track>[
          _track(id: 't1', title: 'Alpha'),
          _track(id: 't2', title: 'Beta'),
          _track(id: 't3', title: 'Gamma'),
          _track(id: 't4', title: 'Delta'),
        ];
        final MockPlaybackController controller = MockPlaybackController(
          tracks: tracks,
          playlists: const <Playlist>[],
          initialState: const PlaybackQueueState(
            currentTrackId: 't1',
            queueTrackIds: <String>['t1', 't2', 't3'],
            position: Duration(seconds: 15),
            isPlaying: true,
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
          ),
        );
        addTearDown(controller.dispose);

        // Play Next inserts an unqueued track right after the active track.
        controller.playNext(tracks[3]);
        expect(controller.state.queueTrackIds, <String>[
          't1',
          't4',
          't2',
          't3',
        ]);
        expect(controller.currentTrack?.id, 't1');
        expect(controller.state.isPlaying, isTrue);

        // Play Next on an already-queued track moves it right after active.
        controller.playNext(tracks[2]);
        expect(controller.state.queueTrackIds, <String>[
          't1',
          't3',
          't4',
          't2',
        ]);

        // Reorder upcoming queue (Up Next index 0 -> 2: t3 moves to the end).
        controller.reorderUpNext(0, 2);
        expect(controller.state.queueTrackIds, <String>[
          't1',
          't4',
          't2',
          't3',
        ]);

        // Remove first upcoming track (t4) while keeping active track playing.
        expect(await controller.removeUpNextAt(0), isTrue);
        expect(controller.state.queueTrackIds, <String>['t1', 't2', 't3']);
        expect(controller.currentTrack?.id, 't1');
        expect(controller.state.isPlaying, isTrue);

        // Add to Queue appends back to the end.
        controller.addToQueue(tracks[3]);
        expect(controller.state.queueTrackIds, <String>[
          't1',
          't2',
          't3',
          't4',
        ]);
      },
    );

    test(
      'PlaybackStateRepository round-trips all repeat modes, clamps negative positions, and tolerates corrupt JSON',
      () async {
        final MelodicaDatabase db = MelodicaDatabase(
          databaseFactory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        addTearDown(db.close);
        final PlaybackStateRepository repository = PlaybackStateRepository(db);

        for (final PlaybackRepeatMode mode in PlaybackRepeatMode.values) {
          final PersistedPlaybackState snapshot =
              PersistedPlaybackState.fromQueueState(
                PlaybackQueueState(
                  currentTrackId: 'trk_1',
                  queueTrackIds: const <String>['trk_1', 'trk_2'],
                  position: const Duration(milliseconds: -500),
                  isPlaying: true,
                  isShuffleEnabled: mode == PlaybackRepeatMode.all,
                  repeatMode: mode,
                ),
                updatedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
              );

          await repository.savePlaybackState(snapshot);
          final PersistedPlaybackState? loaded = await repository
              .loadPlaybackState();

          expect(loaded, isNotNull);
          expect(loaded!.repeatMode, mode);
          expect(loaded.position, Duration.zero);
          expect(loaded.queueTrackIds, <String>['trk_1', 'trk_2']);
          expect(loaded.toQueueState().isPlaying, isFalse);
        }

        // Corrupt JSON, negative position_ms, and unknown repeat_mode in DB.
        final Database raw = await db.open();
        await raw.update(
          MelodicaSchema.playbackStateTable,
          <String, Object?>{
            'position_ms': -250,
            'repeat_mode': 'unexpected_mode',
            'queue_track_ids_json': '{not valid json',
          },
          where: 'id = 1',
        );

        final PersistedPlaybackState? fromCorrupt = await repository
            .loadPlaybackState();
        expect(fromCorrupt, isNotNull);
        expect(fromCorrupt!.position, Duration.zero);
        expect(fromCorrupt.repeatMode, PlaybackRepeatMode.off);
        expect(fromCorrupt.queueTrackIds, isEmpty);

        // Mixed-type JSON array filters out non-string elements cleanly.
        await raw.update(
          MelodicaSchema.playbackStateTable,
          <String, Object?>{'queue_track_ids_json': '["trk_a", 42, null, "trk_b"]'},
          where: 'id = 1',
        );

        final PersistedPlaybackState? fromMixed = await repository
            .loadPlaybackState();
        expect(fromMixed!.queueTrackIds, <String>['trk_a', 'trk_b']);
      },
    );
  });

  group('Android Auto browse tree empty-category handling', () {
    late MelodicaDatabase db;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;
    late PlaybackStateRepository playbackStateRepository;
    late FakeAudioSessionController session;
    late CarMediaBrowseCatalog catalog;

    setUp(() async {
      db = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await db.open();
      trackRepository = TrackRepository(db);
      playlistRepository = PlaylistRepository(db);
      playbackStateRepository = PlaybackStateRepository(db);
      session = FakeAudioSessionController();
      catalog = CarMediaBrowseCatalog(
        trackRepository: trackRepository,
        playlistRepository: playlistRepository,
        playbackStateRepository: playbackStateRepository,
        sessionController: session,
      );
    });

    tearDown(() async {
      await session.dispose();
      await db.close();
    });

    test(
      'omits empty Favorites, Albums, and Recently Played categories when library has only unplayed loose singles',
      () async {
        await trackRepository.upsertTracks(<Track>[
          _track(
            id: 'loose_1',
            title: 'Loose Single One',
            artist: 'Solo Artist',
            album: 'Unknown Album',
            isFavorite: false,
            lastPlayedAt: null,
          ),
          _track(
            id: 'loose_2',
            title: 'Loose Single Two',
            artist: 'Solo Artist',
            album: '',
            isFavorite: false,
            lastPlayedAt: null,
          ),
        ]);

        // Playlists tab is empty (no favorites, no user playlists).
        expect(await catalog.getChildren(CarBrowseNodeIds.playlists), isEmpty);

        // Albums tab is empty (only loose singles).
        expect(await catalog.getChildren(CarBrowseNodeIds.albums), isEmpty);

        // Artists tab still lists the artist, containing only Songs (no Albums).
        final List<MediaBrowseNode> artists = await catalog.getChildren(
          CarBrowseNodeIds.artists,
        );
        expect(artists.map((MediaBrowseNode n) => n.title).toList(), <String>[
          'Solo Artist',
        ]);
        final List<MediaBrowseNode> artistDetail = await catalog.getChildren(
          artists.single.id,
        );
        expect(
          artistDetail.every(
            (MediaBrowseNode n) =>
                n.extras?[CarMediaBrowseCatalog.groupTitleExtraKey] == 'Songs',
          ),
          isTrue,
        );

        // Recent tab omits Recently Played and only exposes Recently Added.
        final List<MediaBrowseNode> recent = await catalog.getChildren(
          CarBrowseNodeIds.recent,
        );
        expect(recent.map((MediaBrowseNode n) => n.id).toList(), <String>[
          CarBrowseNodeIds.recentlyAdded,
        ]);
      },
    );
  });
}
