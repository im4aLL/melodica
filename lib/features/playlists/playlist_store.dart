import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import 'smart_lists_query_service.dart';

/// In-memory store managing user playlists and fallback fixture smart lists.
class PlaylistStore {
  /// Creates a [PlaylistStore] seeded with [initialPlaylists] or
  /// [MockFixtures.playlists] user entries.
  PlaylistStore({
    List<Playlist>? initialPlaylists,
  }) : _userPlaylists = List<Playlist>.of(
          (initialPlaylists ?? MockFixtures.playlists)
              .where((Playlist item) => item.kind == PlaylistKind.user),
        );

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

  /// Builds the 3 pinned smart lists derived from [tracks] using the same
  /// recency limit and ordering rules as [SmartListsQueryService].
  List<Playlist> buildSmartLists(List<Track> tracks) {
    final DateTime anchor = SmartListsQueryService.systemAnchor;

    final List<Track> sortedFavorites = tracks
        .where((Track item) => item.isFavorite)
        .toList(growable: false)
      ..sort(_compareTitleThenId);
    final List<String> favoriteIds = sortedFavorites
        .map((Track item) => item.id)
        .toList(growable: false);

    final List<Track> sortedAdded = List<Track>.of(tracks)
      ..sort((Track a, Track b) {
        final int dateCompare = b.dateAdded.compareTo(a.dateAdded);
        return dateCompare != 0 ? dateCompare : _compareTitleThenId(a, b);
      });
    final List<String> recentAddedIds = sortedAdded
        .take(SmartListsQueryService.defaultRecencyLimit)
        .map((Track item) => item.id)
        .toList(growable: false);

    final List<Track> sortedPlayed = tracks
        .where((Track item) => item.lastPlayedAt != null)
        .toList(growable: true)
      ..sort((Track a, Track b) {
        final int playCompare = b.lastPlayedAt!.compareTo(a.lastPlayedAt!);
        return playCompare != 0 ? playCompare : _compareTitleThenId(a, b);
      });
    final List<String> recentPlayedIds = sortedPlayed
        .take(SmartListsQueryService.defaultRecencyLimit)
        .map((Track item) => item.id)
        .toList(growable: false);

    return List<Playlist>.unmodifiable(<Playlist>[
      Playlist(
        id: SmartListsSnapshot.favoritesId,
        name: 'Favorites',
        kind: PlaylistKind.favorites,
        trackIds: List<String>.unmodifiable(favoriteIds),
        createdAt: anchor,
        updatedAt: anchor,
      ),
      Playlist(
        id: SmartListsSnapshot.recentlyAddedId,
        name: 'Recently Added',
        kind: PlaylistKind.recentlyAdded,
        trackIds: List<String>.unmodifiable(recentAddedIds),
        createdAt: anchor,
        updatedAt: anchor,
      ),
      Playlist(
        id: SmartListsSnapshot.recentlyPlayedId,
        name: 'Recently Played',
        kind: PlaylistKind.recentlyPlayed,
        trackIds: List<String>.unmodifiable(recentPlayedIds),
        createdAt: anchor,
        updatedAt: anchor,
      ),
    ]);
  }

  /// Looks up a user playlist directly by [playlistId] without building smart
  /// lists, returning `null` if absent.
  Playlist? findUserPlaylistById(String playlistId) {
    for (final Playlist userPlaylist in _userPlaylists) {
      if (userPlaylist.id == playlistId) {
        return userPlaylist;
      }
    }

    return null;
  }

  /// Replaces a single user playlist matching [playlist.id] in place, or
  /// inserts it at [insertIndex] when absent (used for targeted rollback).
  void upsertUserPlaylist(Playlist playlist, {int? insertIndex}) {
    final int existingIndex = _indexOfUserPlaylist(playlist.id);

    if (existingIndex >= 0) {
      _userPlaylists[existingIndex] = playlist;
      return;
    }

    final int targetIndex = (insertIndex ?? _userPlaylists.length).clamp(
      0,
      _userPlaylists.length,
    );
    _userPlaylists.insert(targetIndex, playlist);
  }

  /// Returns the zero-based display index of [playlistId], or `-1` if absent.
  int indexOfUserPlaylist(String playlistId) => _indexOfUserPlaylist(playlistId);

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
  /// [newIndex], matching Flutter's `ReorderableListView.onReorderItem`
  /// contract where [newIndex] is already the final target index.
  bool reorderTracks(String playlistId, int oldIndex, int newIndex) {
    final int index = _indexOfUserPlaylist(playlistId);
    if (index < 0) {
      return false;
    }

    final List<String> updated = List<String>.of(_userPlaylists[index].trackIds);

    if (oldIndex < 0 ||
        oldIndex >= updated.length ||
        newIndex < 0 ||
        newIndex >= updated.length ||
        oldIndex == newIndex) {
      return false;
    }

    final String movedId = updated.removeAt(oldIndex);
    updated.insert(newIndex, movedId);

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

  /// Compares tracks case-insensitively by title, then by ID.
  static int _compareTitleThenId(Track a, Track b) {
    final int titleCompare = a.title.toLowerCase().compareTo(
      b.title.toLowerCase(),
    );
    return titleCompare != 0 ? titleCompare : a.id.compareTo(b.id);
  }

  /// Returns the index of [playlistId] in [_userPlaylists], or `-1` if absent.
  int _indexOfUserPlaylist(String playlistId) {
    return _userPlaylists.indexWhere((Playlist item) => item.id == playlistId);
  }
}
