import 'metadata_models.dart';

/// Platform boundary for reading embedded audio tags/artwork and writing
/// user-reviewed tags into staged download files.
abstract interface class MetadataService {
  /// Reads embedded audio tags, duration, and cover art from [filePath] or
  /// [contentUri].
  ///
  /// Returns [ExtractedAudioMetadata.empty] when tags are absent or unreadable
  /// rather than crashing the library scanner.
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  });

  /// Writes [tags] into the staged audio file at [filePath] when supported by
  /// the underlying audio container format.
  ///
  /// Returns `true` when tags were written into the file, or `false` when the
  /// container does not support tag writing (in which case callers still
  /// persist `has_custom_metadata` in SQLite).
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  });
}
