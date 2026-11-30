import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/artwork/artwork_cache_service.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/track.dart';
import '../../core/platform/media_storage/media_storage_gateway.dart';
import '../../core/platform/media_storage/media_storage_models.dart';
import '../../core/platform/metadata/metadata_models.dart';
import '../../core/platform/metadata/metadata_service.dart';

/// Summary of a completed library synchronization pass between
/// [MediaStorageGateway] and SQLite [TrackRepository].
@immutable
class LibrarySyncResult {
  /// Creates an immutable [LibrarySyncResult].
  const LibrarySyncResult({
    required this.tracks,
    required this.addedCount,
    required this.updatedCount,
    required this.removedTrackIds,
  });

  /// Full sorted list of tracks in SQLite after synchronization.
  final List<Track> tracks;

  /// Number of newly discovered files inserted into SQLite.
  final int addedCount;

  /// Number of existing files updated in SQLite due to file changes.
  final int updatedCount;

  /// Track IDs removed from SQLite because their files no longer exist.
  final List<String> removedTrackIds;

  /// Number of externally deleted tracks removed during this sync pass.
  int get removedCount => removedTrackIds.length;

  /// Total number of tracks indexed after synchronization.
  int get totalCount => tracks.length;

  /// Whether any rows were added, updated, or removed.
  bool get hasChanges =>
      addedCount > 0 || updatedCount > 0 || removedTrackIds.isNotEmpty;
}

/// Synchronizes audio files discovered by [MediaStorageGateway] into SQLite
/// via [TrackRepository] and handles confirmed in-app file deletion.
class LibrarySyncService {
  /// Creates a [LibrarySyncService].
  const LibrarySyncService({
    required this._mediaStorageGateway,
    required this._trackRepository,
    this._metadataService,
    this._artworkCacheService,
  });

  final MediaStorageGateway _mediaStorageGateway;
  final TrackRepository _trackRepository;
  final MetadataService? _metadataService;
  final ArtworkCacheService? _artworkCacheService;

  /// Scans the watched folder via [MediaStorageGateway], inserts newly
  /// discovered files, updates modified files, and removes externally deleted
  /// tracks from `tracks` (cascading to `playlist_tracks`).
  Future<LibrarySyncResult> sync() async {
    final List<ScannedAudioFile> scannedFiles =
        await _mediaStorageGateway.scanWatchedFolder();
    final List<Track> existingTracks = await _trackRepository.getAllTracks();

    final _TrackLookup lookup = _TrackLookup.fromTracks(existingTracks);
    final List<Track> toUpsert = <Track>[];
    final Set<String> matchedIds = <String>{};
    int addedCount = 0;
    int updatedCount = 0;

    for (final ScannedAudioFile scanned in scannedFiles) {
      final Track? existing = lookup.findMatch(scanned, matchedIds);

      if (existing == null) {
        final Track created = await _buildNewTrack(scanned);
        toUpsert.add(created);
        matchedIds.add(created.id);
        addedCount++;
        continue;
      }

      matchedIds.add(existing.id);

      if (_hasFileChanged(existing, scanned) ||
          await _isCachedArtworkMissing(existing)) {
        final Track updated = await _buildUpdatedTrack(existing, scanned);
        toUpsert.add(updated);
        updatedCount++;
      }
    }

    if (toUpsert.isNotEmpty) {
      await _trackRepository.upsertTracks(toUpsert);
    }

    final List<String> removedIds = <String>[
      for (final Track existing in existingTracks)
        if (!matchedIds.contains(existing.id)) existing.id,
    ];

    if (removedIds.isNotEmpty) {
      await _trackRepository.deleteTracksByIds(removedIds);
    }

    final List<Track> syncedTracks = await _trackRepository.getAllTracks();

    return LibrarySyncResult(
      tracks: syncedTracks,
      addedCount: addedCount,
      updatedCount: updatedCount,
      removedTrackIds: List<String>.unmodifiable(removedIds),
    );
  }

