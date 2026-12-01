import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/artwork/artwork_cache_service.dart';
import '../../core/database/playlist_repository.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../playlists/playlist_catalog.dart';
import '../playlists/smart_list_catalog.dart';
import '../playlists/smart_lists_query_service.dart';
import '../search/library_search_service.dart';
import '../search/search_catalog.dart';
import 'track_catalog.dart';

/// Thin coordinator composing [TrackCatalog], [PlaylistCatalog],
/// [SmartListCatalog], and [LibrarySearchService] behind a single
/// [ChangeNotifier] for UI screens and playback.
class LibraryCatalogController extends ChangeNotifier {
  /// Creates a [LibraryCatalogController] with optional SQLite repositories.
  ///
  /// When [trackRepository] and [playlistRepository] are omitted, operates
  /// purely in memory using [tracks] and [playlists] for standalone/fixture
  /// flows.
  LibraryCatalogController({
    List<Track>? tracks,
    List<Playlist>? playlists,
    TrackRepository? trackRepository,
    PlaylistRepository? playlistRepository,
    ArtworkCacheService? artworkCacheService,
    DateTime Function()? clock,
  }) : _searchService = trackRepository != null
           ? LibrarySearchService(
               trackRepository: trackRepository,
               playlistRepository: playlistRepository,
             )
           : null {
    _tracks = TrackCatalog(
      tracks: tracks,
      trackRepository: trackRepository,
      artworkCacheService: artworkCacheService,
      clock: clock,
      onMutated: _handleMutated,
      onFailure: _recordFailure,
      onTrackPersisted: _handleTrackPersisted,
    );
    _playlists = PlaylistCatalog(
      initialPlaylists: playlists,
      playlistRepository: playlistRepository,
      clock: clock,
      onMutated: _handleMutated,
      onFailure: _recordFailure,
    );
    _smartLists = SmartListCatalog(
      trackRepository: trackRepository,
      awaitTrackWrites: _tracks.flush,
      buildFallback: () => _playlists.buildFallbackSmartLists(_tracks.tracks),
      onUpdated: _handleSmartListsUpdated,
      onFailure: _recordFailure,
    );
  }

  late final TrackCatalog _tracks;
  late final PlaylistCatalog _playlists;
  late final SmartListCatalog _smartLists;
  final LibrarySearchService? _searchService;
  final StreamController<PersistenceFailure> _failureController =
      StreamController<PersistenceFailure>.broadcast();

  PersistenceFailure? _lastError;
  final Set<Future<void>> _activeSearches = <Future<void>>{};
  int _catalogVersion = 0;
  bool _disposed = false;

  /// Stream of recoverable catalog persistence failures for shell snackbars.
  Stream<PersistenceFailure> get failureStream => _failureController.stream;

  /// Most recent catalog persistence failure, or `null` when healthy.
  PersistenceFailure? get lastError => _lastError;

  /// Whether this catalog is backed by live SQLite search queries.
  bool get hasLiveSearch => _searchService != null;

  /// Monotonically increasing counter incremented whenever tracks, favorites,
  /// smart lists, or playlists change (excluding playback position ticks).
  int get catalogVersion => _catalogVersion;

  /// All local tracks currently loaded in the catalog.
  List<Track> get tracks => _tracks.tracks;

  /// User-created playlists in display order.
  List<Playlist> get userPlaylists => _playlists.userPlaylists;

  /// Built-in smart lists backed by live SQLite queries when loaded, or
  /// memoized fallback derivation in standalone mode.
  List<Playlist> get smartLists => _smartLists.smartLists(_catalogVersion);

  /// Combined smart lists and user playlists.
  List<Playlist> get playlists =>
      List<Playlist>.unmodifiable(<Playlist>[...smartLists, ...userPlaylists]);

  /// Returns the [Track] matching [trackId] in O(1) time, or `null` if absent.
  Track? findTrackById(String trackId) => _tracks.findById(trackId);

  /// Resolves [trackIds] into [Track] objects in O(n) time, ensuring
  /// [fallback] is included when present.
  List<Track> tracksForIds(List<String> trackIds, {Track? fallback}) =>
      _tracks.tracksForIds(trackIds, fallback: fallback);

