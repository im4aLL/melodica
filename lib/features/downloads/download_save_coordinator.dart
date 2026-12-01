import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../../core/artwork/artwork_cache_service.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/download_item.dart';
import '../../core/models/track.dart';
import '../../core/models/track_id.dart';
import '../../core/platform/media_storage/media_storage_gateway.dart';
import '../../core/platform/media_storage/media_storage_models.dart';
import '../../core/platform/metadata/metadata_models.dart';
import '../../core/platform/metadata/metadata_service.dart';
import 'download_title_formatter.dart';

/// Outcome of committing a staged download into `Music/Melodica/` and SQLite.
class DownloadSaveResult {
  /// Creates a successful [DownloadSaveResult].
  const DownloadSaveResult.success({
    required this.committed,
    required this.resolvedTitle,
    required this.resolvedArtist,
    required this.resolvedAlbum,
  }) : isSuccess = true,
       errorMessage = null,
       cause = null;

  /// Creates a failed [DownloadSaveResult] with a user-facing [errorMessage].
  const DownloadSaveResult.failure(this.errorMessage, {this.cause})
    : isSuccess = false,
      committed = null,
      resolvedTitle = null,
      resolvedArtist = null,
      resolvedAlbum = null;

  /// Whether the staged file was committed and indexed successfully.
  final bool isSuccess;

  /// Committed MediaStore/storage metadata when [isSuccess] is `true`.
  final CommittedAudioFile? committed;

  /// Final normalized track title when [isSuccess] is `true`.
  final String? resolvedTitle;

  /// Final normalized track artist when [isSuccess] is `true`.
  final String? resolvedArtist;

  /// Final normalized track album when [isSuccess] is `true`.
  final String? resolvedAlbum;

  /// Actionable error message when [isSuccess] is `false`.
  final String? errorMessage;

  /// Underlying exception when [isSuccess] is `false`, if any.
  final Object? cause;
}

/// Coordinates metadata extraction, tag writing, MediaStore commit, artwork
/// caching, and SQLite `tracks` persistence for staged downloads.
class DownloadSaveCoordinator {
  /// Creates a [DownloadSaveCoordinator].
  const DownloadSaveCoordinator({
    this.metadataService,
    this.mediaStorageGateway,
    this.trackRepository,
    this.artworkCacheService,
  });

  /// Platform service for reading and writing embedded audio tags.
  final MetadataService? metadataService;

  /// Platform gateway for committing staged files into `Music/Melodica/`.
  final MediaStorageGateway? mediaStorageGateway;

  /// SQLite repository for persisting committed library tracks.
  final TrackRepository? trackRepository;

  /// Cache service for downscaling embedded cover art and extracting palettes.
  final ArtworkCacheService? artworkCacheService;

  /// Whether a [MediaStorageGateway] is wired for live MediaStore commits.
  bool get hasLiveCommitPipeline => mediaStorageGateway != null;

  /// Safely reads embedded metadata from [stagingPath], returning `null` if
  /// unavailable or unreadable.
  Future<ExtractedAudioMetadata?> readStagingMetadata(
    String? stagingPath,
  ) async {
    final MetadataService? service = metadataService;
    if (service == null || stagingPath == null || stagingPath.trim().isEmpty) {
      return null;
    }

    try {
      return await service.readMetadata(filePath: stagingPath);
    } catch (_) {
      return null;
    }
  }

