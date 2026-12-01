import 'media_storage_models.dart';

/// Platform boundary for discovering, committing, and deleting user-owned audio
/// files inside Melodica's dedicated music folder.
///
/// Android v1 implements this contract via Scoped Storage and `MediaStore`
/// strictly scoped to `Music/Melodica/`. Future iOS builds can implement the
/// same contract against the Files-exposed app `Documents/` directory.
abstract interface class MediaStorageGateway {
  /// Human-readable path of the watched music folder (for example
  /// `'Music/Melodica/'` on Android).
  String get watchedDirectoryLabel;

  /// Checks the current audio media permission status without prompting.
  Future<MediaPermissionStatus> checkPermissionStatus();

  /// Prompts the user for audio media access and returns the resulting status.
  Future<MediaPermissionStatus> requestPermission();

  /// Opens the operating system's application settings page so the user can
  /// recover from a permanently denied permission state.
  Future<bool> openAppPermissionSettings();

  /// Scans ONLY the watched music folder and returns all discovered audio files
  /// matching Melodica's supported extensions.
  Future<List<ScannedAudioFile>> scanWatchedFolder();

  /// Commits an audio file at [stagingFilePath] into the watched music folder
  /// using [desiredFileName], automatically resolving filename collisions (for
  /// example `track (1).mp3`) instead of overwriting existing user files.
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  });

  /// Permanently deletes an audio file from the watched music folder using the
  /// platform's storage API (`MediaStore` on Android, filesystem on iOS).
  ///
  /// Callers must obtain explicit user confirmation before invoking this
  /// destructive operation. Returns `true` when the file was deleted.
  Future<bool> deleteFile({
    int? mediaStoreId,
    String? contentUri,
    String? filePath,
  });

  /// Opens the platform's multi-file audio picker and returns metadata for the
  /// selected documents, or an empty list if the user cancelled.
  Future<List<PickedLocalAudioFile>> pickLocalAudioFiles();

  /// Copies the selected [sourceUris] into the watched music folder using
  /// collision-safe naming, and optionally deletes each successfully copied
  /// source file when [deleteSourcesAfterImport] is `true`.
  Future<LocalAudioImportResult> importPickedAudioFiles({
    required List<String> sourceUris,
    required bool deleteSourcesAfterImport,
  });
}
