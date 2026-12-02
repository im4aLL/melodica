import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:melodica/core/database/melodica_database.dart';
import 'package:melodica/core/database/playback_state_repository.dart';
import 'package:melodica/core/database/playlist_repository.dart';
import 'package:melodica/core/database/track_repository.dart';
import 'package:melodica/core/models/playback_state.dart';
import 'package:melodica/core/models/track.dart';
import 'package:melodica/core/platform/audio_engine/audio_engine_models.dart';
import 'package:melodica/core/platform/audio_engine/audio_focus_manager.dart';
import 'package:melodica/core/platform/audio_engine/audio_player_adapter.dart';
import 'package:melodica/core/platform/audio_engine/audio_source_resolver.dart';
import 'package:melodica/core/platform/audio_engine/car_artwork_uri_resolver.dart';
import 'package:melodica/core/platform/audio_engine/car_browse_media_id.dart';
import 'package:melodica/core/platform/audio_engine/car_media_browse_catalog.dart';
import 'package:melodica/core/platform/audio_engine/just_audio_session_controller.dart';
import 'package:melodica/core/platform/audio_engine/melodica_audio_handler.dart';
import 'package:melodica/features/playlists/smart_lists_query_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fake_audio_session_controller.dart';

/// Minimal in-memory [AudioPlayerAdapter] for end-to-end car auto-resume and
/// Bluetooth AVRCP transport tests.
class _CarTestPlayerAdapter implements AudioPlayerAdapter {
  final StreamController<PlaybackEvent> _playbackEventController =
      StreamController<PlaybackEvent>.broadcast();
  final StreamController<int?> _currentIndexController =
      StreamController<int?>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _shuffleModeController =
      StreamController<bool>.broadcast();
  final StreamController<LoopMode> _loopModeController =
      StreamController<LoopMode>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  final List<String> calls = <String>[];

  @override
  bool playing = false;

  @override
  Duration position = Duration.zero;

  @override
  Duration bufferedPosition = Duration.zero;

  @override
  double speed = 1.0;

  @override
  int? currentIndex;

  @override
  ProcessingState processingState = ProcessingState.idle;

  @override
  LoopMode loopMode = LoopMode.off;

  @override
  bool shuffleModeEnabled = false;

  @override
  List<int>? effectiveIndices;

  @override
  Stream<PlaybackEvent> get playbackEventStream =>
      _playbackEventController.stream;

  @override
  Stream<int?> get currentIndexStream => _currentIndexController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<bool> get shuffleModeEnabledStream => _shuffleModeController.stream;

  @override
  Stream<LoopMode> get loopModeStream => _loopModeController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> children, {
    int? initialIndex,
    Duration? initialPosition,
    bool preload = true,
    ShuffleOrder? shuffleOrder,
  }) async {
    calls.add('setAudioSources:${children.length}:$initialIndex');

    if (shuffleOrder != null) {
      shuffleOrder.clear();
      shuffleOrder.insert(0, children.length);
      shuffleOrder.shuffle(initialIndex: initialIndex ?? 0);
      effectiveIndices = List<int>.of(shuffleOrder.indices);
    } else {
      effectiveIndices = List<int>.generate(children.length, (int i) => i);
    }

    currentIndex = children.isEmpty ? null : (initialIndex ?? 0);
    position = initialPosition ?? Duration.zero;
    processingState = children.isEmpty
        ? ProcessingState.idle
        : ProcessingState.ready;
    _playbackEventController.add(PlaybackEvent());
    return null;
  }

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
    _playingController.add(true);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
    _playingController.add(false);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    playing = false;
    position = Duration.zero;
    processingState = ProcessingState.idle;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {
    calls.add('seek:${position?.inMilliseconds}:$index');

    if (position != null) {
      this.position = position;
    }

    if (index != null) {
      currentIndex = index;
      _currentIndexController.add(index);
    }

    _playbackEventController.add(PlaybackEvent());
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    calls.add('setShuffleModeEnabled:$enabled');
    shuffleModeEnabled = enabled;
    _shuffleModeController.add(enabled);
  }

  @override
  Future<void> shuffle() async {
    calls.add('shuffle');
  }

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    calls.add('setLoopMode:${mode.name}');
    loopMode = mode;
    _loopModeController.add(mode);
  }

  @override
  Future<void> setVolume(double volume) async {
    calls.add('setVolume:$volume');
  }

  @override
  Future<void> insertAudioSource(int index, AudioSource audioSource) async {}

  @override
  Future<void> addAudioSource(AudioSource audioSource) async {}

  @override
  Future<void> moveAudioSource(int currentIndex, int newIndex) async {}

  @override
  Future<void> removeAudioSourceAt(int index) async {}

  @override
  Future<void> dispose() async {
    await _playbackEventController.close();
    await _currentIndexController.close();
    await _playingController.close();
    await _shuffleModeController.close();
    await _loopModeController.close();
    await _positionController.close();
  }
}

