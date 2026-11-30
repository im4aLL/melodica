import 'package:flutter/foundation.dart';

/// Lifecycle states for a direct-URL audio download in Melodica.
enum DownloadStatus {
  /// Actively downloading audio bytes to the staging directory.
  downloading,

  /// Downloaded to staging and awaiting user review/save to `Music/Melodica/`.
  readyToSave,

  /// Committed into `Music/Melodica/` and indexed in the library.
  saved,

  /// Cancelled by the user before completion.
  cancelled,

  /// Failed due to invalid URL, non-audio response, network error, or storage.
  failed,
}

/// Represents a direct-URL audio download task and its save-time metadata.
@immutable
class DownloadItem {
  /// Creates an immutable [DownloadItem] instance.
  const DownloadItem({
    required this.id,
    required this.url,
    required this.status,
    required this.suggestedFileName,
    required this.createdAt,
    this.stagingPath,
    this.title,
    this.artist,
    this.albumArtist,
    this.album,
    this.progress = 0.0,
    this.bytesReceived = 0,
    this.totalBytes,
    this.errorMessage,
  });

  /// Unique download identifier.
  final String id;

  /// Source direct audio URL.
  final String url;

  /// Current download lifecycle status.
  final DownloadStatus status;

  /// Optional app-private staging file path while downloading or awaiting save.
  final String? stagingPath;

  /// Derived default filename (with audio extension) for saving.
  final String suggestedFileName;

  /// Auto-read or edited track title.
  final String? title;

  /// Auto-read or edited artist name.
  final String? artist;

  /// Auto-read or edited album artist name.
  final String? albumArtist;

  /// Auto-read or edited album name.
  final String? album;

  /// Normalized progress from `0.0` to `1.0`.
  final double progress;

  /// Bytes downloaded so far.
  final int bytesReceived;

  /// Total expected bytes when known from `Content-Length`.
  final int? totalBytes;

  /// Actionable error message when [status] is [DownloadStatus.failed].
  final String? errorMessage;

  /// Creation timestamp for ordering the download list.
  final DateTime createdAt;

  /// Returns a copy of this [DownloadItem] with the provided fields updated.
  DownloadItem copyWith({
    String? id,
    String? url,
    DownloadStatus? status,
    String? stagingPath,
    bool clearStagingPath = false,
    String? suggestedFileName,
    String? title,
    String? artist,
    String? albumArtist,
    bool clearAlbumArtist = false,
    String? album,
    double? progress,
    int? bytesReceived,
    int? totalBytes,
    bool clearTotalBytes = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    DateTime? createdAt,
  }) {
    return DownloadItem(
      id: id ?? this.id,
      url: url ?? this.url,
      status: status ?? this.status,
      stagingPath: clearStagingPath ? null : (stagingPath ?? this.stagingPath),
      suggestedFileName: suggestedFileName ?? this.suggestedFileName,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      albumArtist: clearAlbumArtist ? null : (albumArtist ?? this.albumArtist),
      album: album ?? this.album,
      progress: progress ?? this.progress,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      totalBytes: clearTotalBytes ? null : (totalBytes ?? this.totalBytes),
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
