import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';

/// In-memory store managing user playlists and dynamic smart lists for Phase 1.
class PlaylistStore {
  /// Creates a [PlaylistStore] seeded with [initialPlaylists] or
  /// [MockFixtures.playlists] user entries.
  PlaylistStore({
    List<Playlist>? initialPlaylists,
  }) : _userPlaylists = List<Playlist>.of(
          (initialPlaylists ?? MockFixtures.playlists)
              .where((Playlist item) => item.kind == PlaylistKind.user),
        );

  /// Maximum number of tracks surfaced in automatic recency smart lists.
  static const int _smartListLimit = 10;

  final List<Playlist> _userPlaylists;
  int _nextIdCounter = 1;

  /// Unmodifiable list of user-created playlists in display order.
  List<Playlist> get userPlaylists =>
      List<Playlist>.unmodifiable(_userPlaylists);

  /// Replaces all stored user playlists with [playlists].
  void replaceAll(List<Playlist> playlists) {
    _userPlaylists
      ..clear()
      ..addAll(
        playlists.where((Playlist item) => item.kind == PlaylistKind.user),
      );
  }

  /// Builds the 3 pinned smart lists derived from [tracks].
  List<Playlist> buildSmartLists(List<Track> tracks) {
    final DateTime anchor = DateTime(2026, 11, 29);

    final List<String> favoriteIds = tracks
        .where((Track item) => item.isFavorite)
        .map((Track item) => item.id)
        .toList(growable: false);

    final List<Track> sortedAdded = List<Track>.of(tracks)
      ..sort((Track a, Track b) => b.dateAdded.compareTo(a.dateAdded));
    final List<String> recentAddedIds = sortedAdded
        .take(_smartListLimit)
        .map((Track item) => item.id)
        .toList(growable: false);

    final List<Track> sortedPlayed = tracks
        .where((Track item) => item.lastPlayedAt != null)
        .toList(growable: true)
      ..sort(
        (Track a, Track b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!),
      );
    final List<String> recentPlayedIds = sortedPlayed
        .take(_smartListLimit)
        .map((Track item) => item.id)
        .toList(growable: false);

    return List<Playlist>.unmodifiable(<Playlist>[
      Playlist(
        id: 'pl_favorites',
        name: 'Favorites',
        kind: PlaylistKind.favorites,
        trackIds: List<String>.unmodifiable(favoriteIds),
        createdAt: DateTime(2026, 11, 1),
        updatedAt: anchor,
      ),
      Playlist(
        id: 'pl_recent_added',
        name: 'Recently Added',
        kind: PlaylistKind.recentlyAdded,
        trackIds: List<String>.unmodifiable(recentAddedIds),
        createdAt: DateTime(2026, 11, 1),
        updatedAt: anchor,
      ),
      Playlist(
        id: 'pl_recent_played',
        name: 'Recently Played',
        kind: PlaylistKind.recentlyPlayed,
        trackIds: List<String>.unmodifiable(recentPlayedIds),
        createdAt: DateTime(2026, 11, 1),
        updatedAt: anchor,
      ),
    ]);
  }

  /// Resolves the live [Playlist] snapshot for [playlistId] from [tracks],
  /// returning `null` if a user playlist was deleted.
  Playlist? findById(String playlistId, List<Track> tracks) {
    for (final Playlist smart in buildSmartLists(tracks)) {
      if (smart.id == playlistId) {
        return smart;
      }
    }

    for (final Playlist userPlaylist in _userPlaylists) {
      if (userPlaylist.id == playlistId) {
        return userPlaylist;
      }
    }

    return null;
  }

  /// Resolves ordered [Track] instances belonging to [playlist] from [tracks].
  List<Track> tracksForPlaylist(Playlist playlist, List<Track> tracks) {
    final Map<String, Track> byId = <String, Track>{
      for (final Track track in tracks) track.id: track,
    };

    final Playlist? live = findById(playlist.id, tracks);
    final List<String> ids = live?.trackIds ?? playlist.trackIds;

    return ids
        .map((String id) => byId[id])
        .whereType<Track>()
        .toList(growable: false);
  }

