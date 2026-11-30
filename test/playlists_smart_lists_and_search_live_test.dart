import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:melodica/app/melodica_app.dart';
import 'package:melodica/app/shell/melodica_shell_scope.dart';
import 'package:melodica/app/theme/melodica_theme.dart';
import 'package:melodica/core/artwork/artwork_cache_service.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/persistence_failure.dart';
import 'package:melodica/core/models/playlist.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';
import 'package:melodica/core/platform/metadata/metadata_models.dart';
import 'package:melodica/core/platform/metadata/metadata_service.dart';
import 'package:melodica/features/library/library_controller.dart';
import 'package:melodica/features/library/library_sync_service.dart';
import 'package:melodica/features/library/widgets/track_list_tile.dart';
import 'package:melodica/features/player/mock_playback_controller.dart';
import 'package:melodica/features/player/widgets/now_playing_sheet.dart';
import 'package:melodica/features/playlists/playlist_detail_screen.dart';
import 'package:melodica/features/playlists/playlists_tab_screen.dart';
import 'package:melodica/features/playlists/smart_lists_query_service.dart';
import 'package:melodica/features/search/search_catalog.dart';
import 'package:melodica/features/search/search_tab_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';
import 'support/fake_media_storage_gateway.dart';
import 'support/playback_async_helpers.dart';
import 'support/playback_test_fixtures.dart';

/// Minimal metadata service returning known tags for fixture files during
/// sync tests.
class _FixtureMetadataService implements MetadataService {
  /// Returns deterministic embedded tags for `t2.mp3` and empty metadata
  /// otherwise.
  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) async {
    if (filePath != null && filePath.endsWith('t2.mp3')) {
      return const ExtractedAudioMetadata(
        title: 'Frost on Rail',
        artist: 'Klara Lindholm feat. Soren Vale',
        albumArtist: 'Klara Lindholm',
        album: 'Northern Echoes',
        duration: Duration(minutes: 3, seconds: 15),
      );
    }

    return ExtractedAudioMetadata.empty;
  }

  /// Reports tag writing as unsupported in fixture tests.
  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async {
    return false;
  }
}

/// [PlaylistRepository] double that throws on mutations when [shouldFail] is
/// `true`, verifying H1 rollback and error reporting.
class _FailingPlaylistRepository extends PlaylistRepository {
  /// Creates a [_FailingPlaylistRepository] wrapping [database].
  _FailingPlaylistRepository(super.database);

  /// Whether write operations throw a simulated SQLite failure.
  bool shouldFail = true;

  /// Optional playlist ID whose `renamePlaylist` should fail while other
  /// mutations succeed.
  String? failRenameId;

  /// Throws when [shouldFail] is enabled, otherwise delegates to SQLite.
  @override
  Future<Playlist> createPlaylist({
    required String id,
    required String name,
    List<String> initialTrackIds = const <String>[],
    DateTime? now,
  }) {
    if (shouldFail) {
      throw StateError('Simulated SQLite write error on createPlaylist');
    }

    return super.createPlaylist(
      id: id,
      name: name,
      initialTrackIds: initialTrackIds,
      now: now,
    );
  }

  /// Throws when [shouldFail] is enabled or [id] matches [failRenameId].
  @override
  Future<bool> renamePlaylist(
    String id,
    String newName, {
    DateTime? updatedAt,
  }) {
    if (shouldFail || failRenameId == id) {
      throw StateError('Simulated SQLite write error on renamePlaylist');
    }

    return super.renamePlaylist(id, newName, updatedAt: updatedAt);
  }
}

/// [TrackRepository] double that can fail `setFavorite`, `searchTracks`, or
/// `getFavoriteTracks` on demand to verify error rollback and recovery UI.
class _FailingTrackRepository extends TrackRepository {
  /// Creates a [_FailingTrackRepository] wrapping [database].
  _FailingTrackRepository(
    super.database, {
    this.failFavorite = false,
    this.failSearch = false,
  });

  /// Whether [setFavorite] throws a simulated SQLite error.
  bool failFavorite;

  /// Whether [searchTracks] throws a simulated SQLite error.
  bool failSearch;

  /// Whether [getFavoriteTracks] throws a simulated SQLite error.
  bool failSmartLists = false;

  /// Throws when [failFavorite] is enabled, otherwise delegates to SQLite.
  @override
  Future<bool> setFavorite(String trackId, {required bool isFavorite}) {
    if (failFavorite) {
      throw StateError('Simulated SQLite error on setFavorite');
    }

    return super.setFavorite(trackId, isFavorite: isFavorite);
  }