  /// Permanently deletes [track] from device storage via
  /// [MediaStorageGateway] and removes its SQLite `tracks` and
  /// `playlist_tracks` records when storage deletion succeeds.
  Future<bool> deleteTrackFromDevice(Track track) async {
    final bool deletedFromDevice = await _mediaStorageGateway.deleteFile(
      mediaStoreId: track.mediaStoreId,
      contentUri: track.contentUri,
      filePath: track.filePath,
    );

    if (!deletedFromDevice) {
      return false;
    }

    await _trackRepository.deleteTrack(track.id);
    return true;
  }

  /// Builds a new [Track] from [scanned], reading embedded tags if
  /// [_metadataService] is available and falling back cleanly on missing tags.
  Future<Track> _buildNewTrack(ScannedAudioFile scanned) async {
    final ExtractedAudioMetadata? metadata = await _safeReadMetadata(scanned);
    final String fallbackTitle = _fallbackTitleFromFileName(scanned.fileName);

    final String title = _nonEmptyOrFallback(metadata?.title, fallbackTitle);
    final String artist = _nonEmptyOrFallback(metadata?.artist, 'Unknown Artist');
    final String album = _nonEmptyOrFallback(metadata?.album, 'Unknown Album');
    final String? albumArtist = _trimOrNull(metadata?.albumArtist);
    final CachedArtworkResult? cachedArtwork =
        await _safeCacheArtwork(metadata, label: album);

    final bool resolvedHasArtwork = _artworkCacheService != null
        ? cachedArtwork != null
        : (metadata?.hasArtwork ?? false);

    return Track(
      id: _deriveTrackId(scanned),
      mediaStoreId: scanned.mediaStoreId,
      contentUri: scanned.contentUri,
      filePath: scanned.filePath,
      fileName: scanned.fileName,
      title: title,
      artist: artist,
      albumArtist: albumArtist,
      album: album,
      trackNumber: metadata?.trackNumber,
      discNumber: metadata?.discNumber,
      duration: metadata?.duration ?? Duration.zero,
      artworkCachePath: cachedArtwork?.cachePath,
      paletteId: cachedArtwork?.palette?.id,
      hasArtwork: resolvedHasArtwork,
      dateAdded: scanned.dateAdded,
      fileSizeBytes: scanned.fileSizeBytes,
      lastModified: scanned.lastModified,
    );
  }

  /// Builds an updated [Track] from [existing] and [scanned], preserving
  /// user-owned playback/favorite state and custom metadata.
  Future<Track> _buildUpdatedTrack(
    Track existing,
    ScannedAudioFile scanned,
  ) async {
    final bool contentChanged = existing.fileSizeBytes != scanned.fileSizeBytes ||
        existing.lastModified?.millisecondsSinceEpoch !=
            scanned.lastModified?.millisecondsSinceEpoch;
    final bool missingCache = await _isCachedArtworkMissing(existing);

    ExtractedAudioMetadata? metadata;

    if ((contentChanged || missingCache) && !existing.hasCustomMetadata) {
      metadata = await _safeReadMetadata(scanned);
    }

    final String fallbackTitle = _fallbackTitleFromFileName(scanned.fileName);
    final bool shouldUpdateFallbackTitle = metadata == null &&
        !existing.hasCustomMetadata &&
        existing.fileName != scanned.fileName &&
        existing.title == _fallbackTitleFromFileName(existing.fileName);
    final String resolvedAlbum = metadata != null
        ? _nonEmptyOrFallback(metadata.album, 'Unknown Album')
        : existing.album;
    final CachedArtworkResult? cachedArtwork = metadata != null
        ? await _safeCacheArtwork(metadata, label: resolvedAlbum)
        : null;

    final bool shouldClearArtwork = metadata != null &&
        (_artworkCacheService != null
            ? cachedArtwork == null
            : !metadata.hasArtwork);
    final bool? updatedHasArtwork = metadata != null
        ? (_artworkCacheService != null
            ? cachedArtwork != null
            : metadata.hasArtwork)
        : null;

    return existing.copyWith(
      mediaStoreId: scanned.mediaStoreId,
      clearMediaStoreId: scanned.mediaStoreId == null,
      contentUri: scanned.contentUri,
      clearContentUri: scanned.contentUri == null,
      filePath: scanned.filePath,
      clearFilePath: scanned.filePath == null,
      fileName: scanned.fileName,
      fileSizeBytes: scanned.fileSizeBytes,
      lastModified: scanned.lastModified,
      clearLastModified: scanned.lastModified == null,
      title: metadata != null
          ? _nonEmptyOrFallback(metadata.title, fallbackTitle)
          : (shouldUpdateFallbackTitle ? fallbackTitle : null),
      artist: metadata != null
          ? _nonEmptyOrFallback(metadata.artist, 'Unknown Artist')
          : null,
      albumArtist: metadata != null ? _trimOrNull(metadata.albumArtist) : null,
      clearAlbumArtist:
          metadata != null && _trimOrNull(metadata.albumArtist) == null,
      album: metadata != null ? resolvedAlbum : null,
      trackNumber: metadata?.trackNumber,
      discNumber: metadata?.discNumber,
      duration: metadata?.duration,
      artworkCachePath: cachedArtwork?.cachePath,
      clearArtworkCachePath: shouldClearArtwork,
      paletteId: cachedArtwork?.palette?.id,
      clearPaletteId: shouldClearArtwork,
      hasArtwork: updatedHasArtwork,
    );
  }