  /// Resolves persisted [trackIds] authoritatively from SQLite when configured.
  Future<List<Track>> resolveTracksForRestore(List<String> trackIds) =>
      _tracks.resolveTracksForRestore(trackIds);

  /// Replaces the in-memory tracks (and optionally [playlists]) after a SQLite
  /// load or MediaStore sync, scheduling a live smart-list refresh.
  void replaceCatalog({
    required List<Track> tracks,
    List<Playlist>? playlists,
  }) {
    _tracks.replaceTracks(tracks);

    if (playlists != null) {
      _playlists.replaceAll(playlists);
    }

    _handleMutated();
    _smartLists.scheduleRefresh();
  }

  /// Temporarily retains [track] in memory while an active-track engine queue
  /// removal is still in flight so `currentTrack` does not flicker to `null`.
  void retainTransientTrack(Track track) =>
      _tracks.retainTransientTrack(track);

  /// Retains [track] solely for active-track lookup without adding it to
  /// [tracks], keeping the player UI populated when engine removal is deferred.
  void retainDetachedActiveTrack(Track track) {
    _tracks.retainDetachedActiveTrack(track);
    _safeNotify();
  }

  /// Removes a previously retained transient track [trackId] and notifies
  /// listeners.
  void dropTransientTrack(String trackId) {
    if (_tracks.dropTransientTrack(trackId)) {
      _safeNotify();
    }
  }

  /// Removes [trackId] from memory and all user playlists, scheduling a live
  /// smart-list refresh.
  void removeTrackFromMemory(String trackId) {
    _tracks.removeTrack(trackId);
    _playlists.removeTrackFromAll(trackId);
    _handleMutated();
    _smartLists.scheduleRefresh();
  }

  /// Toggles the favorite flag for [trackId] and awaits SQLite persistence,
  /// rolling back on failure. Returns the persisted state or `null` on failure.
  Future<bool?> toggleFavorite(String trackId) =>
      _tracks.toggleFavorite(trackId);

  /// Updates the editable metadata ([title], [artist], [album]) for [trackId],
  /// persists it to SQLite when wired, and rolls back on failure.
  ///
  /// Returns the updated [Track] on success, or `null` if [trackId] was not
  /// found or persistence failed.
  Future<Track?> updateTrackMetadata({
    required String trackId,
    required String title,
    required String artist,
    required String album,
    Uint8List? artworkBytes,
    ArtworkCacheService? artworkCacheService,
  }) =>
      _tracks.updateTrackMetadata(
        trackId: trackId,
        title: title,
        artist: artist,
        album: album,
        artworkBytes: artworkBytes,
        artworkCacheService: artworkCacheService,
      );

  /// Updates in-memory playback counters and persists to SQLite when wired.
  void recordTrackPlayback(String trackId) {
    _tracks.recordTrackPlayback(trackId);
    _handleMutated();
  }

  /// Resolves the live [Playlist] snapshot for [playlistId], or `null` if
  /// not found.
  Playlist? findPlaylistById(String playlistId) {
    if (SmartListsSnapshot.allIds.contains(playlistId)) {
      return _smartLists.findById(playlistId, _catalogVersion);
    }

    return _playlists.findUserPlaylistById(playlistId);
  }

  /// Resolves the ordered [Track] instances belonging to [playlist] in O(n).
  List<Track> tracksForPlaylist(Playlist playlist) {
    if (playlist.isSmartList) {
      final List<Track>? liveTracks = _smartLists.liveTracksForId(playlist.id);

      if (liveTracks != null) {
        return liveTracks;
      }

      final Playlist? fallback = findPlaylistById(playlist.id);
      return _tracks.tracksForIds(fallback?.trackIds ?? playlist.trackIds);
    }

    final Playlist? live = _playlists.findUserPlaylistById(playlist.id);
    return _tracks.tracksForIds(live?.trackIds ?? playlist.trackIds);
  }

