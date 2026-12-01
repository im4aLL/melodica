import 'dart:async';

import 'package:melodica/core/platform/media_storage/media_storage_gateway.dart';
import 'package:melodica/core/platform/media_storage/media_storage_models.dart';

/// Configurable in-memory [MediaStorageGateway] shared by library sync,
/// permission, deletion, and playback queue mutation tests.
///
/// The fake owns the simulated scanned file list, permission results, and
/// deletion outcome. Gates and completers expose mid-flight states without
/// polling: [scanGate] holds `scanWatchedFolder` open, [permissionCheckGate]
/// holds `checkPermissionStatus` open, and [scanStarted] completes as soon as a
/// scan begins.
class FakeMediaStorageGateway implements MediaStorageGateway {
  /// Creates a gateway with granted permissions by default, seeded with
  /// [files] and optional [permissionStatus] / [requestResult] overrides.
  FakeMediaStorageGateway({
    this.permissionStatus = MediaPermissionStatus.granted,
    this.requestResult = MediaPermissionStatus.granted,
    List<ScannedAudioFile>? files,
  }) : files = List<ScannedAudioFile>.of(files ?? const <ScannedAudioFile>[]);

  /// Status returned by [checkPermissionStatus] until a request changes it.
  MediaPermissionStatus permissionStatus;

  /// Status assigned by [requestPermission] and returned to the caller.
  MediaPermissionStatus requestResult;

  /// Simulated files currently present in `Music/Melodica/`.
  final List<ScannedAudioFile> files;

  /// Number of [scanWatchedFolder] invocations.
  int scanCalls = 0;

  /// Number of [requestPermission] invocations.
  int requestCalls = 0;

  /// Number of [openAppPermissionSettings] invocations.
  int openSettingsCalls = 0;

  /// Whether [deleteFile] reports a confirmed deletion.
  bool deleteResult = true;

  /// When `true`, [scanWatchedFolder] throws a `StateError`.
  bool throwOnScan = false;

  /// When non-null, [checkPermissionStatus] throws this error.
  Object? permissionCheckError;

  /// When non-null, [scanWatchedFolder] awaits this gate before returning.
  Completer<void>? scanGate;

  /// When non-null, [checkPermissionStatus] awaits this gate before returning.
  Completer<void>? permissionCheckGate;

  /// Completes when [scanWatchedFolder] starts, letting tests await the scan
  /// boundary instead of polling.
  Completer<void>? scanStarted;

  /// MediaStore IDs passed to [deleteFile] in call order.
  final List<int?> deletedMediaStoreIds = <int?>[];

  /// Files returned by [pickLocalAudioFiles].
  List<PickedLocalAudioFile> pickedFiles = const <PickedLocalAudioFile>[];

  /// Optional custom handler for [importPickedAudioFiles].
  Future<LocalAudioImportResult> Function(
    List<String> sourceUris,
    bool deleteSourcesAfterImport,
  )? onImportPickedAudioFiles;

  /// Recorded calls to [importPickedAudioFiles].
  final List<({List<String> sourceUris, bool deleteSourcesAfterImport})>
      importCalls =
      <({List<String> sourceUris, bool deleteSourcesAfterImport})>[];

  /// Number of [pickLocalAudioFiles] invocations.
  int pickCalls = 0;

  @override
  String get watchedDirectoryLabel => 'Music/Melodica/';

  /// Returns [permissionStatus] after [permissionCheckGate] and any configured
  /// [permissionCheckError] are applied.
  @override
  Future<MediaPermissionStatus> checkPermissionStatus() async {
    final Completer<void>? gate = permissionCheckGate;

    if (gate != null) {
      await gate.future;
    }

    final Object? error = permissionCheckError;

    if (error != null) {
      throw error;
    }

    return permissionStatus;
  }

  /// Records the request and returns the newly assigned [permissionStatus].
  @override
  Future<MediaPermissionStatus> requestPermission() async {
    requestCalls++;
    permissionStatus = requestResult;
    return permissionStatus;
  }

