import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'media_storage_gateway.dart';
import 'media_storage_models.dart';

/// Android Scoped Storage and `MediaStore` implementation of
/// [MediaStorageGateway], strictly scoped to `Music/Melodica/`.
class AndroidMediaStorageGateway implements MediaStorageGateway {
  /// Creates an [AndroidMediaStorageGateway].
  ///
  /// A custom [channel] may be injected for unit tests.
  AndroidMediaStorageGateway({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  /// Canonical MethodChannel name shared with `MediaStorageHandler.kt`.
  static const String channelName = 'com.melodica.app/media_storage';

  /// Relative storage folder monitored by Melodica on Android.
  static const String watchedRelativePath = 'Music/Melodica/';

  /// Supported audio filename extensions (lowercase, including leading dot).
  static const Set<String> supportedExtensions = <String>{
    '.mp3',
    '.m4a',
    '.flac',
    '.ogg',
    '.wav',
    '.opus',
  };

  final MethodChannel _channel;

  @override
  String get watchedDirectoryLabel => watchedRelativePath;

  /// Returns `true` when [fileName] ends with one of [supportedExtensions]
  /// (case-insensitive).
  static bool isSupportedAudioFileName(String fileName) {
    final String extension = p.extension(fileName.trim()).toLowerCase();
    return supportedExtensions.contains(extension);
  }

  /// Returns `true` when [relativePath] resolves inside `Music/Melodica/`.
  static bool isInWatchedRelativePath(String? relativePath) {
    if (relativePath == null) {
      return false;
    }

    String normalized = relativePath.replaceAll('\\', '/').trim();

    while (normalized.startsWith('/')) {
      normalized = normalized.substring(1);
    }

    return normalized == watchedRelativePath ||
        normalized.startsWith(watchedRelativePath);
  }

  @override
  Future<MediaPermissionStatus> checkPermissionStatus() async {
    final String? rawStatus =
        await _channel.invokeMethod<String>('checkPermissionStatus');
    return _parsePermissionStatus(rawStatus);
  }

  @override
  Future<MediaPermissionStatus> requestPermission() async {
    final String? rawStatus =
        await _channel.invokeMethod<String>('requestPermission');
    return _parsePermissionStatus(rawStatus);
  }

  @override
  Future<bool> openAppPermissionSettings() async {
    final bool? opened =
        await _channel.invokeMethod<bool>('openAppPermissionSettings');
    return opened ?? false;
  }

  @override
  Future<List<ScannedAudioFile>> scanWatchedFolder() async {
    final List<Object?>? rawItems =
        await _channel.invokeMethod<List<Object?>>('scanWatchedFolder');

    if (rawItems == null || rawItems.isEmpty) {
      return const <ScannedAudioFile>[];
    }

    final List<ScannedAudioFile> results = <ScannedAudioFile>[];

    for (final Object? rawItem in rawItems) {
      if (rawItem is! Map<Object?, Object?>) {
        continue;
      }

      final ScannedAudioFile? parsed = _parseScannedAudioFile(rawItem);

      if (parsed != null) {
        results.add(parsed);
      }
    }

    return List<ScannedAudioFile>.unmodifiable(results);
  }

  @override
  Future<CommittedAudioFile> commitStagedFile({
    required String stagingFilePath,
    required String desiredFileName,
    String? mimeType,
  }) async {
    final Map<Object?, Object?>? raw =
        await _channel.invokeMethod<Map<Object?, Object?>>(
      'commitStagedFile',
      <String, Object?>{
        'stagingFilePath': stagingFilePath,
        'desiredFileName': desiredFileName,
        'mimeType': mimeType,
      },
    );

    if (raw == null) {
      throw PlatformException(
        code: 'COMMIT_FAILED',
        message: 'Platform returned null for commitStagedFile.',
      );
    }

    final int? dateAddedMs = _asInt(raw['dateAddedMs']);
    final String resolvedFileName =
        (raw['resolvedFileName'] as String?)?.trim() ?? desiredFileName;

    return CommittedAudioFile(
      resolvedFileName: resolvedFileName,
      mediaStoreId: _asInt(raw['mediaStoreId']),
      contentUri: raw['contentUri'] as String?,
      filePath: raw['filePath'] as String?,
      fileSizeBytes: _asInt(raw['fileSizeBytes']) ?? 0,
      dateAdded: dateAddedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(dateAddedMs)
          : DateTime.now(),
    );
  }

  @override
  Future<bool> deleteFile({
    int? mediaStoreId,
    String? contentUri,
    String? filePath,
  }) async {
    if (mediaStoreId == null &&
        (contentUri == null || contentUri.trim().isEmpty) &&
        (filePath == null || filePath.trim().isEmpty)) {
      return false;
    }

    final bool? deleted = await _channel.invokeMethod<bool>(
      'deleteFile',
      <String, Object?>{
        'mediaStoreId': mediaStoreId,
        'contentUri': contentUri,
        'filePath': filePath,
      },
    );

    return deleted ?? false;
  }

  @override
  Future<List<PickedLocalAudioFile>> pickLocalAudioFiles() async {
    final List<Object?>? rawItems =
        await _channel.invokeMethod<List<Object?>>('pickLocalAudioFiles');

    if (rawItems == null || rawItems.isEmpty) {
      return const <PickedLocalAudioFile>[];
    }

    final List<PickedLocalAudioFile> results = <PickedLocalAudioFile>[];

    for (final Object? rawItem in rawItems) {
      if (rawItem is! Map<Object?, Object?>) {
        continue;
      }

      final PickedLocalAudioFile? parsed = _parsePickedLocalAudioFile(rawItem);

      if (parsed != null) {
        results.add(parsed);
      }
    }

    return List<PickedLocalAudioFile>.unmodifiable(results);
  }

  @override
  Future<LocalAudioImportResult> importPickedAudioFiles({
    required List<String> sourceUris,
    required bool deleteSourcesAfterImport,
  }) async {
    if (sourceUris.isEmpty) {
      return const LocalAudioImportResult(
        importedCount: 0,
        skippedUnsupportedCount: 0,
        skippedAlreadyInLibraryCount: 0,
        failedCount: 0,
        deletedSourceCount: 0,
        failedSourceDeleteCount: 0,
        insufficientStorage: false,
      );
    }

    final Map<Object?, Object?>? raw =
        await _channel.invokeMethod<Map<Object?, Object?>>(
      'importPickedAudioFiles',
      <String, Object?>{
        'sourceUris': sourceUris,
        'deleteSourcesAfterImport': deleteSourcesAfterImport,
      },
    );

    if (raw == null) {
      throw PlatformException(
        code: 'IMPORT_FAILED',
        message: 'Platform returned null for importPickedAudioFiles.',
      );
    }

    final List<CommittedAudioFile> importedFiles = <CommittedAudioFile>[];
    final Object? rawImportedFiles = raw['importedFiles'];

    if (rawImportedFiles is List<Object?>) {
      for (final Object? entry in rawImportedFiles) {
        if (entry is! Map<Object?, Object?>) {
          continue;
        }
        final CommittedAudioFile? committed = _parseCommittedAudioFile(entry);
        if (committed != null) {
          importedFiles.add(committed);
        }
      }
    }

    return LocalAudioImportResult(
      importedCount: _asInt(raw['importedCount']) ?? importedFiles.length,
      skippedUnsupportedCount: _asInt(raw['skippedUnsupportedCount']) ?? 0,
      skippedAlreadyInLibraryCount:
          _asInt(raw['skippedAlreadyInLibraryCount']) ?? 0,
      failedCount: _asInt(raw['failedCount']) ?? 0,
      deletedSourceCount: _asInt(raw['deletedSourceCount']) ?? 0,
      failedSourceDeleteCount: _asInt(raw['failedSourceDeleteCount']) ?? 0,
      insufficientStorage: raw['insufficientStorage'] == true,
      importedFiles: List<CommittedAudioFile>.unmodifiable(importedFiles),
    );
  }

  /// Parses a platform permission string into [MediaPermissionStatus].
  static MediaPermissionStatus _parsePermissionStatus(String? rawStatus) {
    return switch (rawStatus) {
      'granted' => MediaPermissionStatus.granted,
      'permanentlyDenied' => MediaPermissionStatus.permanentlyDenied,
      _ => MediaPermissionStatus.denied,
    };
  }

  /// Converts a raw MethodChannel map into a [ScannedAudioFile], filtering out
  /// unsupported extensions or malformed entries.
  static ScannedAudioFile? _parseScannedAudioFile(Map<Object?, Object?> raw) {
    final String? fileName = (raw['fileName'] as String?)?.trim();

    if (fileName == null ||
        fileName.isEmpty ||
        !isSupportedAudioFileName(fileName)) {
      return null;
    }

    final String? relativePath = raw['relativePath'] as String?;

    if (relativePath != null && !isInWatchedRelativePath(relativePath)) {
      return null;
    }

    final int? dateAddedMs = _asInt(raw['dateAddedMs']);
    final int? lastModifiedMs = _asInt(raw['lastModifiedMs']);

    return ScannedAudioFile(
      mediaStoreId: _asInt(raw['mediaStoreId']),
      contentUri: raw['contentUri'] as String?,
      filePath: raw['filePath'] as String?,
      fileName: fileName,
      fileSizeBytes: _asInt(raw['fileSizeBytes']) ?? 0,
      dateAdded: dateAddedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(dateAddedMs)
          : DateTime.now(),
      lastModified: lastModifiedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(lastModifiedMs)
          : null,
      mimeType: raw['mimeType'] as String?,
    );
  }

  /// Converts a raw MethodChannel map into a [PickedLocalAudioFile].
  static PickedLocalAudioFile? _parsePickedLocalAudioFile(
    Map<Object?, Object?> raw,
  ) {
    final String? uri = (raw['uri'] as String?)?.trim();
    final String? fileName = (raw['fileName'] as String?)?.trim();

    if (uri == null || uri.isEmpty || fileName == null || fileName.isEmpty) {
      return null;
    }

    final bool isSupported = raw['isSupported'] is bool
        ? raw['isSupported']! as bool
        : isSupportedAudioFileName(fileName);

    return PickedLocalAudioFile(
      uri: uri,
      fileName: fileName,
      fileSizeBytes: _asInt(raw['fileSizeBytes']) ?? 0,
      isSupported: isSupported,
      canDeleteSource: raw['canDeleteSource'] == true,
      mimeType: raw['mimeType'] as String?,
    );
  }

  /// Converts a raw MethodChannel map into a [CommittedAudioFile].
  static CommittedAudioFile? _parseCommittedAudioFile(
    Map<Object?, Object?> raw,
  ) {
    final String? resolvedFileName =
        (raw['resolvedFileName'] as String?)?.trim();

    if (resolvedFileName == null || resolvedFileName.isEmpty) {
      return null;
    }

    final int? dateAddedMs = _asInt(raw['dateAddedMs']);

    return CommittedAudioFile(
      resolvedFileName: resolvedFileName,
      mediaStoreId: _asInt(raw['mediaStoreId']),
      contentUri: raw['contentUri'] as String?,
      filePath: raw['filePath'] as String?,
      fileSizeBytes: _asInt(raw['fileSizeBytes']) ?? 0,
      dateAdded: dateAddedMs != null
          ? DateTime.fromMillisecondsSinceEpoch(dateAddedMs)
          : DateTime.now(),
    );
  }

  /// Safely coerces [value] (`int` or `num`) to `int?`.
  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }

    if (value is num) {
      return value.toInt();
    }

    return null;
  }
}