/// Minimal [AudioSessionAdapter] that always grants audio focus.
class _GrantingAudioSessionAdapter implements AudioSessionAdapter {
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      const Stream<AudioInterruptionEvent>.empty();

  @override
  Stream<void> get becomingNoisyEventStream => const Stream<void>.empty();

  @override
  Stream<AudioDevicesChangedEvent> get devicesChangedEventStream =>
      const Stream<AudioDevicesChangedEvent>.empty();

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {}

  @override
  Future<bool> setActive(bool active) async => true;
}

/// Builds a playable [Track] fixture for car integration tests.
Track _buildCarTrack({
  required String id,
  required String title,
  String artist = 'Aurora Vale',
  String? albumArtist,
  String album = 'Midnight Horizon',
  int? trackNumber = 1,
  int? discNumber = 1,
  String? artworkCachePath,
  Duration duration = const Duration(minutes: 3, seconds: 45),
  DateTime? dateAdded,
  DateTime? lastPlayedAt,
  bool isFavorite = false,
}) {
  return Track(
    id: id,
    fileName: '$id.mp3',
    title: title,
    artist: artist,
    albumArtist: albumArtist,
    album: album,
    trackNumber: trackNumber,
    discNumber: discNumber,
    duration: duration,
    artworkCachePath: artworkCachePath,
    hasArtwork: artworkCachePath != null && artworkCachePath.isNotEmpty,
    dateAdded: dateAdded ?? DateTime.utc(2026, 1, 1),
    lastPlayedAt: lastPlayedAt,
    isFavorite: isFavorite,
    contentUri: 'content://media/external/audio/media/$id',
  );
}

