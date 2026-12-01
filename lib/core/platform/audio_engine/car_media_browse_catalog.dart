import 'package:audio_service/audio_service.dart';

import '../../../features/library/library_models.dart';
import '../../../features/player/playback_restore_planner.dart';
import '../../../features/playlists/smart_lists_query_service.dart';
import '../../database/playback_state_repository.dart';
import '../../database/playlist_repository.dart';
import '../../database/track_repository.dart';
import '../../models/playback_state.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import 'audio_engine_models.dart';
import 'audio_session_controller.dart';
import 'car_artwork_uri_resolver.dart';
import 'car_browse_media_id.dart';

/// Android Auto / CarPlay browse catalog and cold-start auto-resume delegate
/// backed directly by Melodica's local SQLite repositories.
///
/// Exposes the 4 top-level tabs (`Playlists`, `Artists`, `Albums`, `Recent`),
/// supports contextual `playFromMediaId` playback across all hierarchy levels,
/// and restores persisted `playback_state` on car connect / media-button resume.
class CarMediaBrowseCatalog implements MediaBrowseCatalogDelegate {
  /// Creates a [CarMediaBrowseCatalog].
  const CarMediaBrowseCatalog({
    required this._trackRepository,
    required this._playlistRepository,
    required this._playbackStateRepository,
    required this._sessionController,
    this._artworkUriResolver = const CarArtworkUriResolver(),
    this.recencyLimit = SmartListsQueryService.defaultRecencyLimit,
  });

  /// Android Auto extra key for grouping items under section headers within a
  /// single browse page (e.g., `Albums` and `Songs` inside an Artist view).
  static const String groupTitleExtraKey =
      'android.media.browse.CONTENT_STYLE_GROUP_TITLE_HINT';

  final TrackRepository _trackRepository;
  final PlaylistRepository _playlistRepository;
  final PlaybackStateRepository _playbackStateRepository;
  final AudioSessionController _sessionController;
  final CarArtworkUriResolver _artworkUriResolver;

  /// Maximum number of tracks shown in Recently Played and Recently Added.
  final int recencyLimit;

  @override
  Future<List<MediaBrowseNode>> getChildren(String parentNodeId) async {
    switch (parentNodeId) {
      case CarBrowseNodeIds.root:
        return _buildRootTabs();
      case CarBrowseNodeIds.recentRoot:
        return _buildResumptionNodes();
      case CarBrowseNodeIds.playlists:
        return _buildPlaylistsTabChildren();
      case CarBrowseNodeIds.artists:
        return _buildArtistsTabChildren();
      case CarBrowseNodeIds.albums:
        return _buildAlbumsTabChildren();
      case CarBrowseNodeIds.recent:
        return _buildRecentTabChildren();
      case CarBrowseNodeIds.recentlyPlayed:
        return _buildRecentlyPlayedChildren();
      case CarBrowseNodeIds.recentlyAdded:
        return _buildRecentlyAddedChildren();
    }

    final String? playlistId = CarBrowseMediaId.decodePlaylistNode(parentNodeId);

    if (playlistId != null) {
      return _buildPlaylistTrackNodes(playlistId);
    }

    final String? artistName = CarBrowseMediaId.decodeArtistNode(parentNodeId);

    if (artistName != null) {
      return _buildArtistDetailNodes(artistName);
    }

    final ({String artistName, String albumTitle})? album =
        CarBrowseMediaId.decodeAlbumNode(parentNodeId);

    if (album != null) {
      return _buildAlbumTrackNodes(
        artistName: album.artistName,
        albumTitle: album.albumTitle,
      );
    }

    return const <MediaBrowseNode>[];
  }

