import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/artwork/artwork_cache_service.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/models/track.dart';

/// Owns the in-memory track list, an O(1) ID lookup index, favorite toggles,
/// playback history counters, and the serialized track SQLite write chain.
class TrackCatalog {
  /// Creates a [TrackCatalog] with optional SQLite [trackRepository].
  TrackCatalog({
    List<Track>? tracks,
    this._trackRepository,
    this._artworkCacheService,
    DateTime Function()? clock,
    required this._onMutated,
    required this._onFailure,
    this._onTrackPersisted,
  }) : _tracks = List<Track>.of(tracks ?? const <Track>[]),
       _clock = clock ?? DateTime.now {
    _rebuildIndex();
  }

  final List<Track> _tracks;
  final Map<String, Track> _tracksById = <String, Track>{};
  final Map<String, Track> _detachedActiveTracks = <String, Track>{};
  final TrackRepository? _trackRepository;
  final ArtworkCacheService? _artworkCacheService;
  final DateTime Function() _clock;
  final VoidCallback _onMutated;
  final ValueChanged<PersistenceFailure> _onFailure;
  final VoidCallback? _onTrackPersisted;

  Future<void> _writeChain = Future<void>.value();
  bool _disposed = false;

  /// All local tracks currently loaded in memory.
  List<Track> get tracks => List<Track>.unmodifiable(_tracks);

  /// Returns the [Track] matching [trackId] in O(1) time, checking detached
  /// active tracks when playback continues after storage deletion.
  Track? findById(String trackId) =>
      _tracksById[trackId] ?? _detachedActiveTracks[trackId];

  /// Resolves [trackIds] into [Track] objects in O(n) time, ensuring
  /// [fallback] is included when present.
  List<Track> tracksForIds(List<String> trackIds, {Track? fallback}) {
    final List<Track> resolved = <Track>[];

    for (final String id in trackIds) {
      final Track? found = _tracksById[id];

      if (found != null) {
        resolved.add(found);
      } else if (fallback != null && fallback.id == id) {
        resolved.add(fallback);
      }
    }

    return resolved;
  }

  /// Resolves persisted [trackIds] authoritatively from SQLite when configured
  /// and merges any newly fetched tracks into memory.
  Future<List<Track>> resolveTracksForRestore(List<String> trackIds) async {
    final TrackRepository? repository = _trackRepository;

    if (repository == null) {
      return tracksForIds(trackIds);
    }

    final List<Track> fetched = await repository.getTracksByIds(trackIds);

    if (fetched.isNotEmpty) {
      bool addedAny = false;

      for (final Track track in fetched) {
        if (!_tracksById.containsKey(track.id)) {
          _tracks.add(track);
          _tracksById[track.id] = track;
          addedAny = true;
        }
      }

      if (addedAny) {
        _onMutated();
      }
    }

    return fetched;
  }

  /// Replaces the entire in-memory track list with [tracks] and rebuilds the
  /// O(1) lookup index.
  void replaceTracks(List<Track> tracks) {
    _tracks
      ..clear()
      ..addAll(tracks);
    _detachedActiveTracks.clear();
    _rebuildIndex();
  }

  /// Retains [track] solely for active-track metadata resolution ([findById])
  /// without re-adding it to [tracks], so the player UI stays populated while
  /// an engine-refused track finishes playing.
  void retainDetachedActiveTrack(Track track) {
    if (!_tracksById.containsKey(track.id)) {
      _detachedActiveTracks[track.id] = track;
    }
  }

  /// Temporarily retains [track] in memory while an active-track engine queue
  /// removal is still in flight so `currentTrack` does not flicker to `null`.
  void retainTransientTrack(Track track) {
    if (!_tracksById.containsKey(track.id)) {
      _tracks.add(track);
      _tracksById[track.id] = track;
    }
  }

  /// Removes a previously retained transient track [trackId] from memory.
  bool dropTransientTrack(String trackId) {
    if (_tracksById.remove(trackId) == null) {
      return false;
    }

    _tracks.removeWhere((Track item) => item.id == trackId);
    return true;
  }

  /// Removes [trackId] from memory and the lookup index.
  void removeTrack(String trackId) {
    if (_tracksById.remove(trackId) != null) {
      _tracks.removeWhere((Track item) => item.id == trackId);
    }
  }

  /// Toggles the favorite flag for [trackId] optimistically, awaits SQLite
  /// persistence when wired, and rolls back only that track if persistence
  /// fails.
  ///
  /// Returns the persisted favorite state (`true` or `false`), or `null` if
  /// [trackId] was not found or persistence failed.
  Future<bool?> toggleFavorite(String trackId) async {
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);

    if (index < 0) {
      return null;
    }

    final Track previous = _tracks[index];
    final Track updated = previous.copyWith(isFavorite: !previous.isFavorite);
    _tracks[index] = updated;
    _tracksById[trackId] = updated;
    _onMutated();

    final TrackRepository? repository = _trackRepository;

    if (repository == null) {
      return updated.isFavorite;
    }

    final bool persisted = await _enqueueWrite(
      operation: 'persist favorite for $trackId',
      userMessage: 'Could not update favorite for "${updated.title}"',
      action: () => repository.setFavorite(
        trackId,
        isFavorite: updated.isFavorite,
      ),
    );

    if (!persisted) {
      if (!_disposed) {
        final int currentIndex = _tracks.indexWhere(
          (Track item) => item.id == trackId,
        );
        if (currentIndex >= 0 &&
            _tracks[currentIndex].isFavorite == updated.isFavorite) {
          final Track reverted = _tracks[currentIndex].copyWith(
            isFavorite: previous.isFavorite,
          );
          _tracks[currentIndex] = reverted;
          _tracksById[trackId] = reverted;
          _onMutated();
        }
      }
      return null;
    }