void main() {
  sqfliteFfiInit();

  group('CarArtworkUriResolver & AudioSourceResolver AVRCP metadata', () {
    const CarArtworkUriResolver resolver = CarArtworkUriResolver();

    test('maps artwork_cache paths and file URIs to content provider URIs', () {
      final Uri? fromPath = resolver.resolveArtworkUri(
        '/data/user/0/com.melodica.app/cache/artwork_cache/art_a1b2c3d4.png',
      );
      final Uri? fromFileUri = resolver.resolveArtworkUri(
        'file:///data/user/0/com.melodica.app/cache/artwork_cache/cover_99.jpg',
      );

      expect(
        fromPath.toString(),
        'content://com.melodica.app.artwork/cache/art_a1b2c3d4.png',
      );
      expect(
        fromFileUri.toString(),
        'content://com.melodica.app.artwork/cache/cover_99.jpg',
      );
    });

    test('returns fallback artwork URI when artworkCachePath is missing', () {
      expect(
        resolver.resolveArtworkUri(null).toString(),
        'content://com.melodica.app.artwork/fallback',
      );
      expect(
        resolver.resolveArtworkUri('   ').toString(),
        'content://com.melodica.app.artwork/fallback',
      );
      expect(resolver.resolveArtworkUri(null, useFallback: false), isNull);
    });

    test('preserves existing content and android.resource URIs', () {
      const String contentUri = 'content://com.melodica.app.artwork/cache/a.png';
      const String resourceUri =
          'android.resource://com.melodica.app/drawable/ic_car_tab_albums';

      expect(resolver.resolveArtworkUri(contentUri).toString(), contentUri);
      expect(resolver.resolveArtworkUri(resourceUri).toString(), resourceUri);
    });

    test('exposes monochrome vector drawable URIs for all 4 car tabs', () {
      expect(
        resolver.playlistsTabIconUri.toString(),
        'android.resource://com.melodica.app/drawable/ic_car_tab_playlists',
      );
      expect(
        resolver.artistsTabIconUri.toString(),
        'android.resource://com.melodica.app/drawable/ic_car_tab_artists',
      );
      expect(
        resolver.albumsTabIconUri.toString(),
        'android.resource://com.melodica.app/drawable/ic_car_tab_albums',
      );
      expect(
        resolver.recentTabIconUri.toString(),
        'android.resource://com.melodica.app/drawable/ic_car_tab_recent',
      );
    });

    test('AudioSourceResolver builds AVRCP MediaItem with content artwork and '
        'fallback cover', () {
      const AudioSourceResolver sourceResolver = AudioSourceResolver();
      final Track withCache = _buildCarTrack(
        id: 't_art',
        title: 'Starlight',
        artist: 'Solaris',
        album: 'Drift',
        duration: const Duration(minutes: 4, seconds: 12),
        artworkCachePath:
            '/data/user/0/com.melodica.app/cache/artwork_cache/art_9999.png',
      );
      final Track withoutArt = _buildCarTrack(
        id: 't_no_art',
        title: 'Silent Echo',
        artist: 'Solaris',
        album: 'Drift',
        duration: const Duration(minutes: 2, seconds: 50),
      );

      final MediaItem artItem = sourceResolver.buildMediaItem(withCache);
      final MediaItem fallbackItem = sourceResolver.buildMediaItem(withoutArt);

      expect(artItem.id, 't_art');
      expect(artItem.title, 'Starlight');
      expect(artItem.artist, 'Solaris');
      expect(artItem.album, 'Drift');
      expect(artItem.duration, const Duration(minutes: 4, seconds: 12));
      expect(
        artItem.artUri.toString(),
        'content://com.melodica.app.artwork/cache/art_9999.png',
      );

      expect(fallbackItem.id, 't_no_art');
      expect(
        fallbackItem.artUri.toString(),
        'content://com.melodica.app.artwork/fallback',
      );
    });
  });

  group('CarBrowseMediaId codec', () {
    test('round-trips artist and album names containing colons and spaces', () {
      final String artistNode = CarBrowseMediaId.artistNode('AC:DC / Live');
      final String albumNode = CarBrowseMediaId.albumNode(
        artistName: 'AC:DC / Live',
        albumTitle: 'Vol 1: Electric',
      );
      final String playAlbum = CarBrowseMediaId.playAlbumTrack(
        artistName: 'AC:DC / Live',
        albumTitle: 'Vol 1: Electric',
        trackId: 'trk_1',
      );

      expect(CarBrowseMediaId.decodeArtistNode(artistNode), 'AC:DC / Live');
      expect(CarBrowseMediaId.decodeAlbumNode(albumNode), (
        artistName: 'AC:DC / Live',
        albumTitle: 'Vol 1: Electric',
      ));

      final ParsedPlayMediaId? parsed = CarBrowseMediaId.parsePlayableId(
        playAlbum,
      );
      expect(parsed, isA<PlayAlbumTrackId>());
      final PlayAlbumTrackId albumPlay = parsed! as PlayAlbumTrackId;
      expect(albumPlay.artistName, 'AC:DC / Live');
      expect(albumPlay.albumTitle, 'Vol 1: Electric');
      expect(albumPlay.trackId, 'trk_1');
    });

    test('returns null cleanly for empty or malformed IDs', () {
      expect(CarBrowseMediaId.parsePlayableId('   '), isNull);
      expect(CarBrowseMediaId.parsePlayableId('play:unknown:1'), isNull);
      expect(CarBrowseMediaId.parsePlayableId('play:album:only_two'), isNull);
      expect(CarBrowseMediaId.decodeAlbumNode('album:missing_second'), isNull);
    });
  });

  group('CarMediaBrowseCatalog browse tree & playFromMediaId', () {
    late MelodicaDatabase database;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;
    late PlaybackStateRepository playbackStateRepository;
    late FakeAudioSessionController session;
    late CarMediaBrowseCatalog catalog;

    setUp(() async {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.open();
      trackRepository = TrackRepository(database);
      playlistRepository = PlaylistRepository(database);
      playbackStateRepository = PlaybackStateRepository(database);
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
      await database.close();
    });

    test('exposes the 4 top-level tabs with monochrome vector icons', () async {
      final List<MediaBrowseNode> tabs = await catalog.getChildren(
        CarBrowseNodeIds.root,
      );

      expect(
        tabs.map((MediaBrowseNode n) => n.id).toList(),
        <String>[
          CarBrowseNodeIds.playlists,
          CarBrowseNodeIds.artists,
          CarBrowseNodeIds.albums,
          CarBrowseNodeIds.recent,
        ],
      );
      expect(
        tabs.map((MediaBrowseNode n) => n.title).toList(),
        <String>['Playlists', 'Artists', 'Albums', 'Recent'],
      );
      expect(tabs.every((MediaBrowseNode n) => n.isBrowsable), isTrue);
      expect(tabs.every((MediaBrowseNode n) => !n.isPlayable), isTrue);
      expect(
        tabs.every(
          (MediaBrowseNode n) => n.artworkUri?.scheme == 'android.resource',
        ),
        isTrue,
      );
      expect(
        tabs[2].extras?[AndroidContentStyle.browsableHintKey],
        AndroidContentStyle.gridItemHintValue,
      );
    });

    test('handles empty library and unknown parent IDs cleanly', () async {
      expect(await catalog.getChildren(CarBrowseNodeIds.playlists), isEmpty);
      expect(await catalog.getChildren(CarBrowseNodeIds.artists), isEmpty);
      expect(await catalog.getChildren(CarBrowseNodeIds.albums), isEmpty);
      expect(await catalog.getChildren(CarBrowseNodeIds.recent), isEmpty);
      expect(await catalog.getChildren(CarBrowseNodeIds.recentRoot), isEmpty);
      expect(await catalog.getChildren('unknown_node'), isEmpty);
    });

    test(
      'browses Playlists, Artists -> Albums/Songs, Albums, and Recent end-to-end',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'First Light',
          artist: 'Aurora Vale',
          album: 'Dawn',
          trackNumber: 2,
          artworkCachePath:
              '/data/user/0/com.melodica.app/cache/artwork_cache/art_1.png',
          dateAdded: DateTime.utc(2026, 2, 1),
          lastPlayedAt: DateTime.utc(2026, 3, 10, 9),
          isFavorite: true,
        );
        final Track t2 = _buildCarTrack(
          id: 't2',
          title: 'Overture',
          artist: 'Aurora Vale',
          album: 'Dawn',
          trackNumber: 1,
          dateAdded: DateTime.utc(2026, 2, 5),
          lastPlayedAt: DateTime.utc(2026, 3, 10, 12),
        );
        final Track t3 = _buildCarTrack(
          id: 't3',
          title: 'Loose Single',
          artist: 'Aurora Vale',
          album: 'Unknown Album',
          dateAdded: DateTime.utc(2026, 2, 10),
        );
        final Track t4 = _buildCarTrack(
          id: 't4',
          title: 'Night Drive',
          artist: 'Kaito',
          album: 'Neon Roads',
          dateAdded: DateTime.utc(2026, 2, 15),
          isFavorite: true,
        );

        await trackRepository.upsertTracks(<Track>[t1, t2, t3, t4]);
        await playlistRepository.createPlaylist(
          id: 'pl_drive',
          name: 'Highway Mix',
          initialTrackIds: const <String>['t4', 't1'],
        );

        // 1. Playlists tab -> Favorites + user playlist.
        final List<MediaBrowseNode> playlists = await catalog.getChildren(
          CarBrowseNodeIds.playlists,
        );
        expect(playlists.map((MediaBrowseNode n) => n.title).toList(), <String>[
          'Favorites',
          'Highway Mix',
        ]);
        expect(playlists.first.subtitle, '2 songs');
        expect(
          playlists.first.artworkUri.toString(),
          'content://com.melodica.app.artwork/cache/art_1.png',
        );

        final List<MediaBrowseNode> favTracks = await catalog.getChildren(
          playlists.first.id,
        );
        expect(favTracks.map((MediaBrowseNode n) => n.title).toList(), <String>[
          'First Light',
          'Night Drive',
        ]);
        expect(favTracks.every((MediaBrowseNode n) => n.isPlayable), isTrue);

        final List<MediaBrowseNode> driveTracks = await catalog.getChildren(
          playlists[1].id,
        );
        expect(
          driveTracks.map((MediaBrowseNode n) => n.title).toList(),
          <String>['Night Drive', 'First Light'],
        );

        // 2. Artists tab -> drill into Albums + Songs.
        final List<MediaBrowseNode> artists = await catalog.getChildren(
          CarBrowseNodeIds.artists,
        );
        expect(artists.map((MediaBrowseNode n) => n.title).toList(), <String>[
          'Aurora Vale',
          'Kaito',
        ]);

        final List<MediaBrowseNode> auroraDetail = await catalog.getChildren(
          artists.first.id,
        );
        final List<MediaBrowseNode> albumSection = auroraDetail
            .where(
              (MediaBrowseNode n) =>
                  n.extras?[CarMediaBrowseCatalog.groupTitleExtraKey] ==
                  'Albums',
            )
            .toList();
        final List<MediaBrowseNode> songSection = auroraDetail
            .where(
              (MediaBrowseNode n) =>
                  n.extras?[CarMediaBrowseCatalog.groupTitleExtraKey] ==
                  'Songs',
            )
            .toList();
        expect(albumSection.map((MediaBrowseNode n) => n.title), <String>[
          'Dawn',
        ]);
        expect(songSection.map((MediaBrowseNode n) => n.title), <String>[
          'Overture',
          'First Light',
          'Loose Single',
        ]);

        // 3. Albums tab -> drill into ordered album tracklist (track 1 then 2).
        final List<MediaBrowseNode> albums = await catalog.getChildren(
          CarBrowseNodeIds.albums,
        );
        expect(albums.map((MediaBrowseNode n) => n.title).toList(), <String>[
          'Dawn',
          'Neon Roads',
        ]);

        final List<MediaBrowseNode> dawnTracks = await catalog.getChildren(
          albums.first.id,
        );
        expect(
          dawnTracks.map((MediaBrowseNode n) => n.title).toList(),
          <String>['Overture', 'First Light'],
        );

        // 4. Recent tab -> Recently Played and Recently Added.
        final List<MediaBrowseNode> recentGroups = await catalog.getChildren(
          CarBrowseNodeIds.recent,
        );
        expect(
          recentGroups.map((MediaBrowseNode n) => n.id).toList(),
          <String>[
            CarBrowseNodeIds.recentlyPlayed,
            CarBrowseNodeIds.recentlyAdded,
          ],
        );

        final List<MediaBrowseNode> recentlyPlayed = await catalog.getChildren(
          CarBrowseNodeIds.recentlyPlayed,
        );
        expect(
          recentlyPlayed.map((MediaBrowseNode n) => n.title).toList(),
          <String>['Overture', 'First Light'],
        );

        final List<MediaBrowseNode> recentlyAdded = await catalog.getChildren(
          CarBrowseNodeIds.recentlyAdded,
        );
        expect(
          recentlyAdded.map((MediaBrowseNode n) => n.title).toList(),
          <String>['Night Drive', 'Loose Single', 'Overture', 'First Light'],
        );
      },
    );

    test(
      'playFromMediaId starts contextual playback for playlists, albums, '
      'artists, recents, and direct track IDs',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'Alpha',
          artist: 'Aurora',
          album: 'Sky',
          trackNumber: 1,
          dateAdded: DateTime.utc(2026, 2, 1),
          lastPlayedAt: DateTime.utc(2026, 3, 1),
          isFavorite: true,
        );
        final Track t2 = _buildCarTrack(
          id: 't2',
          title: 'Beta',
          artist: 'Aurora',
          album: 'Sky',
          trackNumber: 2,
          dateAdded: DateTime.utc(2026, 2, 2),
          lastPlayedAt: DateTime.utc(2026, 3, 2),
          isFavorite: true,
        );
        await trackRepository.upsertTracks(<Track>[t1, t2]);
        await playlistRepository.createPlaylist(
          id: 'pl_1',
          name: 'Road Trip',
          initialTrackIds: const <String>['t2', 't1'],
        );

        // Play second track in user playlist.
        await catalog.playFromMediaId(
          CarBrowseMediaId.playPlaylistTrack(playlistId: 'pl_1', trackId: 't1'),
        );
        expect(session.queueTrackIds, <String>['t2', 't1']);
        expect(session.lastLoadInitialIndex, 1);
        expect(session.lastLoadAutoPlay, isTrue);

        // Play Favorites container directly.
        await catalog.playFromMediaId(
          CarBrowseMediaId.playlistNode(SmartListsSnapshot.favoritesId),
        );
        expect(session.queueTrackIds, <String>['t1', 't2']);
        expect(session.lastLoadInitialIndex, 0);

        // Play second track in Album.
        await catalog.playFromMediaId(
          CarBrowseMediaId.playAlbumTrack(
            artistName: 'Aurora',
            albumTitle: 'Sky',
            trackId: 't2',
          ),
        );
        expect(session.queueTrackIds, <String>['t1', 't2']);
        expect(session.lastLoadInitialIndex, 1);

        // Play from Recently Played.
        await catalog.playFromMediaId(
          CarBrowseMediaId.playRecentlyPlayedTrack('t1'),
        );
        expect(session.queueTrackIds, <String>['t2', 't1']);
        expect(session.lastLoadInitialIndex, 1);

        // Play direct track ID.
        await catalog.playFromMediaId('t2');
        expect(session.currentState.currentTrackId, 't2');
        expect(session.currentState.isPlaying, isTrue);
      },
    );
  });

  group('Cold-start car auto-resume & Bluetooth AVRCP controls', () {
    late MelodicaDatabase database;
    late TrackRepository trackRepository;
    late PlaylistRepository playlistRepository;
    late PlaybackStateRepository playbackStateRepository;
    late _CarTestPlayerAdapter player;
    late _GrantingAudioSessionAdapter focusAdapter;
    late MelodicaAudioHandler handler;
    late JustAudioSessionController sessionController;
    late CarMediaBrowseCatalog catalog;

    setUp(() async {
      database = MelodicaDatabase(
        databaseFactory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      await database.open();
      trackRepository = TrackRepository(database);
      playlistRepository = PlaylistRepository(database);
      playbackStateRepository = PlaybackStateRepository(database);
      player = _CarTestPlayerAdapter();
      focusAdapter = _GrantingAudioSessionAdapter();
      handler = MelodicaAudioHandler(
        player: player,
        sessionAdapter: focusAdapter,
      );
      sessionController = JustAudioSessionController(
        handlerInitializer: (
          _, {
          browseDelegate,
          onHandlerCreated,
        }) async {
          handler.browseDelegate = browseDelegate;
          onHandlerCreated?.call(handler);
          return handler;
        },
      );
      catalog = CarMediaBrowseCatalog(
        trackRepository: trackRepository,
        playlistRepository: playlistRepository,
        playbackStateRepository: playbackStateRepository,
        sessionController: sessionController,
      );
      await sessionController.initialize(browseDelegate: catalog);
    });

    tearDown(() async {
      await sessionController.dispose();
      await database.close();
    });

    test(
      'onPlay on cold start restores persisted SQLite playback_state '
      '(queue, position, shuffle, repeat) and resumes playback',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'Track One',
          artist: 'Artist A',
          album: 'Album A',
          duration: const Duration(minutes: 4),
          artworkCachePath:
              '/data/user/0/com.melodica.app/cache/artwork_cache/art_one.png',
        );
        final Track t2 = _buildCarTrack(
          id: 't2',
          title: 'Track Two',
          artist: 'Artist B',
          album: 'Album B',
          duration: const Duration(minutes: 3, seconds: 30),
          artworkCachePath:
              '/data/user/0/com.melodica.app/cache/artwork_cache/art_two.png',
        );
        await trackRepository.upsertTracks(<Track>[t1, t2]);
        await playbackStateRepository.savePlaybackState(
          PersistedPlaybackState(
            currentTrackId: 't2',
            position: const Duration(minutes: 1, seconds: 15),
            isShuffleEnabled: true,
            repeatMode: PlaybackRepeatMode.all,
            queueTrackIds: const <String>['t2', 'deleted_id', 't1'],
            updatedAt: DateTime.utc(2026, 3, 1),
          ),
        );

        // Android 11+ Media Resumption root surfaces the persisted active track.
        final List<MediaItem> recentItems = await handler.getChildren(
          CarBrowseNodeIds.recentRoot,
        );
        expect(recentItems.length, 1);
        expect(recentItems.single.id, CarBrowseNodeIds.resumeLast);
        expect(recentItems.single.title, 'Track Two');
        expect(
          recentItems.single.artUri.toString(),
          'content://com.melodica.app.artwork/cache/art_two.png',
        );

        // Cold-start car auto-resume: handler has empty queue and receives onPlay.
        expect(handler.loadedTracks, isEmpty);
        await handler.play();

        expect(
          handler.loadedTracks.map((Track t) => t.id).toList(),
          <String>['t2', 't1'],
        );
        expect(player.currentIndex, 0);
        expect(player.position, const Duration(minutes: 1, seconds: 15));
        expect(player.shuffleModeEnabled, isTrue);
        expect(player.loopMode, LoopMode.all);
        expect(player.playing, isTrue);
        expect(handler.mediaItem.value?.id, 't2');
        expect(handler.mediaItem.value?.title, 'Track Two');
        expect(handler.mediaItem.value?.artist, 'Artist B');
        expect(handler.mediaItem.value?.album, 'Album B');
        expect(
          handler.mediaItem.value?.duration,
          const Duration(minutes: 3, seconds: 30),
        );
        expect(
          handler.mediaItem.value?.artUri.toString(),
          'content://com.melodica.app.artwork/cache/art_two.png',
        );
      },
    );

    test(
      'onPlay on cold start falls back to library tracks when no playback_state '
      'is persisted',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'First Song',
          dateAdded: DateTime.utc(2026, 2, 1),
        );
        final Track t2 = _buildCarTrack(
          id: 't2',
          title: 'Newest Song',
          dateAdded: DateTime.utc(2026, 3, 1),
        );
        await trackRepository.upsertTracks(<Track>[t1, t2]);

        await handler.play();

        expect(
          handler.loadedTracks.map((Track t) => t.id).toList(),
          <String>['t2', 't1'],
        );
        expect(player.playing, isTrue);
        expect(handler.mediaItem.value?.id, 't2');
        expect(
          handler.mediaItem.value?.artUri.toString(),
          'content://com.melodica.app.artwork/fallback',
        );
      },
    );

    test(
      'Bluetooth AVRCP steering-wheel Play, Pause, Next, Previous, and Seek '
      'update playback state and media metadata cleanly',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'Highway Star',
          artist: 'Deep Purple',
          album: 'Machine Head',
          duration: const Duration(minutes: 6, seconds: 5),
        );
        final Track t2 = _buildCarTrack(
          id: 't2',
          title: 'Midnight City',
          artist: 'M83',
          album: 'Hurry Up',
          duration: const Duration(minutes: 4, seconds: 3),
        );
        await trackRepository.upsertTracks(<Track>[t1, t2]);

        await handler.loadTracks(<Track>[t1, t2], autoPlay: true);
        expect(handler.playbackState.value.playing, isTrue);
        expect(
          handler.playbackState.value.controls,
          containsAll(<MediaControl>[
            MediaControl.skipToPrevious,
            MediaControl.pause,
            MediaControl.skipToNext,
          ]),
        );
        expect(
          handler.playbackState.value.systemActions,
          contains(MediaAction.seek),
        );

        // Steering-wheel Next -> advances to track 2 and updates AVRCP metadata.
        await handler.skipToNext();
        await Future<void>.delayed(Duration.zero);
        expect(handler.mediaItem.value?.id, 't2');
        expect(handler.mediaItem.value?.title, 'Midnight City');
        expect(handler.mediaItem.value?.artist, 'M83');
        expect(
          handler.mediaItem.value?.duration,
          const Duration(minutes: 4, seconds: 3),
        );

        // Steering-wheel Pause -> toggles control to Play.
        await handler.pause();
        await Future<void>.delayed(Duration.zero);
        expect(handler.playbackState.value.playing, isFalse);
        expect(handler.playbackState.value.controls, contains(MediaControl.play));

        // Steering-wheel Play -> resumes playback.
        await handler.play();
        await Future<void>.delayed(Duration.zero);
        expect(handler.playbackState.value.playing, isTrue);

        // Seek > 3s then Steering-wheel Previous -> restarts track 2.
        await handler.seek(const Duration(seconds: 15));
        await handler.skipToPrevious();
        await Future<void>.delayed(Duration.zero);
        expect(player.position, Duration.zero);
        expect(handler.mediaItem.value?.id, 't2');

        // Steering-wheel Previous at 0s -> steps back to track 1.
        await handler.skipToPrevious();
        await Future<void>.delayed(Duration.zero);
        expect(handler.mediaItem.value?.id, 't1');
      },
    );

    test(
      'prepare() hydrates persisted queue metadata without starting playback '
      'and coalesces with a concurrent play() call',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'Nightcall',
          artist: 'Kavinsky',
          album: 'OutRun',
          duration: const Duration(minutes: 4, seconds: 18),
        );
        await trackRepository.upsertTracks(<Track>[t1]);
        await playbackStateRepository.savePlaybackState(
          PersistedPlaybackState(
            currentTrackId: 't1',
            queueTrackIds: const <String>['t1'],
            position: const Duration(seconds: 30),
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
            updatedAt: DateTime.utc(2026, 4, 15, 10, 0),
          ),
        );

        await handler.prepare();
        expect(handler.mediaItem.value?.id, 't1');
        expect(handler.mediaItem.value?.title, 'Nightcall');
        expect(player.playing, isFalse);
        expect(player.position, const Duration(seconds: 30));

        // Reset to idle and fire prepare() + play() concurrently as Android Auto
        // head units do on vehicle connect.
        await handler.stop();
        await Future.wait<void>(<Future<void>>[
          handler.prepare(),
          handler.play(),
        ]);

        expect(player.playing, isTrue);
        expect(handler.mediaItem.value?.id, 't1');
        expect(handler.playbackState.value.playing, isTrue);
      },
    );

    test(
      'queued cold-start Android Auto callbacks flushed inside AudioService.init '
      'resolve recent items and auto-resume playback without deadlocking',
      () async {
        final Track t1 = _buildCarTrack(
          id: 't1',
          title: 'Sunset Drive',
          artist: 'The Midnight',
          album: 'Endless Summer',
          duration: const Duration(minutes: 4, seconds: 42),
        );
        await trackRepository.upsertTracks(<Track>[t1]);
        await playbackStateRepository.savePlaybackState(
          PersistedPlaybackState(
            currentTrackId: 't1',
            queueTrackIds: const <String>['t1'],
            position: const Duration(seconds: 45),
            isShuffleEnabled: false,
            repeatMode: PlaybackRepeatMode.off,
            updatedAt: DateTime.utc(2026, 4, 15, 10, 0),
          ),
        );

        final _CarTestPlayerAdapter coldPlayer = _CarTestPlayerAdapter();
        final _GrantingAudioSessionAdapter coldFocus =
            _GrantingAudioSessionAdapter();
        late MelodicaAudioHandler coldHandler;
        late List<MediaItem> flushedRecentItems;

        final JustAudioSessionController coldSession =
            JustAudioSessionController(
              handlerInitializer: (
                onPlaybackFailure, {
                browseDelegate,
                onHandlerCreated,
              }) async {
                coldHandler = MelodicaAudioHandler(
                  player: coldPlayer,
                  sessionAdapter: coldFocus,
                  browseDelegate: browseDelegate,
                  onPlaybackFailure: onPlaybackFailure,
                );
                onHandlerCreated?.call(coldHandler);

                // Simulate AudioServicePlugin.invokePendingMethods() flushing
                // queued Android Auto calls BEFORE AudioService.init returns.
                flushedRecentItems = await coldHandler.getChildren(
                  CarBrowseNodeIds.recentRoot,
                );
                await coldHandler.prepare();
                await coldHandler.play();

                return coldHandler;
              },
            );
        final CarMediaBrowseCatalog coldCatalog = CarMediaBrowseCatalog(
          trackRepository: trackRepository,
          playlistRepository: playlistRepository,
          playbackStateRepository: playbackStateRepository,
          sessionController: coldSession,
        );

        try {
          await coldSession.initialize(browseDelegate: coldCatalog);

          expect(flushedRecentItems, hasLength(1));
          expect(flushedRecentItems.single.id, CarBrowseNodeIds.resumeLast);
          expect(flushedRecentItems.single.title, 'Sunset Drive');
          expect(coldPlayer.playing, isTrue);
          expect(coldHandler.mediaItem.value?.id, 't1');
          expect(coldSession.currentState.currentTrackId, 't1');
          expect(coldSession.currentState.isPlaying, isTrue);
        } finally {
          await coldSession.dispose();
        }
      },
    );
  });
}