  /// Creates a new user playlist with [name] and optional [initialTrackIds].
  ///
  /// Throws an [ArgumentError] if [name] is blank after trimming.
  Playlist createPlaylist(
    String name, {
    List<String> initialTrackIds = const <String>[],
  }) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Playlist name cannot be empty');
    }

    final DateTime now = DateTime.now();
    final Playlist created = Playlist(
      id: 'pl_user_${now.microsecondsSinceEpoch}_${_nextIdCounter++}',
      name: trimmed,
      kind: PlaylistKind.user,
      trackIds: List<String>.unmodifiable(initialTrackIds),
      createdAt: now,
      updatedAt: now,
    );
    _userPlaylists.add(created);
    return created;
  }

  /// Renames the user playlist matching [playlistId] to [newName].
  ///
  /// Returns `true` when the playlist was found and renamed.
  bool renamePlaylist(String playlistId, String newName) {
    final String trimmed = newName.trim();
    if (trimmed.isEmpty) {
      return false;
    }

    final int index = _indexOfUserPlaylist(playlistId);
    if (index < 0) {
      return false;
    }

    _userPlaylists[index] = _userPlaylists[index].copyWith(
      name: trimmed,
      updatedAt: DateTime.now(),
    );
    return true;
  }

  /// Deletes the user playlist matching [playlistId].
  ///
  /// Smart lists cannot be deleted and return `false`.
  bool deletePlaylist(String playlistId) {
    final int previousLength = _userPlaylists.length;
    _userPlaylists.removeWhere((Playlist item) => item.id == playlistId);
    return _userPlaylists.length != previousLength;
  }

  /// Reorders a track inside user playlist [playlistId] from [oldIndex] to
  /// [newIndex], following Flutter's `ReorderableListView.onReorderItem`
  /// contract (or adjusting when [adjustForReorderable] is true).
  bool reorderTracks(
    String playlistId,
    int oldIndex,
    int newIndex, {
    bool adjustForReorderable = false,
  }) {
    final int index = _indexOfUserPlaylist(playlistId);
    if (index < 0) {
      return false;
    }

    final List<String> updated = List<String>.of(_userPlaylists[index].trackIds);
    int targetIndex = newIndex;
    if (adjustForReorderable && oldIndex < targetIndex) {
      targetIndex -= 1;
    }

    if (oldIndex < 0 ||
        oldIndex >= updated.length ||
        targetIndex < 0 ||
        targetIndex >= updated.length ||
        oldIndex == targetIndex) {
      return false;
    }

    final String movedId = updated.removeAt(oldIndex);
    updated.insert(targetIndex, movedId);

    _userPlaylists[index] = _userPlaylists[index].copyWith(
      trackIds: List<String>.unmodifiable(updated),
      updatedAt: DateTime.now(),
    );
    return true;
  }

  /// Removes [trackId] from user playlist [playlistId].
  bool removeTrackFromPlaylist(String playlistId, String trackId) {
    final int index = _indexOfUserPlaylist(playlistId);
    if (index < 0) {
      return false;
    }

    final List<String> updated = List<String>.of(_userPlaylists[index].trackIds);
    final bool removed = updated.remove(trackId);
    if (!removed) {
      return false;
    }

    _userPlaylists[index] = _userPlaylists[index].copyWith(
      trackIds: List<String>.unmodifiable(updated),
      updatedAt: DateTime.now(),
    );
    return true;
  }

  /// Synchronizes [trackId] membership across all user playlists so it is
  /// present in every playlist whose ID is in [selectedPlaylistIds] and absent
  /// from all others.
  bool setTrackPlaylists(String trackId, Set<String> selectedPlaylistIds) {
    bool changed = false;
    final DateTime now = DateTime.now();

    for (int i = 0; i < _userPlaylists.length; i++) {
      final Playlist playlist = _userPlaylists[i];
      final bool shouldContain = selectedPlaylistIds.contains(playlist.id);
      final bool currentlyContains = playlist.trackIds.contains(trackId);

      if (shouldContain && !currentlyContains) {
        _userPlaylists[i] = playlist.copyWith(
          trackIds: List<String>.unmodifiable(<String>[
            ...playlist.trackIds,
            trackId,
          ]),
          updatedAt: now,
        );
        changed = true;
      } else if (!shouldContain && currentlyContains) {
        _userPlaylists[i] = playlist.copyWith(
          trackIds: List<String>.unmodifiable(
            playlist.trackIds.where((String id) => id != trackId),
          ),
          updatedAt: now,
        );
        changed = true;
      }
    }

    return changed;
  }

  /// Removes [trackId] from every user playlist when deleted from the library.
  void removeTrackFromAll(String trackId) {
    for (int i = 0; i < _userPlaylists.length; i++) {
      final Playlist playlist = _userPlaylists[i];
      if (!playlist.trackIds.contains(trackId)) {
        continue;
      }

      _userPlaylists[i] = playlist.copyWith(
        trackIds: List<String>.unmodifiable(
          playlist.trackIds.where((String id) => id != trackId),
        ),
        updatedAt: DateTime.now(),
      );
    }
  }

  /// Returns the index of [playlistId] in [_userPlaylists], or `-1` if absent.
  int _indexOfUserPlaylist(String playlistId) {
    return _userPlaylists.indexWhere((Playlist item) => item.id == playlistId);
  }
}