    _onTrackPersisted?.call();
    return updated.isFavorite;
  }

  /// Updates the editable metadata ([title], [artist], [album]) and optional
  /// [artworkBytes] for [trackId], marks [Track.hasCustomMetadata] as `true`,
  /// and persists the change to SQLite when wired.
  ///
  /// When [artworkBytes] is non-empty and an [ArtworkCacheService] is
  /// available, caches the downscaled thumbnail and updates
  /// [Track.artworkCachePath], [Track.paletteId], and [Track.hasArtwork].
  /// Rolls back only that track if persistence fails. Returns the updated
  /// [Track] on success, or `null` if [trackId] was not found or persistence
  /// failed.
  Future<Track?> updateTrackMetadata({
    required String trackId,
    required String title,
    required String artist,
    required String album,
    Uint8List? artworkBytes,
    ArtworkCacheService? artworkCacheService,
  }) async {
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);

    if (index < 0) {
      return null;
    }

    final Track previous = _tracks[index];
    final String resolvedTitle = title.trim().isEmpty
        ? previous.title
        : title.trim();
    final String resolvedArtist = artist.trim().isEmpty
        ? 'Unknown Artist'
        : artist.trim();
    final String resolvedAlbum = album.trim().isEmpty
        ? 'Unknown Album'
        : album.trim();

    CachedArtworkResult? cachedArtwork;
    final ArtworkCacheService? cacheService =
        artworkCacheService ?? _artworkCacheService;
    if (cacheService != null &&
        artworkBytes != null &&
        artworkBytes.isNotEmpty) {
      try {
        cachedArtwork = await cacheService.cacheArtworkAndExtractPalette(
          artworkBytes,
          label: resolvedAlbum,
        );
      } catch (_) {
        cachedArtwork = null;
      }
    }

    final Track updated = previous.copyWith(
      title: resolvedTitle,
      artist: resolvedArtist,
      album: resolvedAlbum,
      artworkCachePath: cachedArtwork?.cachePath,
      paletteId: cachedArtwork?.palette?.id,
      hasArtwork: cachedArtwork != null ? true : previous.hasArtwork,
      hasCustomMetadata: true,
    );

    _tracks[index] = updated;
    _tracksById[trackId] = updated;
    _onMutated();

    final TrackRepository? repository = _trackRepository;

    if (repository == null) {
      return updated;
    }

    final bool persisted = await _enqueueWrite(
      operation: 'update metadata for $trackId',
      userMessage: 'Could not save song info for "${updated.title}"',
      action: () => repository.upsertTrack(updated),
    );

    if (!persisted) {
      if (!_disposed) {
        final int currentIndex = _tracks.indexWhere(
          (Track item) => item.id == trackId,
        );
        if (currentIndex >= 0 &&
            _tracks[currentIndex].title == updated.title &&
            _tracks[currentIndex].artist == updated.artist &&
            _tracks[currentIndex].album == updated.album) {
          final Track reverted = _tracks[currentIndex].copyWith(
            title: previous.title,
            artist: previous.artist,
            album: previous.album,
            hasCustomMetadata: previous.hasCustomMetadata,
          );
          _tracks[currentIndex] = reverted;
          _tracksById[trackId] = reverted;
          _onMutated();
        }
      }
      return null;
    }

    _onTrackPersisted?.call();
    return updated;
  }

  /// Updates in-memory playback counters and persists `last_played_at` /
  /// `play_count` to SQLite when wired.
  void recordTrackPlayback(String trackId) {
    final DateTime now = _clock();
    final int index = _tracks.indexWhere((Track item) => item.id == trackId);

    if (index >= 0) {
      final Track updated = _tracks[index].copyWith(
        lastPlayedAt: now,
        playCount: _tracks[index].playCount + 1,
      );
      _tracks[index] = updated;
      _tracksById[trackId] = updated;
    }

    final TrackRepository? repository = _trackRepository;

    if (repository != null) {
      unawaited(
        _enqueueWrite(
          operation: 'record playback for $trackId',
          userMessage: 'Could not update listening history',
          action: () => repository.recordPlayback(trackId, playedAt: now),
        ),
      );
      _onTrackPersisted?.call();
    }
  }

  /// Waits for all queued track SQLite writes to complete.
  Future<void> flush() => _writeChain;

  /// Marks this catalog disposed so late async callbacks do not mutate state.
  void dispose() {
    _disposed = true;
  }

  /// Rebuilds the O(1) [_tracksById] map from [_tracks].
  void _rebuildIndex() {
    _tracksById
      ..clear()
      ..addEntries(
        _tracks.map(
          (Track track) => MapEntry<String, Track>(track.id, track),
        ),
      );
  }

  /// Appends a track-table mutation to [_writeChain] and returns whether it
  /// succeeded.
  Future<bool> _enqueueWrite({
    required String operation,
    required String userMessage,
    required Future<Object?> Function() action,
  }) {
    final Completer<bool> completer = Completer<bool>();

    _writeChain = _writeChain.then((_) async {
      try {
        await action();
        if (!completer.isCompleted) {
          completer.complete(true);
        }
      } catch (error) {
        if (!_disposed) {
          _onFailure(
            PersistenceFailure(
              operation: operation,
              message: userMessage,
              cause: error,
            ),
          );
        }
        if (!completer.isCompleted) {
          completer.complete(false);
        }
      }
    });

    return completer.future;
  }
}