  /// Returns `true` when [existing] expects cached artwork on disk but the
  /// thumbnail file is missing (for example after OS cache eviction).
  Future<bool> _isCachedArtworkMissing(Track existing) async {
    if (_artworkCacheService == null || !existing.hasArtwork) {
      return false;
    }
    final String? cachePath = existing.artworkCachePath;
    if (cachePath == null || cachePath.isEmpty) {
      return true;
    }
    return !await File(cachePath).exists();
  }

  /// Caches downscaled artwork and extracts its palette when bytes exist.
  Future<CachedArtworkResult?> _safeCacheArtwork(
    ExtractedAudioMetadata? metadata, {
    required String label,
  }) async {
    final ArtworkCacheService? cacheService = _artworkCacheService;
    final Uint8List? bytes = metadata?.artworkBytes;
    if (cacheService == null || bytes == null || bytes.isEmpty) {
      return null;
    }

    try {
      return await cacheService.cacheArtworkAndExtractPalette(
        bytes,
        label: label,
      );
    } catch (_) {
      return null;
    }
  }

  /// Reads metadata without allowing malformed files to crash the sync loop.
  Future<ExtractedAudioMetadata?> _safeReadMetadata(
    ScannedAudioFile scanned,
  ) async {
    final MetadataService? service = _metadataService;

    if (service == null) {
      return null;
    }

    try {
      return await service.readMetadata(
        filePath: scanned.filePath,
        contentUri: scanned.contentUri,
      );
    } catch (_) {
      return null;
    }
  }

  /// Returns `true` when any storage-level attribute of [existing] differs
  /// from [scanned].
  static bool _hasFileChanged(Track existing, ScannedAudioFile scanned) {
    return existing.mediaStoreId != scanned.mediaStoreId ||
        existing.contentUri != scanned.contentUri ||
        existing.filePath != scanned.filePath ||
        existing.fileName != scanned.fileName ||
        existing.fileSizeBytes != scanned.fileSizeBytes ||
        existing.lastModified?.millisecondsSinceEpoch !=
            scanned.lastModified?.millisecondsSinceEpoch;
  }

  /// Derives a deterministic [Track.id] for a newly discovered [ScannedAudioFile].
  static String _deriveTrackId(ScannedAudioFile scanned) {
    if (scanned.mediaStoreId != null) {
      return 'ms_${scanned.mediaStoreId}';
    }

    final String? filePath = scanned.filePath;

    if (filePath != null && filePath.isNotEmpty) {
      return 'fp_${_fnv1aHex(filePath)}';
    }

    final String? contentUri = scanned.contentUri;

    if (contentUri != null && contentUri.isNotEmpty) {
      return 'uri_${_fnv1aHex(contentUri)}';
    }

    return 'fn_${_fnv1aHex(scanned.fileName)}';
  }

