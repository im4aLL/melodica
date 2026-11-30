import 'package:flutter/foundation.dart';

/// Represents a local audio track in Melodica's `Music/Melodica/` library.
@immutable
class Track {
  /// Creates an immutable [Track] instance.
  const Track({
    required this.id,
    required this.fileName,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.dateAdded,
    this.mediaStoreId,
    this.contentUri,
    this.filePath,
    this.albumArtist,
    this.trackNumber,
    this.discNumber,
    this.artworkCachePath,
    this.paletteId,
    this.hasArtwork = true,
    this.lastPlayedAt,
    this.playCount = 0,
    this.isFavorite = false,
    this.fileSizeBytes = 0,
    this.lastModified,
    this.hasCustomMetadata = false,
  });

  /// Unique track identifier.
  final String id;

  /// Optional Android MediaStore row ID for files indexed via MediaStore.
  final int? mediaStoreId;

  /// Optional platform content URI (for example `content://media/...`).
  final String? contentUri;

  /// Optional local filesystem path within the watched music directory.
  final String? filePath;

  /// Original audio filename inside `Music/Melodica/`.
  final String fileName;

  /// Display title (falls back to filename without extension when missing).
  final String title;

  /// Track artist tag.
  final String artist;

  /// Optional album artist tag used as primary grouping key.
  final String? albumArtist;

  /// Album title (empty or `"Unknown Album"` for loose singles).
  final String album;

  /// Optional 1-based track number within the disc/album.
  final int? trackNumber;

  /// Optional 1-based disc number for multi-disc albums.
  final int? discNumber;

  /// Optional local cache path to the extracted downscaled artwork thumbnail.
  final String? artworkCachePath;

  /// Optional palette key linking to mock or extracted artwork accent colors.
  final String? paletteId;

  /// Whether embedded or cached artwork is available for this track.
  final bool hasArtwork;

  /// Total track duration.
  final Duration duration;

  /// Timestamp when the track was discovered in `Music/Melodica/`.
  final DateTime dateAdded;

  /// Timestamp of the most recent playback start, if ever played.
  final DateTime? lastPlayedAt;

  /// Total completed or started play count.
  final int playCount;

  /// Whether the user has favorited this track.
  final bool isFavorite;

  /// Audio file size in bytes.
  final int fileSizeBytes;

  /// Optional last-modified timestamp reported by storage for sync checks.
  final DateTime? lastModified;

  /// Whether user-reviewed metadata was explicitly saved during download.
  final bool hasCustomMetadata;

  /// Returns [albumArtist] when non-empty, otherwise falls back to [artist].
  String get effectiveAlbumArtist {
    final String? trimmed = albumArtist?.trim();

    if (trimmed != null && trimmed.isNotEmpty) {
      return trimmed;
    }

    return artist;
  }

  /// Formats [duration] as `m:ss` (or `h:mm:ss` when >= 1 hour).
  String get formattedDuration => formatDuration(duration);

  /// Returns a copy of this [Track] with the specified fields updated.
  Track copyWith({
    String? id,
    int? mediaStoreId,
    bool clearMediaStoreId = false,
    String? contentUri,
    bool clearContentUri = false,
    String? filePath,
    bool clearFilePath = false,
    String? fileName,
    String? title,
    String? artist,
    String? albumArtist,
    bool clearAlbumArtist = false,
    String? album,
    int? trackNumber,
    bool clearTrackNumber = false,
    int? discNumber,
    bool clearDiscNumber = false,
    String? artworkCachePath,
    bool clearArtworkCachePath = false,
    String? paletteId,
    bool clearPaletteId = false,
    bool? hasArtwork,
    Duration? duration,
    DateTime? dateAdded,
    DateTime? lastPlayedAt,
    bool clearLastPlayedAt = false,
    int? playCount,
    bool? isFavorite,
    int? fileSizeBytes,
    DateTime? lastModified,
    bool clearLastModified = false,
    bool? hasCustomMetadata,
  }) {
    return Track(
      id: id ?? this.id,
      mediaStoreId:
          clearMediaStoreId ? null : (mediaStoreId ?? this.mediaStoreId),
      contentUri: clearContentUri ? null : (contentUri ?? this.contentUri),
      filePath: clearFilePath ? null : (filePath ?? this.filePath),
      fileName: fileName ?? this.fileName,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      albumArtist: clearAlbumArtist ? null : (albumArtist ?? this.albumArtist),
      album: album ?? this.album,
      trackNumber: clearTrackNumber ? null : (trackNumber ?? this.trackNumber),
      discNumber: clearDiscNumber ? null : (discNumber ?? this.discNumber),
      artworkCachePath: clearArtworkCachePath
          ? null
          : (artworkCachePath ?? this.artworkCachePath),
      paletteId: clearPaletteId ? null : (paletteId ?? this.paletteId),
      hasArtwork: hasArtwork ?? this.hasArtwork,
      duration: duration ?? this.duration,
      dateAdded: dateAdded ?? this.dateAdded,
      lastPlayedAt:
          clearLastPlayedAt ? null : (lastPlayedAt ?? this.lastPlayedAt),
      playCount: playCount ?? this.playCount,
      isFavorite: isFavorite ?? this.isFavorite,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      lastModified:
          clearLastModified ? null : (lastModified ?? this.lastModified),
      hasCustomMetadata: hasCustomMetadata ?? this.hasCustomMetadata,
    );
  }

  /// Formats an arbitrary [duration] as `m:ss` (or `h:mm:ss` when >= 1 hour),
  /// clamping negative durations to `0:00`.
  static String formatDuration(Duration duration) {
    final int totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
    final int hours = totalSeconds ~/ 3600;
    final int minutes = (totalSeconds % 3600) ~/ 60;
    final int seconds = totalSeconds % 60;
    final String twoDigitSeconds = seconds.toString().padLeft(2, '0');

    if (hours > 0) {
      final String twoDigitMinutes = minutes.toString().padLeft(2, '0');
      return '$hours:$twoDigitMinutes:$twoDigitSeconds';
    }

    return '$minutes:$twoDigitSeconds';
  }
}