  /// Writes reviewed tags into the staged file, commits it to `Music/Melodica/`
  /// via [mediaStorageGateway], and persists the resulting [Track] into
  /// [trackRepository].
  ///
  /// Does not delete the staging file on failure so the user can retry.
  Future<DownloadSaveResult> commitToLibrary(
    DownloadItem current, {
    required String title,
    required String artist,
    required String album,
    required String fileName,
    Uint8List? artworkBytes,
  }) async {
    final MediaStorageGateway? gateway = mediaStorageGateway;
    if (gateway == null) {
      return const DownloadSaveResult.failure(
        'Media storage gateway is not configured.',
      );
    }

    final String? stagingPath = current.stagingPath;
    if (stagingPath == null ||
        stagingPath.trim().isEmpty ||
        !await File(stagingPath).exists()) {
      return const DownloadSaveResult.failure(
        'Staged audio file is missing. Please retry the download.',
      );
    }

    final String sanitizedFileName = sanitizeDownloadFileName(
      fileName,
      fallback: current.suggestedFileName,
    );
    final String resolvedTitle = title.trim().isEmpty
        ? deriveDownloadTitleFromFileName(sanitizedFileName)
        : title.trim();
    final String resolvedArtist = artist.trim().isEmpty
        ? 'Unknown Artist'
        : artist.trim();
    final String resolvedAlbum = album.trim().isEmpty
        ? 'Unknown Album'
        : album.trim();

    final bool hasArtworkUpdate =
        artworkBytes != null && artworkBytes.isNotEmpty;
    final bool hasCustomMetadata =
        hasArtworkUpdate ||
        title.trim() != (current.title ?? '').trim() ||
        artist.trim() != (current.artist ?? '').trim() ||
        album.trim() != (current.album ?? '').trim();

    final bool needsFallbackMeta =
        (!hasArtworkUpdate && current.artworkBytes == null) ||
        current.duration == null ||
        current.trackNumber == null ||
        current.discNumber == null;
    final ExtractedAudioMetadata? fallbackMeta = needsFallbackMeta
        ? await readStagingMetadata(stagingPath)
        : null;

    final String? resolvedAlbumArtist =
        current.albumArtist ?? fallbackMeta?.albumArtist;
    final int? resolvedTrackNumber =
        current.trackNumber ?? fallbackMeta?.trackNumber;
    final int? resolvedDiscNumber =
        current.discNumber ?? fallbackMeta?.discNumber;
    final Uint8List? resolvedArtworkBytes = hasArtworkUpdate
        ? artworkBytes
        : (current.artworkBytes ?? fallbackMeta?.artworkBytes);
    final Duration? resolvedDuration =
        current.duration ?? fallbackMeta?.duration;

    if (hasCustomMetadata) {
      await _writeTagsBestEffort(
        stagingPath: stagingPath,
        title: resolvedTitle,
        artist: resolvedArtist,
        albumArtist: resolvedAlbumArtist,
        album: resolvedAlbum,
        trackNumber: resolvedTrackNumber,
        discNumber: resolvedDiscNumber,
      );
    }

    final CommittedAudioFile committed;
    try {
      committed = await gateway.commitStagedFile(
        stagingFilePath: stagingPath,
        desiredFileName: sanitizedFileName,
        mimeType: _mimeTypeForFileName(sanitizedFileName),
      );
    } on Object catch (error) {
      return DownloadSaveResult.failure(
        _formatCommitError(error),
        cause: error,
      );
    }

    try {
      await _persistCommittedTrack(
        committed: committed,
        title: resolvedTitle,
        artist: resolvedArtist,
        albumArtist: resolvedAlbumArtist,
        album: resolvedAlbum,
        trackNumber: resolvedTrackNumber,
        discNumber: resolvedDiscNumber,
        duration: resolvedDuration,
        artworkBytes: resolvedArtworkBytes,
        hasCustomMetadata: hasCustomMetadata,
      );
    } on Object catch (error) {
      try {
        await gateway.deleteFile(
          mediaStoreId: committed.mediaStoreId,
          contentUri: committed.contentUri,
          filePath: committed.filePath,
        );
      } catch (_) {
        // Best-effort rollback of orphan MediaStore entry on DB failure.
      }
      return DownloadSaveResult.failure(
        'Could not index saved track in library. Please try again.',
        cause: error,
      );
    }

    return DownloadSaveResult.success(
      committed: committed,
      resolvedTitle: resolvedTitle,
      resolvedArtist: resolvedArtist,
      resolvedAlbum: resolvedAlbum,
    );
  }