  /// Computes a deterministic 31-bit FNV-1a hex digest for stable IDs.
  static String _fnv1aHex(String input) {
    int hash = 0x811c9dc5;

    for (final int unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }

    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// Extracts a clean display title from [fileName] without its extension.
  static String _fallbackTitleFromFileName(String fileName) {
    final String base = p.basenameWithoutExtension(fileName).trim();
    return base.isNotEmpty ? base : fileName;
  }

  /// Returns trimmed [candidate] if non-empty, otherwise [fallback].
  static String _nonEmptyOrFallback(String? candidate, String fallback) {
    final String? trimmed = _trimOrNull(candidate);
    return trimmed ?? fallback;
  }

  /// Trims [value] and returns `null` when empty or `null`.
  static String? _trimOrNull(String? value) {
    final String? trimmed = value?.trim();

    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    return trimmed;
  }
}

/// Indexes existing [Track] rows by MediaStore ID, content URI, file path,
/// and filename for fast matching during [LibrarySyncService.sync].
class _TrackLookup {
  /// Creates a [_TrackLookup] from prebuilt index maps.
  _TrackLookup._({
    required this.byMediaStoreId,
    required this.byContentUri,
    required this.byFilePath,
    required this.byFileName,
  });

  /// Builds lookup maps from [tracks].
  factory _TrackLookup.fromTracks(List<Track> tracks) {
    final Map<int, Track> byMediaStoreId = <int, Track>{};
    final Map<String, Track> byContentUri = <String, Track>{};
    final Map<String, Track> byFilePath = <String, Track>{};
    final Map<String, Track> byFileName = <String, Track>{};

    for (final Track track in tracks) {
      if (track.mediaStoreId != null) {
        byMediaStoreId[track.mediaStoreId!] = track;
      }

      if (track.contentUri != null && track.contentUri!.isNotEmpty) {
        byContentUri[track.contentUri!] = track;
      }

      if (track.filePath != null && track.filePath!.isNotEmpty) {
        byFilePath[track.filePath!] = track;
      }

      byFileName[track.fileName.toLowerCase()] = track;
    }

    return _TrackLookup._(
      byMediaStoreId: byMediaStoreId,
      byContentUri: byContentUri,
      byFilePath: byFilePath,
      byFileName: byFileName,
    );
  }

  final Map<int, Track> byMediaStoreId;
  final Map<String, Track> byContentUri;
  final Map<String, Track> byFilePath;
  final Map<String, Track> byFileName;

  /// Finds the best unmatched [Track] corresponding to [scanned].
  ///
  /// Filename fallback is used only when [scanned] has no storage identifier
  /// (`mediaStoreId`, `contentUri`, or `filePath`), preventing cross-subfolder
  /// collisions when distinct files share the same basename.
  Track? findMatch(ScannedAudioFile scanned, Set<String> alreadyMatchedIds) {
    final bool hasStorageIdentifier = scanned.mediaStoreId != null ||
        (scanned.contentUri != null && scanned.contentUri!.isNotEmpty) ||
        (scanned.filePath != null && scanned.filePath!.isNotEmpty);

    final List<Track?> candidates = <Track?>[
      if (scanned.mediaStoreId != null) byMediaStoreId[scanned.mediaStoreId!],
      if (scanned.contentUri != null) byContentUri[scanned.contentUri!],
      if (scanned.filePath != null) byFilePath[scanned.filePath!],
      if (!hasStorageIdentifier) byFileName[scanned.fileName.toLowerCase()],
    ];

    for (final Track? candidate in candidates) {
      if (candidate != null && !alreadyMatchedIds.contains(candidate.id)) {
        return candidate;
      }
    }

    return null;
  }
}