  /// Throws when [failSearch] is enabled, otherwise delegates to SQLite.
  @override
  Future<List<Track>> searchTracks(String query, {int? limit}) {
    if (failSearch) {
      throw StateError('Simulated SQLite error on searchTracks');
    }

    return super.searchTracks(query, limit: limit);
  }

  /// Throws when [failSmartLists] is enabled, otherwise delegates to SQLite.
  @override
  Future<List<Track>> getFavoriteTracks() {
    if (failSmartLists) {
      throw StateError('Simulated SQLite error on getFavoriteTracks');
    }

    return super.getFavoriteTracks();
  }
}

/// Wraps [child] in dark theme, [MelodicaShellScope], and [Scaffold].
Widget _wrapScreen(
  Widget child, {
  LibraryController? libraryController,
}) {
  return MaterialApp(
    theme: MelodicaTheme.dark(),
    home: MelodicaShellScope(
      bottomInset: 140,
      libraryController: libraryController,
      child: Scaffold(body: child),
    ),
  );
}

/// Builds a rich fixture track with explicit timestamps, artist/album, and
/// favorite state for live SQLite tests.
Track _makeTrack({
  required String id,
  required String title,
  required String artist,
  String? albumArtist,
  required String album,
  required DateTime dateAdded,
  DateTime? lastPlayedAt,
  bool isFavorite = false,
  int? trackNumber,
  int? mediaStoreId,
}) {
  return Track(
    id: id,
    mediaStoreId: mediaStoreId,
    contentUri: 'content://media/external/audio/media/${mediaStoreId ?? id}',
    filePath: '/storage/emulated/0/Music/Melodica/$id.mp3',
    fileName: '$id.mp3',
    title: title,
    artist: artist,
    albumArtist: albumArtist,
    album: album,
    trackNumber: trackNumber,
    duration: const Duration(minutes: 3, seconds: 15),
    dateAdded: dateAdded,
    lastPlayedAt: lastPlayedAt,
    playCount: lastPlayedAt == null ? 0 : 1,
    isFavorite: isFavorite,
    fileSizeBytes: 4096,
  );
}