  @override
  Future<void> playFromMediaId(String mediaId) async {
    final ParsedPlayMediaId? parsed = CarBrowseMediaId.parsePlayableId(mediaId);

    if (parsed == null) {
      return;
    }

    switch (parsed) {
      case PlayResumeLastId():
        final bool restored = await _restorePersistedOrFallbackQueue();

        if (restored) {
          await _sessionController.play();
        }
        return;

      case PlayPlaylistTrackId(:final String playlistId, :final String? trackId):
        final List<Track> tracks = playlistId == SmartListsSnapshot.favoritesId
            ? await _trackRepository.getFavoriteTracks()
            : await _playlistRepository.getTracksForPlaylist(playlistId);
        await _loadAndPlayTracks(tracks, selectedTrackId: trackId);
        return;

      case PlayArtistTrackId(:final String artistName, :final String? trackId):
        final ArtistSummary? artist = await _findArtist(artistName);

        if (artist != null) {
          await _loadAndPlayTracks(artist.allSongs, selectedTrackId: trackId);
        }
        return;

      case PlayAlbumTrackId(
        :final String artistName,
        :final String albumTitle,
        :final String? trackId,
      ):
        final AlbumSummary? album = await _findAlbum(
          artistName: artistName,
          albumTitle: albumTitle,
        );

        if (album != null) {
          await _loadAndPlayTracks(album.tracks, selectedTrackId: trackId);
        }
        return;

      case PlayRecentlyPlayedTrackId(:final String? trackId):
        final List<Track> tracks = await _trackRepository
            .getRecentlyPlayedTracks(limit: recencyLimit);
        await _loadAndPlayTracks(tracks, selectedTrackId: trackId);
        return;

      case PlayRecentlyAddedTrackId(:final String? trackId):
        final List<Track> tracks = await _trackRepository
            .getRecentlyAddedTracks(limit: recencyLimit);
        await _loadAndPlayTracks(tracks, selectedTrackId: trackId);
        return;

      case PlayDirectTrackId(:final String trackId):
        final Track? track = await _trackRepository.getTrackById(trackId);

        if (track == null) {
          return;
        }

        final List<Track> allTracks = await _trackRepository.getAllTracks();
        final List<Track> queue = allTracks.isNotEmpty
            ? allTracks
            : <Track>[track];
        await _loadAndPlayTracks(queue, selectedTrackId: track.id);
        return;
    }
  }

  @override
  Future<void> onCarAutoResumeRequested() async {
    await _restorePersistedOrFallbackQueue();
  }

  /// Builds the 4 top-level Android Auto tabs with car-safe monochrome vector
  /// icons.
  List<MediaBrowseNode> _buildRootTabs() {
    return List<MediaBrowseNode>.unmodifiable(<MediaBrowseNode>[
      MediaBrowseNode(
        id: CarBrowseNodeIds.playlists,
        title: 'Playlists',
        isPlayable: false,
        isBrowsable: true,
        artworkUri: _artworkUriResolver.playlistsTabIconUri,
      ),
      MediaBrowseNode(
        id: CarBrowseNodeIds.artists,
        title: 'Artists',
        isPlayable: false,
        isBrowsable: true,
        artworkUri: _artworkUriResolver.artistsTabIconUri,
      ),
      MediaBrowseNode(
        id: CarBrowseNodeIds.albums,
        title: 'Albums',
        isPlayable: false,
        isBrowsable: true,
        artworkUri: _artworkUriResolver.albumsTabIconUri,
        extras: const <String, dynamic>{
          AndroidContentStyle.browsableHintKey:
              AndroidContentStyle.gridItemHintValue,
        },
      ),
      MediaBrowseNode(
        id: CarBrowseNodeIds.recent,
        title: 'Recent',
        isPlayable: false,
        isBrowsable: true,
        artworkUri: _artworkUriResolver.recentTabIconUri,
      ),
    ]);
  }

  /// Builds the single media-resumption item for Android's `EXTRA_RECENT`
  /// browser root from persisted `playback_state`.
  Future<List<MediaBrowseNode>> _buildResumptionNodes() async {
    final RestoredPlaybackPlan? plan = await _loadPersistedPlan();

    if (plan == null || plan.queue.isEmpty) {
      return const <MediaBrowseNode>[];
    }

    final Track activeTrack = plan.queue[plan.initialIndex];

    return <MediaBrowseNode>[
      MediaBrowseNode(
        id: CarBrowseNodeIds.resumeLast,
        title: activeTrack.title,
        subtitle: activeTrack.artist,
        artist: activeTrack.artist,
        album: activeTrack.album,
        duration: activeTrack.duration > Duration.zero
            ? activeTrack.duration
            : null,
        artworkUri: _artworkUriResolver.resolveArtworkUri(
          activeTrack.artworkCachePath,
        ),
        isPlayable: true,
        isBrowsable: false,
      ),
    ];
  }

