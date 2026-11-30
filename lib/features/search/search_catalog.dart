import 'package:flutter/foundation.dart';

import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../library/library_models.dart';

/// Grouped local search results across songs, artists, albums, and playlists.
@immutable
class SearchResults {
  /// Creates a [SearchResults] snapshot.
  const SearchResults({
    required this.songs,
    required this.artists,
    required this.albums,
    required this.playlists,
  });

  /// Empty [SearchResults] instance with no matches in any category.
  static const SearchResults empty = SearchResults(
    songs: <Track>[],
    artists: <ArtistSummary>[],
    albums: <AlbumSummary>[],
    playlists: <Playlist>[],
  );

  /// Matching tracks.
  final List<Track> songs;

  /// Matching artists.
  final List<ArtistSummary> artists;

  /// Matching albums.
  final List<AlbumSummary> albums;

  /// Matching smart lists and user playlists.
  final List<Playlist> playlists;

  /// Whether all four result categories are empty.
  bool get isEmpty =>
      songs.isEmpty &&
      artists.isEmpty &&
      albums.isEmpty &&
      playlists.isEmpty;
}

/// Pure case-insensitive substring search across Melodica's local catalog.
abstract final class SearchCatalog {
  /// Filters [tracks] and [playlists] by [query] using case-insensitive
  /// substring matching.
  ///
  /// Returns [SearchResults.empty] when [query] is blank after trimming.
  static SearchResults search({
    required String query,
    required List<Track> tracks,
    required List<Playlist> playlists,
  }) {
    final String normalized = query.trim().toLowerCase();

    if (normalized.isEmpty) {
      return SearchResults.empty;
    }

    final List<Track> matchingSongs = tracks
        .where((Track track) => _matchesTrack(track, normalized))
        .toList(growable: false);

    final List<ArtistSummary> matchingArtists = LibraryCatalog.groupArtists(
      tracks,
    )
        .where(
          (ArtistSummary artist) =>
              artist.name.toLowerCase().contains(normalized),
        )
        .toList(growable: false);

    final List<AlbumSummary> matchingAlbums = LibraryCatalog.groupAlbums(tracks)
        .where((AlbumSummary album) => _matchesAlbum(album, normalized))
        .toList(growable: false);

    final List<Playlist> matchingPlaylists = playlists
        .where(
          (Playlist playlist) =>
              playlist.name.toLowerCase().contains(normalized),
        )
        .toList(growable: false);

    return SearchResults(
      songs: List<Track>.unmodifiable(matchingSongs),
      artists: List<ArtistSummary>.unmodifiable(matchingArtists),
      albums: List<AlbumSummary>.unmodifiable(matchingAlbums),
      playlists: List<Playlist>.unmodifiable(matchingPlaylists),
    );
  }

  /// Returns `true` when [track] matches [normalizedQuery] in title, artist,
  /// album artist, or album name.
  static bool _matchesTrack(Track track, String normalizedQuery) {
    return track.title.toLowerCase().contains(normalizedQuery) ||
        track.artist.toLowerCase().contains(normalizedQuery) ||
        (track.albumArtist?.toLowerCase().contains(normalizedQuery) ?? false) ||
        track.album.toLowerCase().contains(normalizedQuery);
  }

  /// Returns `true` when [album] matches [normalizedQuery] in title or artist.
  static bool _matchesAlbum(AlbumSummary album, String normalizedQuery) {
    return album.title.toLowerCase().contains(normalizedQuery) ||
        album.artist.toLowerCase().contains(normalizedQuery);
  }
}
