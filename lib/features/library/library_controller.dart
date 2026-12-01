import 'package:flutter/foundation.dart';

import '../../core/database/playlist_repository.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/playlist.dart';
import '../../core/models/track.dart';
import '../../core/platform/media_storage/media_storage_gateway.dart';
import '../../core/platform/media_storage/media_storage_models.dart';
import '../player/mock_playback_controller.dart';
import 'library_models.dart';
import 'library_sync_service.dart';

/// Coordinates runtime media permissions, MediaStore library synchronization,
/// SQLite persistence, and confirmed device file deletion for the UI layer.
class LibraryController extends ChangeNotifier {
  /// Creates a [LibraryController].
  LibraryController({
    required this._mediaStorageGateway,
    required this._syncService,
    required this._trackRepository,
    required this._playlistRepository,
    required this._playbackController,
    MediaPermissionStatus initialPermissionStatus =
        MediaPermissionStatus.denied,
  }) : _permissionStatus = initialPermissionStatus;

  final MediaStorageGateway _mediaStorageGateway;
  final LibrarySyncService _syncService;
  final TrackRepository _trackRepository;
  final PlaylistRepository _playlistRepository;
  final MockPlaybackController _playbackController;

  MediaPermissionStatus _permissionStatus;
  bool _isSyncing = false;
  bool _isImporting = false;
  bool _hasInitialized = false;
  bool _disposed = false;
  LibrarySyncResult? _lastSyncResult;
  String? _lastError;
  Future<void>? _activeInitFuture;
  Future<LibrarySyncResult?>? _activeSyncFuture;
  int _loadTracksEpoch = 0;

  /// Current audio storage permission status.
  MediaPermissionStatus get permissionStatus => _permissionStatus;

  /// Whether a MediaStore scan/sync is currently in progress.
  bool get isSyncing => _isSyncing;

  /// Whether a local audio import is currently copying files.
  bool get isImporting => _isImporting;

  /// Whether [initializeAndSync] has completed at least once.
  bool get hasInitialized => _hasInitialized;

  /// Result of the most recent completed sync pass, if any.
  LibrarySyncResult? get lastSyncResult => _lastSyncResult;

  /// Last error message surfaced during permission checks or sync, if any.
  String? get lastError => _lastError;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Loads cached SQLite tracks and playlists, checks runtime audio
  /// permission, and triggers a lightweight automatic sync when granted.
  Future<void> initializeAndSync() async {
    final Future<void>? inFlight = _activeInitFuture;

    if (inFlight != null) {
      return inFlight;
    }

    final Future<void> future = _initializeAndSyncInternal();
    _activeInitFuture = future;

    try {
      await future;
    } finally {
      _activeInitFuture = null;
    }
  }

  /// Performs the guarded initial SQLite load, permission check, and sync.
  Future<void> _initializeAndSyncInternal() async {
    await _loadFromDatabase();

    try {
      final MediaPermissionStatus status =
          await _mediaStorageGateway.checkPermissionStatus();
      _permissionStatus = status;
      _hasInitialized = true;
      _lastError = null;
      _safeNotify();

      if (status == MediaPermissionStatus.granted) {
        await rescanLibrary();
      }
    } catch (error) {
      _hasInitialized = true;
      _lastError = error.toString();
      _safeNotify();
    }

    await _playbackController.restorePersistedPlaybackState();
  }

  /// Prompts the user for runtime audio permission and immediately syncs
  /// `Music/Melodica/` if access is granted.
  Future<MediaPermissionStatus> requestPermission() async {
    try {
      final MediaPermissionStatus status =
          await _mediaStorageGateway.requestPermission();
      _permissionStatus = status;
      _lastError = null;
      _safeNotify();

      if (status == MediaPermissionStatus.granted) {
        await rescanLibrary();
      }

      return status;
    } catch (error) {
      _lastError = error.toString();
      _safeNotify();
      return _permissionStatus;
    }
  }