  /// Records the settings navigation request and reports success.
  @override
  Future<bool> openAppPermissionSettings() async {
    openSettingsCalls++;
    return true;
  }

  /// Records the scan, signals [scanStarted], optionally awaits [scanGate], and
  /// returns an immutable copy of [files] unless [throwOnScan] is set.
  @override
  Future<List<ScannedAudioFile>> scanWatchedFolder() async {
    scanCalls++;

    final Completer<void>? started = scanStarted;

    if (started != null && !started.isCompleted) {
      started.complete();
    }

    final Completer<void>? gate = scanGate;

    if (gate != null) {
      await gate.future;
    }

    if (throwOnScan) {
      throw StateError('MediaStore query failed');
    }

    return List<ScannedAudioFile>.unmodifiable(files);
  }

  /// Unsupported by this fake; staging flows are covered by dedicated gateway
  /// tests.
  @override
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  }) {
    throw UnimplementedError();
  }

  /// Records the delete request, removes matching [files] entries, and reports
  /// [deleteResult].
  @override
  Future<bool> deleteFile({
    int? mediaStoreId,
    String? contentUri,
    String? filePath,
  }) async {
    deletedMediaStoreIds.add(mediaStoreId);

    if (!deleteResult) {
      return false;
    }

    files.removeWhere(
      (ScannedAudioFile file) =>
          (mediaStoreId != null && file.mediaStoreId == mediaStoreId) ||
          (contentUri != null && file.contentUri == contentUri) ||
          (filePath != null && file.filePath == filePath),
    );
    return true;
  }

  /// Records the pick call and returns [pickedFiles].
  @override
  Future<List<PickedLocalAudioFile>> pickLocalAudioFiles() async {
    pickCalls++;
    return List<PickedLocalAudioFile>.unmodifiable(pickedFiles);
  }

  /// Records the import call and delegates to [onImportPickedAudioFiles] or
  /// adds simulated scanned files to [files].
  @override
  Future<LocalAudioImportResult> importPickedAudioFiles({
    required List<String> sourceUris,
    required bool deleteSourcesAfterImport,
  }) async {
    importCalls.add((
      sourceUris: List<String>.unmodifiable(sourceUris),
      deleteSourcesAfterImport: deleteSourcesAfterImport,
    ));

    if (onImportPickedAudioFiles != null) {
      return onImportPickedAudioFiles!(sourceUris, deleteSourcesAfterImport);
    }

    final List<CommittedAudioFile> imported = <CommittedAudioFile>[];
    int nextId = files.length + 1000;

    for (final String uri in sourceUris) {
      final PickedLocalAudioFile? match = pickedFiles
          .cast<PickedLocalAudioFile?>()
          .firstWhere(
            (PickedLocalAudioFile? item) => item?.uri == uri,
            orElse: () => null,
          );
      final String name = match?.fileName ?? 'imported_$nextId.mp3';
      final int size = match?.fileSizeBytes ?? 1024;
      final DateTime now = DateTime.now();
      final int id = nextId++;
      final String contentUri = 'content://media/external/audio/media/$id';

      files.add(
        ScannedAudioFile(
          mediaStoreId: id,
          contentUri: contentUri,
          fileName: name,
          fileSizeBytes: size,
          dateAdded: now,
          lastModified: now,
          mimeType: match?.mimeType ?? 'audio/mpeg',
        ),
      );
      imported.add(
        CommittedAudioFile(
          resolvedFileName: name,
          mediaStoreId: id,
          contentUri: contentUri,
          fileSizeBytes: size,
          dateAdded: now,
        ),
      );
    }

    return LocalAudioImportResult(
      importedCount: imported.length,
      skippedUnsupportedCount: 0,
      skippedAlreadyInLibraryCount: 0,
      failedCount: 0,
      deletedSourceCount: deleteSourcesAfterImport ? imported.length : 0,
      failedSourceDeleteCount: 0,
      insufficientStorage: false,
      importedFiles: List<CommittedAudioFile>.unmodifiable(imported),
    );
  }
}