  /// Builds children for the **Playlists** tab (Favorites + user playlists).
  Future<List<MediaBrowseNode>> _buildPlaylistsTabChildren() async {
    final (List<Track> favorites, List<Playlist> playlists) = await (
      _trackRepository.getFavoriteTracks(),
      _playlistRepository.getAllPlaylists(),
    ).wait;

    final List<MediaBrowseNode> nodes = <MediaBrowseNode>[];

    if (favorites.isNotEmpty) {
      nodes.add(
        MediaBrowseNode(
          id: CarBrowseMediaId.playlistNode(SmartListsSnapshot.favoritesId),
          title: 'Favorites',
          subtitle: _songCountLabel(favorites.length),
          artworkUri: _artworkUriResolver.resolveArtworkUri(
            _firstArtworkPath(favorites),
          ),
          isPlayable: false,
          isBrowsable: true,
        ),
      );
    }

    for (final Playlist playlist in playlists) {
      final List<Track> tracks = await _playlistRepository.getTracksForPlaylist(
        playlist.id,
      );
      nodes.add(
        MediaBrowseNode(
          id: CarBrowseMediaId.playlistNode(playlist.id),
          title: playlist.name,
          subtitle: _songCountLabel(tracks.length),
          artworkUri: _artworkUriResolver.resolveArtworkUri(
            _firstArtworkPath(tracks),
          ),
          isPlayable: false,
          isBrowsable: true,
        ),
      );
    }

    return List<MediaBrowseNode>.unmodifiable(nodes);
  }

  /// Builds playable track nodes inside Favorites or a user playlist.
  Future<List<MediaBrowseNode>> _buildPlaylistTrackNodes(
    String playlistId,
  ) async {
    final List<Track> tracks = playlistId == SmartListsSnapshot.favoritesId
        ? await _trackRepository.getFavoriteTracks()
        : await _playlistRepository.getTracksForPlaylist(playlistId);

    return tracks
        .map(
          (Track track) => _buildPlayableTrackNode(
            id: CarBrowseMediaId.playPlaylistTrack(
              playlistId: playlistId,
              trackId: track.id,
            ),
            track: track,
          ),
        )
        .toList(growable: false);
  }

  /// Builds browsable artist nodes for the **Artists** tab.
  Future<List<MediaBrowseNode>> _buildArtistsTabChildren() async {
    final List<Track> allTracks = await _trackRepository.getAllTracks();

    if (allTracks.isEmpty) {
      return const <MediaBrowseNode>[];
    }

    final List<ArtistSummary> artists = LibraryCatalog.groupArtists(allTracks);

    return artists
        .map(
          (ArtistSummary artist) => MediaBrowseNode(
            id: CarBrowseMediaId.artistNode(artist.name),
            title: artist.name,
            subtitle: artist.metadataSummary,
            artworkUri: _artworkUriResolver.resolveArtworkUri(
              artist.artworkCachePath,
            ),
            isPlayable: false,
            isBrowsable: true,
          ),
        )
        .toList(growable: false);
  }

  /// Builds an artist's drill-down view containing grouped **Albums** and
  /// **Songs** sections.
  Future<List<MediaBrowseNode>> _buildArtistDetailNodes(
    String artistName,
  ) async {
    final ArtistSummary? artist = await _findArtist(artistName);

    if (artist == null) {
      return const <MediaBrowseNode>[];
    }

    final List<MediaBrowseNode> nodes = <MediaBrowseNode>[];

    for (final AlbumSummary album in artist.albums) {
      nodes.add(
        MediaBrowseNode(
          id: CarBrowseMediaId.albumNode(
            artistName: album.artist,
            albumTitle: album.title,
          ),
          title: album.title,
          subtitle: _songCountLabel(album.tracks.length),
          artworkUri: _artworkUriResolver.resolveArtworkUri(
            album.artworkCachePath,
          ),
          isPlayable: false,
          isBrowsable: true,
          extras: const <String, dynamic>{groupTitleExtraKey: 'Albums'},
        ),
      );
    }

    for (final Track track in artist.allSongs) {
      nodes.add(
        _buildPlayableTrackNode(
          id: CarBrowseMediaId.playArtistTrack(
            artistName: artist.name,
            trackId: track.id,
          ),
          track: track,
          extras: const <String, dynamic>{groupTitleExtraKey: 'Songs'},
        ),
      );
    }

    return List<MediaBrowseNode>.unmodifiable(nodes);
  }

  /// Builds browsable album nodes for the **Albums** tab.
  Future<List<MediaBrowseNode>> _buildAlbumsTabChildren() async {
    final List<Track> allTracks = await _trackRepository.getAllTracks();

    if (allTracks.isEmpty) {
      return const <MediaBrowseNode>[];
    }

    final List<AlbumSummary> albums = LibraryCatalog.groupAlbums(allTracks);

    return albums
        .map(
          (AlbumSummary album) => MediaBrowseNode(
            id: CarBrowseMediaId.albumNode(
              artistName: album.artist,
              albumTitle: album.title,
            ),
            title: album.title,
            subtitle: album.artist,
            artworkUri: _artworkUriResolver.resolveArtworkUri(
              album.artworkCachePath,
            ),
            isPlayable: false,
            isBrowsable: true,
          ),
        )
        .toList(growable: false);
  }