  /// Opens the operating system's App Settings page for manual permission
  /// recovery.
  Future<bool> openAppSettings() {
    return _mediaStorageGateway.openAppPermissionSettings();
  }

  /// Re-checks permission status when the app returns to the foreground.
  ///
  /// When permission was revoked while backgrounded, pauses active playback so
  /// the player does not fail on revoked MediaStore URIs. When permission is
  /// granted, runs a lightweight rescan so files added, renamed, or deleted
  /// externally while backgrounded stay synchronized with SQLite, playlists,
  /// and the active playback queue.
  Future<void> refreshPermissionOnResume() async {
    try {
      final MediaPermissionStatus previous = _permissionStatus;
      final MediaPermissionStatus current =
          await _mediaStorageGateway.checkPermissionStatus();
      _permissionStatus = current;

      if (previous == MediaPermissionStatus.granted &&
          current != MediaPermissionStatus.granted) {
        _playbackController.pausePlayback();
      }

      _safeNotify();

      if (current == MediaPermissionStatus.granted) {
        await rescanLibrary();
      }
    } catch (error) {
      _lastError = error.toString();
      _safeNotify();
    }
  }

  /// Runs a full `Music/Melodica/` MediaStore scan and SQLite sync when
  /// permission is granted, returning `null` if permission is not granted.
  Future<LibrarySyncResult?> rescanLibrary() async {
    final Future<LibrarySyncResult?>? inFlight = _activeSyncFuture;

    if (inFlight != null) {
      return inFlight;
    }

    final Future<LibrarySyncResult?> future = _rescanInternal();
    _activeSyncFuture = future;

    try {
      return await future;
    } finally {
      _activeSyncFuture = null;
    }
  }

  /// Opens the platform's multi-file audio picker and returns metadata for the
  /// user's selection, or an empty list if cancelled or an import is already
  /// running.
  Future<List<PickedLocalAudioFile>> pickLocalAudioFiles() async {
    if (_isImporting) {
      return const <PickedLocalAudioFile>[];
    }

    try {
      _lastError = null;
      return await _mediaStorageGateway.pickLocalAudioFiles();
    } catch (error) {
      _lastError = error.toString();
      _safeNotify();
      return const <PickedLocalAudioFile>[];
    }
  }

  /// Copies [files] into `Music/Melodica/`, optionally deleting each original
  /// after its copy succeeds, and rescans the library so imported tracks appear
  /// immediately.
  Future<LocalAudioImportResult?> importPickedAudioFiles({
    required List<PickedLocalAudioFile> files,
    required bool deleteSourcesAfterImport,
  }) async {
    if (_isImporting || files.isEmpty) {
      return null;
    }

    _isImporting = true;
    _lastError = null;
    _safeNotify();

    try {
      final LocalAudioImportResult result =
          await _mediaStorageGateway.importPickedAudioFiles(
        sourceUris: files.map((PickedLocalAudioFile file) => file.uri).toList(),
        deleteSourcesAfterImport: deleteSourcesAfterImport,
      );

      if (result.importedCount > 0) {
        await rescanLibrary();
      }

      return result;
    } catch (error) {
      _lastError = error.toString();
      _safeNotify();
      return null;
    } finally {
      _isImporting = false;
      _safeNotify();
    }
  }

