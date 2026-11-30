import '../../core/database/playlist_repository.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../library/library_models.dart';
import 'search_catalog.dart';

/// Executes instant case-insensitive grouped local search queries directly
/// against SQLite across Songs, Artists, Albums, and Playlists.
class LibrarySearchService {
  /// Creates a [LibrarySearchService] backed by [trackRepository] and optional
  /// [playlistRepository].
  const LibrarySearchService({
    required this._trackRepository,
    this._playlistRepository,
    this.songLimit = defaultSongLimit,
    this.groupLimit = defaultGroupLimit,
    this.groupScanRowLimit = defaultGroupScanRowLimit,
  });

  /// Default maximum number of song rows returned per search query.
  static const int defaultSongLimit = 50;

  /// Default maximum number of grouped artists, albums, or playlists returned
  /// per search query.
  static const int defaultGroupLimit = 25;

  /// Defensive upper bound on matching track rows scanned when grouping artist
  /// and album summaries so very large libraries stay responsive.
  static const int defaultGroupScanRowLimit = 1000;

  final TrackRepository _trackRepository;
  final PlaylistRepository? _playlistRepository;

  /// Maximum number of song matches returned by [search].
  final int songLimit;

  /// Maximum number of grouped artist, album, and playlist matches returned by
  /// [search].
  final int groupLimit;

  /// Defensive SQL row limit applied to artist and album track scans.
  final int groupScanRowLimit;

  /// Queries SQLite for [query] across Songs, Artists, Albums, and user
  /// playlists, combining matching built-in [smartLists] into the Playlists
  /// result group.
  ///
  /// Returns [SearchResults.empty] when [query] is blank after trimming.
  ///
  /// Note: SQLite's built-in `LIKE` and `LOWER` operators perform ASCII-only
  /// case folding unless the ICU extension is loaded, so non-ASCII characters
  /// are matched case-sensitively in SQLite queries.
  Future<SearchResults> search({
    required String query,
    required List<Playlist> smartLists,
    List<Playlist> fallbackUserPlaylists = const <Playlist>[],
  }) async {
    final String trimmed = query.trim();

    if (trimmed.isEmpty) {
      return SearchResults.empty;
    }

    final String normalized = trimmed.toLowerCase();
    final PlaylistRepository? playlistRepo = _playlistRepository;

    final (
      List<Track> matchingSongs,
      List<Track> artistTracks,
      List<Track> albumTracks,
      List<Playlist> matchingUserPlaylists,
    ) = await (
      _trackRepository.searchTracks(trimmed, limit: songLimit),
      _trackRepository.searchTracksByArtist(trimmed, limit: groupScanRowLimit),
      _trackRepository.searchTracksByAlbum(trimmed, limit: groupScanRowLimit),
      playlistRepo != null
          ? playlistRepo.searchPlaylists(trimmed, limit: groupLimit)
          : Future<List<Playlist>>.value(
              fallbackUserPlaylists
                  .where(
                    (Playlist playlist) =>
                        playlist.name.toLowerCase().contains(normalized),
                  )
                  .take(groupLimit)
                  .toList(growable: false),
            ),
    ).wait;

    final List<ArtistSummary> matchingArtists = LibraryCatalog.groupArtists(
      artistTracks,
    ).take(groupLimit).toList(growable: false);
    final List<AlbumSummary> matchingAlbums = LibraryCatalog.groupAlbums(
      albumTracks,
    ).take(groupLimit).toList(growable: false);
    final List<Playlist> matchingSmartLists = smartLists
        .where(
          (Playlist playlist) =>
              playlist.name.toLowerCase().contains(normalized),
        )
        .toList(growable: false);
    final List<Playlist> combinedPlaylists = <Playlist>[
      ...matchingSmartLists,
      ...matchingUserPlaylists,
    ].take(groupLimit).toList(growable: false);

    return SearchResults(
      songs: List<Track>.unmodifiable(matchingSongs),
      artists: List<ArtistSummary>.unmodifiable(matchingArtists),
      albums: List<AlbumSummary>.unmodifiable(matchingAlbums),
      playlists: List<Playlist>.unmodifiable(combinedPlaylists),
    );
  }
}