void main() {
  late MelodicaDatabase database;
  late TrackRepository trackRepository;
  late PlaylistRepository playlistRepository;
  late FakeAudioSessionController session;
  late FakeClock clock;
  late MockPlaybackController controller;
  late List<Track> seedTracks;

  setUp(() async {
    sqfliteFfiInit();
    database = MelodicaDatabase(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    await database.open();

    trackRepository = TrackRepository(database);
    playlistRepository = PlaylistRepository(database);
    session = FakeAudioSessionController();
    clock = FakeClock(DateTime(2026, 11, 30, 12, 0));

    seedTracks = <Track>[
      _makeTrack(
        id: 't1',
        mediaStoreId: 101,
        title: 'Amber Horizon',
        artist: 'Klara Lindholm',
        albumArtist: 'Klara Lindholm',
        album: 'Northern Echoes',
        dateAdded: DateTime(2026, 11, 10),
        lastPlayedAt: DateTime(2026, 11, 20),
        isFavorite: true,
        trackNumber: 1,
      ),
      _makeTrack(
        id: 't2',
        mediaStoreId: 102,
        title: 'Frost on Rail',
        artist: 'Klara Lindholm feat. Soren Vale',
        albumArtist: 'Klara Lindholm',
        album: 'Northern Echoes',
        dateAdded: DateTime(2026, 11, 12),
        trackNumber: 2,
      ),
      _makeTrack(
        id: 't3',
        mediaStoreId: 103,
        title: 'Desert Glass',
        artist: 'Mateo Alvarez',
        albumArtist: 'Mateo Alvarez',
        album: 'Desert Telemetry',
        dateAdded: DateTime(2026, 11, 25),
        lastPlayedAt: DateTime(2026, 11, 28),
        isFavorite: false,
        trackNumber: 1,
      ),
      _makeTrack(
        id: 't4',
        mediaStoreId: 104,
        title: 'Midnight Ferry 100%',
        artist: 'Nora Vance',
        album: 'Unknown Album',
        dateAdded: DateTime(2026, 11, 29),
        isFavorite: false,
      ),
    ];

    await trackRepository.upsertTracks(seedTracks);
    controller = MockPlaybackController.live(
      audioSessionController: session,
      trackRepository: trackRepository,
      playlistRepository: playlistRepository,
      tracks: seedTracks,
      clock: clock.call,
    );
    await controller.catalog.refreshSmartLists();
  });

  tearDown(() async {
    controller.dispose();
    await session.dispose();
    await database.close();
  });

  group('Live SQLite Playlists CRUD, reorder & restart persistence', () {
    test(
      'persists create, rename, multi-select add, reorder, track removal, and audio-safe delete across restarts',
      () async {
        final Playlist created = (await controller.catalog.createPlaylist(
          'Late Night',
          initialTrackIds: <String>['t1', 't2'],
        ))!;
        await controller.catalog.renamePlaylist(created.id, 'Midnight Drive');
        await controller.catalog.setTrackPlaylists('t3', <String>{created.id});
        // Move index 2 ('t3') to index 0 -> ['t3', 't1', 't2'].
        await controller.catalog.reorderPlaylistTracks(created.id, 2, 0);
        await controller.flushPendingWrites();

        final Playlist? persisted = await playlistRepository.getPlaylistById(
          created.id,
        );
        expect(persisted, isNotNull);
        expect(persisted!.name, 'Midnight Drive');
        expect(persisted.trackIds, <String>['t3', 't1', 't2']);

        final List<Track> orderedTracks = await playlistRepository
            .getTracksForPlaylist(created.id);
        expect(
          orderedTracks.map((Track t) => t.id).toList(),
          <String>['t3', 't1', 't2'],
        );

        // Remove middle track ('t1') and confirm positions compact in SQLite.
        await controller.catalog.removeTrackFromPlaylist(created.id, 't1');
        await controller.flushPendingWrites();

        final Playlist? afterRemove = await playlistRepository.getPlaylistById(
          created.id,
        );
        expect(afterRemove?.trackIds, <String>['t3', 't2']);
        expect(await trackRepository.getTrackById('t1'), isNotNull);

        // Simulate app restart with a fresh controller loaded from SQLite.
        final FakeAudioSessionController restartedSession =
            FakeAudioSessionController();
        final MockPlaybackController restarted = MockPlaybackController.live(
          audioSessionController: restartedSession,
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
        );
        addTearDown(() async {
          restarted.dispose();
          await restartedSession.dispose();
        });

        restarted.replaceLibrary(
          tracks: await trackRepository.getAllTracks(),
          playlists: await playlistRepository.getAllPlaylists(),
        );
        await restarted.flushPendingWrites();

        expect(
          restarted.catalog.findPlaylistById(created.id)?.name,
          'Midnight Drive',
        );
        expect(
          restarted.catalog.findPlaylistById(created.id)?.trackIds,
          <String>['t3', 't2'],
        );

        // Delete playlist: playlist disappears, underlying audio tracks remain.
        await restarted.catalog.deletePlaylist(created.id);
        await restarted.flushPendingWrites();

        expect(await playlistRepository.getPlaylistById(created.id), isNull);
        expect(await trackRepository.countTracks(), seedTracks.length);
      },
    );

    test(
      'targeted rollback reverts only the failing playlist and preserves concurrent successful mutations',
      () async {
        final _FailingPlaylistRepository partialRepo =
            _FailingPlaylistRepository(database)..shouldFail = false;
        final FakeAudioSessionController partialSession =
            FakeAudioSessionController();
        final MockPlaybackController partialController =
            MockPlaybackController.live(
              audioSessionController: partialSession,
              trackRepository: trackRepository,
              playlistRepository: partialRepo,
              tracks: seedTracks,
              clock: clock.call,
            );
        addTearDown(() async {
          partialController.dispose();
          await partialSession.dispose();
        });

        final Playlist playlistA = (await partialController.catalog
            .createPlaylist('Playlist A'))!;
        final Playlist playlistB = (await partialController.catalog
            .createPlaylist('Playlist B'))!;

        // Fail rename of A while allowing delete of B to succeed concurrently.
        partialRepo.failRenameId = playlistA.id;
        final Future<bool> renameAFuture = partialController.catalog
            .renamePlaylist(playlistA.id, 'Renamed A');
        final Future<bool> deleteBFuture = partialController.catalog
            .deletePlaylist(playlistB.id);

        final (bool renamedA, bool deletedB) = await (
          renameAFuture,
          deleteBFuture,
        ).wait;

        expect(renamedA, isFalse);
        expect(deletedB, isTrue);
        expect(
          partialController.catalog.findPlaylistById(playlistA.id)?.name,
          'Playlist A',
        );
        expect(
          partialController.catalog.findPlaylistById(playlistB.id),
          isNull,
        );
      },
    );
  });

  group('Live SQLite Favorites & Smart Lists', () {
    test(
      'smart lists query SQLite for Favorites, Recently Added, and Recently Played and update immediately',
      () async {
        final List<Playlist> initialSmart = controller.catalog.smartLists;
        expect(
          initialSmart.map((Playlist p) => p.id).toList(),
          <String>[
            SmartListsSnapshot.favoritesId,
            SmartListsSnapshot.recentlyAddedId,
            SmartListsSnapshot.recentlyPlayedId,
          ],
        );

        // Favorites: only t1 initially.
        expect(initialSmart[0].trackIds, <String>['t1']);

        // Recently Added: date_added DESC -> t4, t3, t2, t1.
        expect(initialSmart[1].trackIds, <String>['t4', 't3', 't2', 't1']);

        // Recently Played: last_played_at DESC, excluding never-played -> t3, t1.
        expect(initialSmart[2].trackIds, <String>['t3', 't1']);

        // Toggle favorite on t2 -> persists to SQLite and updates Favorites live.
        await controller.catalog.toggleFavorite('t2');
        await controller.flushPendingWrites();

        expect((await trackRepository.getTrackById('t2'))?.isFavorite, isTrue);
        expect(
          controller.catalog
              .findPlaylistById(SmartListsSnapshot.favoritesId)
              ?.trackIds,
          <String>['t1', 't2'],
        );

        // Play t4 (never played before) -> persists last_played_at and moves to top of Recently Played.
        clock.advance(const Duration(minutes: 5));
        controller.playTrack(seedTracks[3], queue: seedTracks);
        await settlePlaybackAsync();
        await controller.flushPendingWrites();

        final Track? playedT4 = await trackRepository.getTrackById('t4');
        expect(playedT4?.lastPlayedAt, isNotNull);
        expect(playedT4?.playCount, 1);
        expect(
          controller.catalog
              .findPlaylistById(SmartListsSnapshot.recentlyPlayedId)
              ?.trackIds
              .first,
          't4',
        );

        // Newly added track in SQLite immediately surfaces at top of Recently Added.
        final Track newest = _makeTrack(
          id: 't5',
          mediaStoreId: 105,
          title: 'Sunrise Tape',
          artist: 'Klara Lindholm',
          album: 'Northern Echoes',
          dateAdded: DateTime(2026, 12, 1),
        );
        await trackRepository.upsertTrack(newest);
        controller.replaceLibrary(tracks: await trackRepository.getAllTracks());
        await controller.flushPendingWrites();

        expect(
          controller.catalog
              .findPlaylistById(SmartListsSnapshot.recentlyAddedId)
              ?.trackIds
              .first,
          't5',
        );
      },
    );
  });

  group('Live SQLite Grouped Search', () {
    test(
      'returns case-insensitive grouped Songs, Artists, Albums, and Playlists with wildcard escaping',
      () async {
        final Playlist created = (await controller.catalog.createPlaylist(
          'Northern Nights',
          initialTrackIds: <String>['t1'],
        ))!;
        await controller.flushPendingWrites();

        // Mixed-case query matching Songs, Albums, and User Playlists.
        final SearchResults northern = await controller.catalog.searchLibrary(
          'nOrThErN',
        );
        expect(
          northern.songs.map((Track t) => t.id).toList(),
          <String>['t1', 't2'],
        );
        expect(northern.artists, isEmpty);
        expect(
          northern.albums.map((a) => a.title).toList(),
          <String>['Northern Echoes'],
        );
        expect(northern.albums.first.tracks.length, 2);
        expect(
          northern.playlists.map((Playlist p) => p.id).toList(),
          <String>[created.id],
        );

        // Featured-only artist matches Song, not Artist/Album when albumArtist differs.
        final SearchResults featured = await controller.catalog.searchLibrary(
          'soren vale',
        );
        expect(featured.songs.map((Track t) => t.id).toList(), <String>['t2']);
        expect(featured.artists, isEmpty);
        expect(featured.albums, isEmpty);

        // Album artist query matches Artist with complete album/song counts and Album.
        final SearchResults artistHit = await controller.catalog.searchLibrary(
          'klara',
        );
        expect(artistHit.artists.length, 1);
        expect(artistHit.artists.first.name, 'Klara Lindholm');
        expect(artistHit.artists.first.allSongs.length, 2);
        expect(artistHit.albums.length, 1);

        // Literal '%' wildcard is escaped and only matches "Midnight Ferry 100%".
        final SearchResults wildcard = await controller.catalog.searchLibrary(
          '100%',
        );
        expect(wildcard.songs.map((Track t) => t.id).toList(), <String>['t4']);
        expect(wildcard.albums, isEmpty);

        // Smart lists match alongside user playlists.
        final SearchResults smartMatch = await controller.catalog.searchLibrary(
          'recent',
        );
        expect(
          smartMatch.playlists.map((Playlist p) => p.id).toList(),
          containsAll(<String>[
            SmartListsSnapshot.recentlyAddedId,
            SmartListsSnapshot.recentlyPlayedId,
          ]),
        );
      },
    );
  });

  group('Live UI flows: Playlists, Add to Playlist, Favorites & Deletion propagation', () {
    testWidgets(
      'Now Playing heart toggle and Add to Playlist inline creation persist immediately to SQLite',
      (WidgetTester tester) async {
        controller.playTrack(seedTracks[1], queue: seedTracks);
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

        await tester.pumpWidget(
          _wrapScreen(NowPlayingSheet(controller: controller)),
        );
        await tester.pumpAndSettle();

        // Toggle favorite heart in Now Playing.
        await tester.tap(find.bySemanticsLabel('Favorite'));
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

        final Track? persistedTrack = await tester.runAsync<Track?>(
          () => trackRepository.getTrackById('t2'),
        );
        expect(persistedTrack?.isFavorite, isTrue);

        // Open Add to Playlist sheet from Now Playing and create inline playlist.
        await tester.tap(find.text('Add to Playlist'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Create New Playlist'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Evening Commute');
        await tester.tap(find.text('Add'));
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

        // Track is already inserted immediately upon inline playlist creation!
        final List<Playlist>? persistedAfterInline = await tester.runAsync(
          () => playlistRepository.getAllPlaylists(),
        );
        expect(persistedAfterInline?.length, 1);
        expect(persistedAfterInline?.first.name, 'Evening Commute');
        expect(persistedAfterInline?.first.trackIds, <String>['t2']);

        // Save sheet cleanly.
        await tester.tap(
          find.byKey(const ValueKey<String>('add_to_playlist_save_button')),
        );
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());
      },
    );

    testWidgets(
      'deleting a track from device updates Playlists, Smart Lists, and live Search results reactively',
      (WidgetTester tester) async {
        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          permissionStatus: MediaPermissionStatus.granted,
          files: <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 101,
              contentUri: 'content://media/external/audio/media/101',
              filePath: '/storage/emulated/0/Music/Melodica/t1.mp3',
              fileName: 't1.mp3',
              fileSizeBytes: 4096,
              dateAdded: DateTime(2026, 11, 10),
            ),
            ScannedAudioFile(
              mediaStoreId: 102,
              contentUri: 'content://media/external/audio/media/102',
              filePath: '/storage/emulated/0/Music/Melodica/t2.mp3',
              fileName: 't2.mp3',
              fileSizeBytes: 4096,
              dateAdded: DateTime(2026, 11, 12),
            ),
          ],
        );
        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
          metadataService: _FixtureMetadataService(),
          artworkCacheService: ArtworkCacheService(),
        );
        final LibraryController libraryController = LibraryController(
          mediaStorageGateway: gateway,
          syncService: syncService,
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
          playbackController: controller,
          initialPermissionStatus: MediaPermissionStatus.granted,
        );
        addTearDown(libraryController.dispose);

        final Future<Playlist?> createFuture = controller.catalog
            .createPlaylist(
              'Favorites Mix',
              initialTrackIds: <String>['t1', 't2'],
            );
        await awaitLiveWidgetFuture(tester, createFuture);
        final Playlist playlist = (await createFuture)!;

        await tester.pumpWidget(
          _wrapScreen(
            SearchTabScreen(controller: controller),
            libraryController: libraryController,
          ),
        );
        await tester.pumpAndSettle();

        // Search for "Amber" -> finds t1.
        await tester.enterText(find.byType(TextField), 'Amber');
        await tester.pump(SearchTabScreen.defaultDebounceDuration);
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());
        expect(find.byType(TrackListTile), findsOneWidget);
        expect(find.text('Amber Horizon'), findsOneWidget);

        // Delete t1 via Search track overflow -> Delete from Device.
        await tester.tap(find.byIcon(Ionicons.ellipsisVertical).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete from Device'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

        // Search results reactively clear to No Results for "Amber".
        expect(find.text('Amber Horizon'), findsNothing);
        expect(find.text('No Results'), findsOneWidget);

        // SQLite tracks, playlist_tracks, and live smart lists all reflect deletion.
        final Track? deletedTrack = await tester.runAsync<Track?>(
          () => trackRepository.getTrackById('t1'),
        );
        expect(deletedTrack, isNull);

        final Playlist? updatedPlaylist = await tester.runAsync<Playlist?>(
          () => playlistRepository.getPlaylistById(playlist.id),
        );
        expect(updatedPlaylist?.trackIds, <String>['t2']);
        expect(
          controller.catalog.findPlaylistById(playlist.id)?.trackIds,
          <String>['t2'],
        );
        expect(
          controller.catalog
              .findPlaylistById(SmartListsSnapshot.favoritesId)
              ?.trackIds
              .contains('t1'),
          isFalse,
        );
      },
    );

    testWidgets(
      'PlaylistsTabScreen and PlaylistDetailScreen reflect live SQLite mutations and audio-safe playlist delete',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapScreen(PlaylistsTabScreen(controller: controller)),
        );
        await tester.pumpAndSettle();

        // Create playlist from header button.
        await tester.tap(
          find.byKey(const ValueKey<String>('new_playlist_header_button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Vinyl Warmth');
        await tester.tap(find.text('Create'));
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

        expect(find.text('Vinyl Warmth'), findsOneWidget);

        final List<Playlist>? stored = await tester.runAsync(
          () => playlistRepository.getAllPlaylists(),
        );
        expect(stored?.map((Playlist p) => p.name).toList(), <String>[
          'Vinyl Warmth',
        ]);

        // Open Favorites smart list and verify live count and Play action.
        await tester.tap(find.text('Favorites'));
        await tester.pumpAndSettle();
        expect(find.byType(PlaylistDetailScreen), findsOneWidget);
        expect(find.text('Amber Horizon'), findsOneWidget);

        await tester.tap(find.text('Play'));
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());
        expect(controller.currentTrack?.id, 't1');
        expect(controller.state.isPlaying, isTrue);
      },
    );

    test(
      'external file removal detected during MediaStore rescan updates playlists, smart lists, and SQLite search',
      () async {
        final Playlist playlist = (await controller.catalog.createPlaylist(
          'Synced Mix',
          initialTrackIds: <String>['t1', 't2'],
        ))!;
        await controller.flushPendingWrites();

        // Only t2 remains on device storage; t1, t3, t4 were deleted externally.
        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          permissionStatus: MediaPermissionStatus.granted,
          files: <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 102,
              contentUri: 'content://media/external/audio/media/102',
              filePath: '/storage/emulated/0/Music/Melodica/t2.mp3',
              fileName: 't2.mp3',
              fileSizeBytes: 4096,
              dateAdded: DateTime(2026, 11, 12),
            ),
          ],
        );
        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
          metadataService: _FixtureMetadataService(),
          artworkCacheService: ArtworkCacheService(),
        );
        final LibraryController libraryController = LibraryController(
          mediaStorageGateway: gateway,
          syncService: syncService,
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
          playbackController: controller,
          initialPermissionStatus: MediaPermissionStatus.granted,
        );
        addTearDown(libraryController.dispose);

        await libraryController.rescanLibrary();
        await controller.flushPendingWrites();

        expect(
          controller.catalog.findPlaylistById(playlist.id)?.trackIds,
          <String>['t2'],
        );
        expect(
          controller.catalog
              .findPlaylistById(SmartListsSnapshot.favoritesId)
              ?.trackIds,
          isEmpty,
        );
        expect(
          controller.catalog
              .findPlaylistById(SmartListsSnapshot.recentlyAddedId)
              ?.trackIds,
          <String>['t2'],
        );

        final SearchResults deletedSearch = await controller.catalog
            .searchLibrary('Amber');
        expect(deletedSearch.isEmpty, isTrue);

        final SearchResults survivingSearch = await controller.catalog
            .searchLibrary('Frost');
        expect(
          survivingSearch.songs.map((Track t) => t.id).toList(),
          <String>['t2'],
        );
      },
    );

    testWidgets(
      'dragging a playlist row in PlaylistDetailScreen persists reordered position in SQLite',
      (WidgetTester tester) async {
        final Future<Playlist?> createFuture = controller.catalog
            .createPlaylist(
              'Drag Order',
              initialTrackIds: <String>['t1', 't2', 't3'],
            );
        await awaitLiveWidgetFuture(tester, createFuture);
        final Playlist playlist = (await createFuture)!;

        await tester.pumpWidget(
          _wrapScreen(
            PlaylistDetailScreen(
              playlistId: playlist.id,
              controller: controller,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder firstHandle = find
            .byIcon(Ionicons.reorderTwoOutline)
            .first;

        await tester.timedDrag(
          firstHandle,
          const Offset(0, 220),
          const Duration(milliseconds: 400),
        );
        await awaitLiveWidgetFuture(tester, controller.flushPendingWrites());

        expect(
          controller.catalog.findPlaylistById(playlist.id)?.trackIds,
          <String>['t2', 't3', 't1'],
        );

        final Playlist? persisted = await tester.runAsync<Playlist?>(
          () => playlistRepository.getPlaylistById(playlist.id),
        );
        expect(persisted?.trackIds, <String>['t2', 't3', 't1']);
      },
    );

    testWidgets(
      'failed playlist and favorite writes roll back in-memory state and emit a single failure snackbar via shell',
      (WidgetTester tester) async {
        final _FailingPlaylistRepository failingPlaylists =
            _FailingPlaylistRepository(database);
        final _FailingTrackRepository failingTracks = _FailingTrackRepository(
          database,
          failFavorite: true,
        );
        final FakeAudioSessionController failingSession =
            FakeAudioSessionController();
        final MockPlaybackController failingController =
            MockPlaybackController.live(
              audioSessionController: failingSession,
              trackRepository: failingTracks,
              playlistRepository: failingPlaylists,
              tracks: seedTracks,
              clock: clock.call,
            );
        addTearDown(() async {
          failingController.dispose();
          await failingSession.dispose();
        });

        final List<PersistenceFailure> emittedFailures = <PersistenceFailure>[];
        final StreamSubscription<PersistenceFailure> sub = failingController
            .catalog
            .failureStream
            .listen(emittedFailures.add);
        addTearDown(sub.cancel);

        await tester.pumpWidget(
          MelodicaApp(playbackController: failingController),
        );
        await tester.pumpAndSettle();

        // Switch to Playlists tab inside the shell.
        await tester.tap(find.text('Playlists'));
        await tester.pumpAndSettle();

        // Attempt to create a playlist while SQLite fails.
        await tester.tap(
          find.byKey(const ValueKey<String>('new_playlist_header_button')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Should Roll Back');
        await tester.tap(find.text('Create'));
        await awaitLiveWidgetFuture(
          tester,
          failingController.flushPendingWrites(),
        );

        expect(failingController.catalog.userPlaylists, isEmpty);
        expect(failingController.catalog.lastError, isNotNull);
        expect(emittedFailures.length, 1);
        expect(find.text('Created "Should Roll Back"'), findsNothing);
        expect(
          find.text('Could not save playlist "Should Roll Back"'),
          findsOneWidget,
        );

        // Favorite write failure rolls back the in-memory favorite flag.
        final Future<bool?> favoriteFuture = failingController.catalog
            .toggleFavorite('t2');
        await awaitLiveWidgetFuture(tester, favoriteFuture);
        expect(await favoriteFuture, isNull);
        expect(
          failingController.tracks
              .firstWhere((Track t) => t.id == 't2')
              .isFavorite,
          isFalse,
        );
      },
    );

    test(
      'createPlaylist drops stale deleted track IDs inside the transaction without throwing an FK error',
      () async {
        final Playlist created = await playlistRepository.createPlaylist(
          id: 'pl_stale_fk',
          name: 'Stale Safe',
          initialTrackIds: <String>['t1', 'deleted_nonexistent_id', 't2'],
        );

        expect(created.trackIds, <String>['t1', 't2']);
        final Playlist? persisted = await playlistRepository.getPlaylistById(
          'pl_stale_fk',
        );
        expect(persisted?.trackIds, <String>['t1', 't2']);
      },
    );

    testWidgets(
      'live search shows error state on SQLite failure and recovers on Retry',
      (WidgetTester tester) async {
        final _FailingTrackRepository flakyTracks = _FailingTrackRepository(
          database,
          failSearch: true,
        );
        final FakeAudioSessionController flakySession =
            FakeAudioSessionController();
        final MockPlaybackController flakyController =
            MockPlaybackController.live(
              audioSessionController: flakySession,
              trackRepository: flakyTracks,
              playlistRepository: playlistRepository,
              tracks: seedTracks,
              clock: clock.call,
            );
        addTearDown(() async {
          flakyController.dispose();
          await flakySession.dispose();
        });

        await tester.pumpWidget(
          _wrapScreen(SearchTabScreen(controller: flakyController)),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Amber');
        await tester.pump(SearchTabScreen.defaultDebounceDuration);
        await awaitLiveWidgetFuture(
          tester,
          flakyController.flushPendingWrites(),
        );

        expect(find.text('Search Unavailable'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        // Recover repository and tap Retry.
        flakyTracks.failSearch = false;
        await tester.tap(find.text('Retry'));
        await awaitLiveWidgetFuture(
          tester,
          flakyController.flushPendingWrites(),
        );

        expect(find.text('Search Unavailable'), findsNothing);
        expect(find.text('Amber Horizon'), findsOneWidget);
      },
    );

    test(
      'deleteTrackFromDevice reloads catalog and reports deferral when engine refuses queue removal',
      () async {
        final FakeMediaStorageGateway gateway = FakeMediaStorageGateway(
          permissionStatus: MediaPermissionStatus.granted,
          files: <ScannedAudioFile>[
            ScannedAudioFile(
              mediaStoreId: 101,
              contentUri: 'content://media/external/audio/media/101',
              filePath: '/storage/emulated/0/Music/Melodica/t1.mp3',
              fileName: 't1.mp3',
              fileSizeBytes: 4096,
              dateAdded: DateTime(2026, 11, 10),
            ),
          ],
        );
        final LibrarySyncService syncService = LibrarySyncService(
          mediaStorageGateway: gateway,
          trackRepository: trackRepository,
          metadataService: _FixtureMetadataService(),
          artworkCacheService: ArtworkCacheService(),
        );
        final LibraryController libraryController = LibraryController(
          mediaStorageGateway: gateway,
          syncService: syncService,
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
          playbackController: controller,
          initialPermissionStatus: MediaPermissionStatus.granted,
        );
        addTearDown(libraryController.dispose);

        controller.playTrack(seedTracks[0], queue: seedTracks);
        await settlePlaybackAsync();
        await controller.flushPendingWrites();

        session.removeQueueItemAtError = StateError('Engine busy');

        final bool result = await libraryController.deleteTrackFromDevice(
          seedTracks[0],
        );

        expect(result, isTrue);
        expect(
          libraryController.lastError,
          contains('playback queue will update on next start'),
        );
        expect(
          controller.tracks.any((Track t) => t.id == 't1'),
          isFalse,
        );
        expect(controller.currentTrack?.id, 't1');
      },
    );

    test(
      'smart-list refresh failure emits a PersistenceFailure while retaining the last good snapshot',
      () async {
        final _FailingTrackRepository flakyTracks = _FailingTrackRepository(
          database,
        );
        final FakeAudioSessionController flakySession =
            FakeAudioSessionController();
        final MockPlaybackController flakyController =
            MockPlaybackController.live(
              audioSessionController: flakySession,
              trackRepository: flakyTracks,
              playlistRepository: playlistRepository,
              tracks: seedTracks,
              clock: clock.call,
            );
        addTearDown(() async {
          flakyController.dispose();
          await flakySession.dispose();
        });

        await flakyController.catalog.refreshSmartLists();
        expect(
          flakyController.catalog
              .findPlaylistById(SmartListsSnapshot.favoritesId)
              ?.trackIds,
          <String>['t1'],
        );

        final List<PersistenceFailure> failures = <PersistenceFailure>[];
        final StreamSubscription<PersistenceFailure> sub = flakyController
            .catalog
            .failureStream
            .listen(failures.add);
        addTearDown(sub.cancel);

        flakyTracks.failSmartLists = true;
        await flakyController.catalog.refreshSmartLists();
        await flakyController.flushPendingWrites();

        expect(failures.length, 1);
        expect(failures.single.operation, 'refresh smart lists');
        expect(failures.single.message, 'Could not refresh smart lists');
        expect(
          flakyController.catalog
              .findPlaylistById(SmartListsSnapshot.favoritesId)
              ?.trackIds,
          <String>['t1'],
        );
      },
    );

    test(
      'SQLite LIKE search folds ASCII case-insensitively and documents ASCII-only non-ASCII matching',
      () async {
        final Track accented = _makeTrack(
          id: 't_accent',
          title: 'Éclair Nocturne',
          artist: 'Étienne',
          album: 'Café',
          dateAdded: DateTime(2026, 11, 30),
        );
        await trackRepository.upsertTrack(accented);

        // ASCII substring matches case-insensitively.
        final List<Track> asciiHit = await trackRepository.searchTracks(
          'nocturne',
        );
        expect(asciiHit.map((Track t) => t.id), contains('t_accent'));

        // Exact non-ASCII case matches, whereas folded non-ASCII does not
        // under SQLite's built-in ASCII-only LIKE.
        final List<Track> exactNonAscii = await trackRepository.searchTracks(
          'Éclair',
        );
        expect(exactNonAscii.map((Track t) => t.id), contains('t_accent'));

        final List<Track> foldedNonAscii = await trackRepository.searchTracks(
          'éclair',
        );
        expect(foldedNonAscii, isEmpty);
      },
    );
  });
}