  /// Builds ordered playable track nodes inside a specific album.
  Future<List<MediaBrowseNode>> _buildAlbumTrackNodes({
    required String artistName,
    required String albumTitle,
  }) async {
    final AlbumSummary? album = await _findAlbum(
      artistName: artistName,
      albumTitle: albumTitle,
    );

    if (album == null) {
      return const <MediaBrowseNode>[];
    }

    return album.tracks
        .map(
          (Track track) => _buildPlayableTrackNode(
            id: CarBrowseMediaId.playAlbumTrack(
              artistName: album.artist,
              albumTitle: album.title,
              trackId: track.id,
            ),
            track: track,
          ),
        )
        .toList(growable: false);
  }

  /// Builds children for the **Recent** tab (`Recently Played` +
  /// `Recently Added`), omitting empty sub-categories so Android Auto stays
  /// clean and free of dead-end taps.
  Future<List<MediaBrowseNode>> _buildRecentTabChildren() async {
    final (List<Track> recentlyPlayed, List<Track> recentlyAdded) = await (
      _trackRepository.getRecentlyPlayedTracks(limit: recencyLimit),
      _trackRepository.getRecentlyAddedTracks(limit: recencyLimit),
    ).wait;

    final List<MediaBrowseNode> nodes = <MediaBrowseNode>[];

    if (recentlyPlayed.isNotEmpty) {
      nodes.add(
        MediaBrowseNode(
          id: CarBrowseNodeIds.recentlyPlayed,
          title: 'Recently Played',
          subtitle: _songCountLabel(recentlyPlayed.length),
          artworkUri: _artworkUriResolver.resolveArtworkUri(
            _firstArtworkPath(recentlyPlayed),
          ),
          isPlayable: false,
          isBrowsable: true,
        ),
      );
    }

    if (recentlyAdded.isNotEmpty) {
      nodes.add(
        MediaBrowseNode(
          id: CarBrowseNodeIds.recentlyAdded,
          title: 'Recently Added',
          subtitle: _songCountLabel(recentlyAdded.length),
          artworkUri: _artworkUriResolver.resolveArtworkUri(
            _firstArtworkPath(recentlyAdded),
          ),
          isPlayable: false,
          isBrowsable: true,
        ),
      );
    }

    return List<MediaBrowseNode>.unmodifiable(nodes);
  }

  /// Builds playable track nodes under **Recently Played**.
  Future<List<MediaBrowseNode>> _buildRecentlyPlayedChildren() async {
    final List<Track> tracks = await _trackRepository.getRecentlyPlayedTracks(
      limit: recencyLimit,
    );

    return tracks
        .map(
          (Track track) => _buildPlayableTrackNode(
            id: CarBrowseMediaId.playRecentlyPlayedTrack(track.id),
            track: track,
          ),
        )
        .toList(growable: false);
  }

  /// Builds playable track nodes under **Recently Added**.
  Future<List<MediaBrowseNode>> _buildRecentlyAddedChildren() async {
    final List<Track> tracks = await _trackRepository.getRecentlyAddedTracks(
      limit: recencyLimit,
    );

    return tracks
        .map(
          (Track track) => _buildPlayableTrackNode(
            id: CarBrowseMediaId.playRecentlyAddedTrack(track.id),
            track: track,
          ),
        )
        .toList(growable: false);
  }

  /// Restores persisted `playback_state` into [_sessionController] without
  /// calling `play()` (so `MelodicaAudioHandler.play()` activates focus and
  /// starts playback once), falling back to library tracks when no persisted
  /// state survives.
  Future<bool> _restorePersistedOrFallbackQueue() async {
    final RestoredPlaybackPlan? plan = await _loadPersistedPlan();

    if (plan != null) {
      await _sessionController.loadQueue(
        plan.queue,
        initialIndex: plan.initialIndex,
        initialPosition: plan.initialPosition,
        autoPlay: false,
        preserveShuffleOrder: plan.isShuffleEnabled,
      );
      await _sessionController.setRepeatMode(plan.repeatMode);
      await _sessionController.setShuffleEnabled(
        plan.isShuffleEnabled,
        reshuffle: false,
      );
      return true;
    }

    final List<Track> libraryTracks = await _trackRepository.getAllTracks(
      sortOrder: TrackSortOrder.recentlyAdded,
    );

    if (libraryTracks.isEmpty) {
      return false;
    }

    await _sessionController.loadQueue(
      libraryTracks,
      initialIndex: 0,
      initialPosition: Duration.zero,
      autoPlay: false,
    );
    return true;
  }