  /// Deletes [track] from device storage via MediaStore and removes its SQLite
  /// `tracks` and `playlist_tracks` records when deletion succeeds.
  Future<bool> deleteTrackFromDevice(Track track) async {
    try {
      final bool deleted = await _syncService.deleteTrackFromDevice(track);

      if (!deleted) {
        return false;
      }

      final bool existedInPlayback = _playbackController.tracks.any(
        (Track item) => item.id == track.id,
      );
      final bool removedFromPlayback = await _playbackController.removeTrack(
        track.id,
      );

      await _playbackController.flushPendingWrites();

      if (existedInPlayback && !removedFromPlayback) {
        final List<Track> tracks = await _trackRepository.getAllTracks();
        final List<Playlist> playlists =
            await _playlistRepository.getAllPlaylists();
        _playbackController.catalog.replaceCatalog(
          tracks: tracks,
          playlists: playlists,
        );
        if (_playbackController.state.currentTrackId == track.id) {
          _playbackController.catalog.retainDetachedActiveTrack(track);
        }
        _lastError =
            'Deleted "${track.title}" from device; playback queue will update on next start.';
        _safeNotify();
        return true;
      }

      await _loadPlaylistsIntoController();
      _lastError = null;
      _safeNotify();
      return true;
    } catch (error) {
      _lastError = error.toString();
      _safeNotify();
      return false;
    }
  }

  /// Reloads tracks from SQLite ordered by [sortOrder] and updates the
  /// playback controller's live library list without overwriting user playlists.
  Future<void> loadTracks({
    SongSortOrder sortOrder = SongSortOrder.titleAsc,
  }) async {
    final int requestEpoch = ++_loadTracksEpoch;
    final TrackSortOrder sqlOrder = switch (sortOrder) {
      SongSortOrder.titleAsc => TrackSortOrder.titleAsc,
      SongSortOrder.recentlyAdded => TrackSortOrder.recentlyAdded,
      SongSortOrder.artist => TrackSortOrder.artist,
    };

    try {
      await _playbackController.flushPendingWrites();

      if (_disposed || requestEpoch != _loadTracksEpoch) {
        return;
      }

      final List<Track> tracks =
          await _trackRepository.getAllTracks(sortOrder: sqlOrder);

      if (_disposed || requestEpoch != _loadTracksEpoch) {
        return;
      }

      _playbackController.replaceLibrary(tracks: tracks);
    } catch (error) {
      if (!_disposed && requestEpoch == _loadTracksEpoch) {
        _lastError = error.toString();
        _safeNotify();
      }
    }
  }

  /// Performs the guarded rescan + SQLite sync operation.
  Future<LibrarySyncResult?> _rescanInternal() async {
    try {
      final MediaPermissionStatus status =
          await _mediaStorageGateway.checkPermissionStatus();
      _permissionStatus = status;

      if (status != MediaPermissionStatus.granted) {
        _safeNotify();
        return null;
      }

      _isSyncing = true;
      _lastError = null;
      _safeNotify();

      final LibrarySyncResult result = await _syncService.sync();
      await _playbackController.flushPendingWrites();
      final List<Playlist> playlists =
          await _playlistRepository.getAllPlaylists();

      _playbackController.replaceLibrary(
        tracks: result.tracks,
        playlists: playlists,
        removedTrackIds: result.removedTrackIds.toSet(),
      );
      _lastSyncResult = result;
      _isSyncing = false;
      _safeNotify();
      return result;
    } catch (error) {
      _isSyncing = false;
      _lastError = error.toString();
      _safeNotify();
      return null;
    }
  }

  /// Loads cached tracks and playlists from SQLite into [_playbackController].
  Future<void> _loadFromDatabase() async {
    try {
      final List<Track> tracks = await _trackRepository.getAllTracks();
      final List<Playlist> playlists =
          await _playlistRepository.getAllPlaylists();
      _playbackController.replaceLibrary(tracks: tracks, playlists: playlists);
    } catch (_) {
      // Ignore initial cache load errors when database is not yet populated.
    }
  }

  /// Reloads playlists from SQLite into [_playbackController] after track
  /// deletions cascade through `playlist_tracks`.
  Future<void> _loadPlaylistsIntoController() async {
    try {
      final List<Playlist> playlists =
          await _playlistRepository.getAllPlaylists();
      _playbackController.replaceLibrary(
        tracks: _playbackController.tracks,
        playlists: playlists,
      );
    } catch (_) {
      // Keep existing in-memory state if reload fails.
    }
  }

  /// Calls [notifyListeners] only when this controller has not been disposed.
  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }
}