  /// Writes user-reviewed tags into [stagingPath] when supported, ignoring
  /// unsupported formats per [MetadataService.writeMetadata].
  Future<void> _writeTagsBestEffort({
    required String stagingPath,
    required String title,
    required String artist,
    required String? albumArtist,
    required String album,
    required int? trackNumber,
    required int? discNumber,
  }) async {
    final MetadataService? service = metadataService;
    if (service == null) {
      return;
    }

    try {
      await service.writeMetadata(
        filePath: stagingPath,
        tags: AudioMetadataTagUpdate(
          title: title,
          artist: artist,
          albumArtist: albumArtist,
          album: album,
          trackNumber: trackNumber,
          discNumber: discNumber,
        ),
      );
    } catch (_) {
      // Tag writing is best-effort; SQLite still persists user-edited metadata.
    }
  }

  /// Caches embedded artwork (if present) and upserts the committed [Track]
  /// into SQLite.
  Future<void> _persistCommittedTrack({
    required CommittedAudioFile committed,
    required String title,
    required String artist,
    required String? albumArtist,
    required String album,
    required int? trackNumber,
    required int? discNumber,
    required Duration? duration,
    required Uint8List? artworkBytes,
    required bool hasCustomMetadata,
  }) async {
    final TrackRepository? repository = trackRepository;
    if (repository == null) {
      return;
    }

    CachedArtworkResult? cachedArtwork;
    final ArtworkCacheService? cacheService = artworkCacheService;
    if (cacheService != null &&
        artworkBytes != null &&
        artworkBytes.isNotEmpty) {
      try {
        cachedArtwork = await cacheService.cacheArtworkAndExtractPalette(
          artworkBytes,
          label: album,
        );
      } catch (_) {
        cachedArtwork = null;
      }
    }

    final bool hasArtwork = cacheService != null
        ? cachedArtwork != null
        : (artworkBytes != null && artworkBytes.isNotEmpty);

    final Track track = Track(
      id: deriveDeterministicTrackId(
        fileName: committed.resolvedFileName,
        mediaStoreId: committed.mediaStoreId,
        filePath: committed.filePath,
        contentUri: committed.contentUri,
      ),
      mediaStoreId: committed.mediaStoreId,
      contentUri: committed.contentUri,
      filePath: committed.filePath,
      fileName: committed.resolvedFileName,
      title: title,
      artist: artist,
      albumArtist: albumArtist,
      album: album,
      trackNumber: trackNumber,
      discNumber: discNumber,
      duration: duration ?? Duration.zero,
      artworkCachePath: cachedArtwork?.cachePath,
      paletteId: cachedArtwork?.palette?.id,
      hasArtwork: hasArtwork,
      dateAdded: committed.dateAdded,
      fileSizeBytes: committed.fileSizeBytes,
      hasCustomMetadata: hasCustomMetadata,
    );

    await repository.upsertTrack(track);
  }

  /// Maps common audio extensions to canonical MIME types for MediaStore.
  static String? _mimeTypeForFileName(String fileName) {
    return switch (p.extension(fileName).toLowerCase()) {
      '.mp3' => 'audio/mpeg',
      '.m4a' => 'audio/mp4',
      '.flac' => 'audio/flac',
      '.ogg' => 'audio/ogg',
      '.wav' => 'audio/wav',
      '.opus' => 'audio/opus',
      _ => null,
    };
  }

  /// Converts platform/storage exceptions into actionable user messages.
  static String _formatCommitError(Object error) {
    if (error is PlatformException) {
      if (error.code == 'INSUFFICIENT_STORAGE') {
        return error.message ??
            'Not enough storage space to save this file to Music/Melodica/.';
      }
      if (error.code == 'SOURCE_MISSING') {
        return 'Staged audio file is missing. Please retry the download.';
      }
      if (error.message != null && error.message!.trim().isNotEmpty) {
        return error.message!.trim();
      }
    }

    if (error is FileSystemException) {
      final int? errorCode = error.osError?.errorCode;
      final String combined =
          '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();

      if (errorCode == 28 ||
          combined.contains('no space') ||
          combined.contains('enospc') ||
          combined.contains('not enough space')) {
        return 'Not enough storage space to save this file to Music/Melodica/.';
      }

      return 'Could not read or write audio file in storage. Your downloaded file is still staged safely.';
    }

    return 'Could not save file to Music/Melodica/. Your downloaded file is still staged safely.';
  }
}
