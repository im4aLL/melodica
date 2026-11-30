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
    this.albumArtist,
    this.trackNumber,
    this.discNumber,
    this.paletteId,
    this.hasArtwork = true,
    this.lastPlayedAt,
    this.playCount = 0,
    this.isFavorite = false,
    this.fileSizeBytes = 0,
  });

  /// Unique track identifier.
  final String id;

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
