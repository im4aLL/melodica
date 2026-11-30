import 'package:flutter/foundation.dart';

/// Runtime permission state for accessing the device's local audio storage.
enum MediaPermissionStatus {
  /// Read/write access to the watched music directory is granted.
  granted,

  /// Permission has not been granted yet and can still be requested.
  denied,

  /// Permission was permanently denied and requires opening OS app settings.
  permanentlyDenied,
}

/// Describes a supported audio file discovered inside the watched music folder
/// (for example `Music/Melodica/` on Android or `Documents/` on future iOS).
@immutable
class ScannedAudioFile {
  /// Creates an immutable [ScannedAudioFile].
  const ScannedAudioFile({
    required this.fileName,
    required this.fileSizeBytes,
    required this.dateAdded,
    this.mediaStoreId,
    this.contentUri,
    this.filePath,
    this.lastModified,
    this.mimeType,
  });

  /// Optional Android MediaStore `_ID` when indexed via MediaStore.
  final int? mediaStoreId;

  /// Optional platform content URI (such as `content://media/external/...`).
  final String? contentUri;

  /// Optional local filesystem path when directly addressable.
  final String? filePath;

  /// Audio filename with extension (for example `midnight_city.mp3`).
  final String fileName;

  /// File size in bytes.
  final int fileSizeBytes;

  /// Timestamp when the file was added to the watched folder.
  final DateTime dateAdded;

  /// Optional last-modified timestamp used to detect external file edits.
  final DateTime? lastModified;

  /// Optional platform-reported MIME type (for example `audio/mpeg`).
  final String? mimeType;
}

/// Describes a staged download file after it has been committed into the
/// watched music directory with collision-safe naming.
@immutable
class CommittedAudioFile {
  /// Creates an immutable [CommittedAudioFile].
  const CommittedAudioFile({
    required this.resolvedFileName,
    required this.fileSizeBytes,
    required this.dateAdded,
    this.mediaStoreId,
    this.contentUri,
    this.filePath,
  });

  /// Final collision-safe filename written into the watched directory (for
  /// example `track (1).mp3` when `track.mp3` already existed).
  final String resolvedFileName;

  /// Optional Android MediaStore `_ID` assigned upon commit.
  final int? mediaStoreId;

  /// Optional platform content URI of the newly committed audio file.
  final String? contentUri;

  /// Optional local filesystem path of the newly committed audio file.
  final String? filePath;

  /// Committed audio file size in bytes.
  final int fileSizeBytes;

  /// Timestamp recorded when the file was committed.
  final DateTime dateAdded;
}