  /// Creates a new user playlist named [name] and awaits SQLite persistence.
  Future<Playlist?> createPlaylist(
    String name, {
    List<String> initialTrackIds = const <String>[],
  }) => _playlists.createPlaylist(name, initialTrackIds: initialTrackIds);

  /// Renames user playlist [playlistId] to [newName] and awaits SQLite
  /// persistence.
  Future<bool> renamePlaylist(String playlistId, String newName) =>
      _playlists.renamePlaylist(playlistId, newName);

  /// Deletes user playlist [playlistId] without touching audio files and awaits
  /// SQLite persistence.
  Future<bool> deletePlaylist(String playlistId) =>
      _playlists.deletePlaylist(playlistId);

  /// Reorders a track inside user playlist [playlistId] and awaits SQLite
  /// persistence.
  Future<bool> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) => _playlists.reorderPlaylistTracks(playlistId, oldIndex, newIndex);

  /// Removes [trackId] from user playlist [playlistId] and awaits SQLite
  /// persistence.
  Future<bool> removeTrackFromPlaylist(String playlistId, String trackId) =>
      _playlists.removeTrackFromPlaylist(playlistId, trackId);

  /// Synchronizes [trackId] membership across all user playlists and awaits
  /// SQLite persistence.
  Future<bool> setTrackPlaylists(
    String trackId,
    Set<String> selectedPlaylistIds,
  ) => _playlists.setTrackPlaylists(trackId, selectedPlaylistIds);

  /// Queries Songs, Artists, Albums, and Playlists using live SQLite queries
  /// when repositories are wired, or falls back to in-memory [SearchCatalog].
  Future<SearchResults> searchLibrary(String query) {
    final LibrarySearchService? searchService = _searchService;

    if (searchService == null) {
      return Future<SearchResults>.value(
        SearchCatalog.search(
          query: query,
          tracks: _tracks.tracks,
          playlists: playlists,
        ),
      );
    }

    final Future<SearchResults> future = _runLiveSearch(searchService, query);
    final Future<void> tracked = future.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _activeSearches.add(tracked);
    unawaited(tracked.whenComplete(() => _activeSearches.remove(tracked)));
    return future;
  }

  /// Refreshes built-in Smart Lists directly from SQLite when wired.
  Future<void> refreshSmartLists() => _smartLists.refresh();

  /// Waits for all queued track writes, playlist writes, smart-list refreshes,
  /// and active searches to settle.
  Future<void> flushPendingWrites() async {
    while (true) {
      await _tracks.flush();
      await _playlists.flush();
      await _smartLists.flush();

      if (_activeSearches.isEmpty) {
        return;
      }

      await Future.wait(_activeSearches.toList(growable: false));

      if (_activeSearches.isEmpty) {
        return;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _tracks.dispose();
    _playlists.dispose();
    _smartLists.dispose();
    unawaited(_failureController.close());
    super.dispose();
  }

  /// Flushes pending catalog writes and smart-list refreshes before executing
  /// [searchService] so playlist results reflect fresh smart-list counts.
  Future<SearchResults> _runLiveSearch(
    LibrarySearchService searchService,
    String query,
  ) async {
    await _tracks.flush();
    await _playlists.flush();
    await _smartLists.flush();

    return searchService.search(
      query: query,
      smartLists: smartLists,
      fallbackUserPlaylists: userPlaylists,
    );
  }

  /// Increments [_catalogVersion] and notifies listeners.
  void _handleMutated() {
    _catalogVersion++;
    _safeNotify();
  }

  /// Schedules a smart-list refresh after a persisted track mutation.
  void _handleTrackPersisted() {
    _smartLists.scheduleRefresh();
  }

  /// Bumps [_catalogVersion] and notifies listeners after a live SQLite
  /// smart-list refresh succeeds.
  void _handleSmartListsUpdated() {
    _handleMutated();
  }

  /// Records [failure] and broadcasts it to shell snackbar listeners.
  void _recordFailure(PersistenceFailure failure) {
    if (_disposed) {
      return;
    }

    _lastError = failure;
    if (!_failureController.isClosed) {
      _failureController.add(failure);
    }
  }

  /// Calls [notifyListeners] only when this controller has not been disposed.
  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }
}
