import 'package:flutter/foundation.dart';

import '../../core/database/track_repository.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';

/// Immutable snapshot of Melodica's 3 built-in smart lists queried directly
/// from SQLite.
@immutable
class SmartListsSnapshot {
  /// Creates a [SmartListsSnapshot].
  const SmartListsSnapshot({
    required this.playlists,
    required this.tracksByPlaylistId,
  });

  /// Canonical smart-list ID for Favorites.
  static const String favoritesId = 'pl_favorites';

  /// Canonical smart-list ID for Recently Added.
  static const String recentlyAddedId = 'pl_recent_added';

  /// Canonical smart-list ID for Recently Played.
  static const String recentlyPlayedId = 'pl_recent_played';

  /// Set of all canonical built-in smart-list IDs.
  static const Set<String> allIds = <String>{
    favoritesId,
    recentlyAddedId,
    recentlyPlayedId,
  };

  /// Ordered built-in smart lists: Favorites, Recently Added, Recently Played.
  final List<Playlist> playlists;

  /// Resolved ordered [Track] lists keyed by smart-list ID.
  final Map<String, List<Track>> tracksByPlaylistId;

  /// Returns the smart list matching [playlistId], or `null` if not a smart
  /// list.
  Playlist? findById(String playlistId) {
    for (final Playlist playlist in playlists) {
      if (playlist.id == playlistId) {
        return playlist;
      }
    }

    return null;
  }

  /// Returns the resolved ordered [Track] list for [playlistId], or `null` if
  /// not present in this snapshot.
  List<Track>? tracksForId(String playlistId) => tracksByPlaylistId[playlistId];
}

/// Queries built-in Smart Lists (**Favorites**, **Recently Added**, and
/// **Recently Played**) directly from SQLite via [TrackRepository].
class SmartListsQueryService {
  /// Creates a [SmartListsQueryService] backed by [trackRepository].
  const SmartListsQueryService({
    required this._trackRepository,
    this.recencyLimit = defaultRecencyLimit,
  });

  /// Shared maximum number of tracks returned by recency smart lists across
  /// both SQLite queries and in-memory fixture derivation.
  static const int defaultRecencyLimit = 25;

  /// Stable anchor timestamp used for built-in system smart lists when empty.
  static final DateTime systemAnchor = DateTime.utc(2026, 1, 1);

  final TrackRepository _trackRepository;

  /// Maximum number of tracks loaded for Recently Added and Recently Played.
  final int recencyLimit;

  /// Executes live SQLite queries for Favorites, Recently Added
  /// (`date_added DESC`), and Recently Played (`last_played_at DESC`).
  Future<SmartListsSnapshot> load() async {
    final (
      List<Track> favorites,
      List<Track> recentlyAdded,
      List<Track> recentlyPlayed,
    ) = await (
      _trackRepository.getFavoriteTracks(),
      _trackRepository.getRecentlyAddedTracks(limit: recencyLimit),
      _trackRepository.getRecentlyPlayedTracks(limit: recencyLimit),
    ).wait;

    final Playlist favoritesPlaylist = _buildSmartList(
      id: SmartListsSnapshot.favoritesId,
      name: 'Favorites',
      kind: PlaylistKind.favorites,
      tracks: favorites,
      updatedAt: _latestDateAdded(favorites),
    );
    final Playlist recentlyAddedPlaylist = _buildSmartList(
      id: SmartListsSnapshot.recentlyAddedId,
      name: 'Recently Added',
      kind: PlaylistKind.recentlyAdded,
      tracks: recentlyAdded,
      updatedAt: recentlyAdded.isNotEmpty
          ? recentlyAdded.first.dateAdded
          : systemAnchor,
    );
    final Playlist recentlyPlayedPlaylist = _buildSmartList(
      id: SmartListsSnapshot.recentlyPlayedId,
      name: 'Recently Played',
      kind: PlaylistKind.recentlyPlayed,
      tracks: recentlyPlayed,
      updatedAt: recentlyPlayed.isNotEmpty
          ? (recentlyPlayed.first.lastPlayedAt ?? systemAnchor)
          : systemAnchor,
    );

    return SmartListsSnapshot(
      playlists: List<Playlist>.unmodifiable(<Playlist>[
        favoritesPlaylist,
        recentlyAddedPlaylist,
        recentlyPlayedPlaylist,
      ]),
      tracksByPlaylistId: Map<String, List<Track>>.unmodifiable(
        <String, List<Track>>{
          SmartListsSnapshot.favoritesId: favorites,
          SmartListsSnapshot.recentlyAddedId: recentlyAdded,
          SmartListsSnapshot.recentlyPlayedId: recentlyPlayed,
        },
      ),
    );
  }

  /// Builds a single built-in smart [Playlist] from its resolved [tracks].
  static Playlist _buildSmartList({
    required String id,
    required String name,
    required PlaylistKind kind,
    required List<Track> tracks,
    required DateTime updatedAt,
  }) {
    return Playlist(
      id: id,
      name: name,
      kind: kind,
      trackIds: List<String>.unmodifiable(
        tracks.map((Track track) => track.id),
      ),
      createdAt: systemAnchor,
      updatedAt: updatedAt,
    );
  }

  /// Returns the newest `dateAdded` among [tracks], or [systemAnchor] if empty.
  static DateTime _latestDateAdded(List<Track> tracks) {
    DateTime latest = systemAnchor;

    for (final Track track in tracks) {
      if (track.dateAdded.isAfter(latest)) {
        latest = track.dateAdded;
      }
    }

    return latest;
  }
}