  /// Resolves the persisted `playback_state` row against surviving SQLite
  /// tracks via [PlaybackRestorePlanner].
  Future<RestoredPlaybackPlan?> _loadPersistedPlan() async {
    final PersistedPlaybackState? saved = await _playbackStateRepository
        .loadPlaybackState();

    if (saved == null) {
      return null;
    }

    final List<String> candidateIds = PlaybackRestorePlanner.collectCandidateIds(
      saved,
    );

    if (candidateIds.isEmpty) {
      return null;
    }

    final List<Track> resolved = await _trackRepository.getTracksByIds(
      candidateIds,
    );
    final List<Track> surviving = PlaybackRestorePlanner.filterSurvivingQueue(
      saved,
      resolved,
    );

    if (surviving.isEmpty) {
      return null;
    }

    final ({int initialIndex, Duration initialPosition}) target =
        PlaybackRestorePlanner.resolveRestoreTarget(saved, surviving);

    return RestoredPlaybackPlan(
      queue: surviving,
      initialIndex: target.initialIndex,
      initialPosition: target.initialPosition,
      isShuffleEnabled: saved.isShuffleEnabled,
      repeatMode: saved.repeatMode,
    );
  }

  /// Loads [tracks] into [_sessionController] starting at [selectedTrackId]
  /// (or index `0`) and starts playback immediately.
  Future<void> _loadAndPlayTracks(
    List<Track> tracks, {
    String? selectedTrackId,
  }) async {
    if (tracks.isEmpty) {
      return;
    }

    final int index = selectedTrackId == null
        ? 0
        : tracks.indexWhere((Track track) => track.id == selectedTrackId);

    await _sessionController.loadQueue(
      tracks,
      initialIndex: index < 0 ? 0 : index,
      initialPosition: Duration.zero,
      autoPlay: true,
    );
  }

  /// Finds the [ArtistSummary] matching [artistName] case-insensitively.
  Future<ArtistSummary?> _findArtist(String artistName) async {
    final List<Track> allTracks = await _trackRepository.getAllTracks();
    final String needle = artistName.toLowerCase();

    for (final ArtistSummary artist in LibraryCatalog.groupArtists(allTracks)) {
      if (artist.name.toLowerCase() == needle) {
        return artist;
      }
    }

    return null;
  }

  /// Finds the [AlbumSummary] matching [artistName] and [albumTitle]
  /// case-insensitively.
  Future<AlbumSummary?> _findAlbum({
    required String artistName,
    required String albumTitle,
  }) async {
    final List<Track> allTracks = await _trackRepository.getAllTracks();
    final String artistNeedle = artistName.toLowerCase();
    final String albumNeedle = albumTitle.toLowerCase();

    for (final AlbumSummary album in LibraryCatalog.groupAlbums(allTracks)) {
      if (album.artist.toLowerCase() == artistNeedle &&
          album.title.toLowerCase() == albumNeedle) {
        return album;
      }
    }

    return null;
  }

  /// Builds a playable [MediaBrowseNode] for [track] with full car metadata.
  MediaBrowseNode _buildPlayableTrackNode({
    required String id,
    required Track track,
    Map<String, dynamic>? extras,
  }) {
    return MediaBrowseNode(
      id: id,
      title: track.title,
      subtitle: track.artist,
      artist: track.artist,
      album: track.album,
      duration: track.duration > Duration.zero ? track.duration : null,
      artworkUri: _artworkUriResolver.resolveArtworkUri(track.artworkCachePath),
      isPlayable: true,
      isBrowsable: false,
      extras: extras,
    );
  }

  /// Picks the first non-empty cached artwork path from [tracks], or `null`.
  static String? _firstArtworkPath(List<Track> tracks) {
    for (final Track track in tracks) {
      final String? path = track.artworkCachePath?.trim();

      if (path != null && path.isNotEmpty) {
        return path;
      }
    }

    return null;
  }

  /// Formats a human-readable song count subtitle (e.g., `"1 song"`, `"4 songs"`).
  static String _songCountLabel(int count) {
    return count == 1 ? '1 song' : '$count songs';
  }
}
