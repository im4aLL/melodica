import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Callback returning the app-private directory used to store staged downloads.
typedef StagingDirectoryResolver = Future<Directory> Function();

/// Manages app-private staging files for active and awaiting-review downloads.
class DownloadStagingStore {
  /// Creates a [DownloadStagingStore].
  ///
  /// An optional [stagingDirectoryResolver] may be injected for deterministic
  /// tests; by default staging files are placed inside
  /// `<applicationSupportDirectory>/download_staging`.
  DownloadStagingStore({
    StagingDirectoryResolver? stagingDirectoryResolver,
  }) : _stagingDirectoryResolver =
           stagingDirectoryResolver ?? _defaultStagingDirectory;

  static const String _stagingFolderName = 'download_staging';

  final StagingDirectoryResolver _stagingDirectoryResolver;

  /// Resolves the default app-private staging directory under application
  /// support storage.
  static Future<Directory> _defaultStagingDirectory() async {
    final Directory supportDir = await getApplicationSupportDirectory();
    return Directory(p.join(supportDir.path, _stagingFolderName));
  }

  /// Ensures the app-private staging directory exists on disk and returns it.
  Future<Directory> ensureStagingDirectory() async {
    final Directory dir = await _stagingDirectoryResolver();

    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    return dir;
  }

  /// Allocates a safe staging file path inside the staging directory for
  /// [downloadId] and [extension].
  Future<String> stagingPathFor({
    required String downloadId,
    required String extension,
  }) async {
    final Directory dir = await ensureStagingDirectory();
    final String safeId = downloadId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final String normalizedExt = extension.startsWith('.')
        ? extension.toLowerCase()
        : '.${extension.toLowerCase()}';
    final String safeExt = normalizedExt.replaceAll(
      RegExp(r'[^a-z0-9.]'),
      '',
    );
    final String resolvedExt = safeExt.length > 1 ? safeExt : '.audio';

    return p.join(dir.path, '$safeId$resolvedExt');
  }

  /// Returns `true` when [stagingPath] is non-empty and exists as a file.
  Future<bool> exists(String? stagingPath) async {
    if (stagingPath == null || stagingPath.trim().isEmpty) {
      return false;
    }

    return File(stagingPath).exists();
  }

  /// Deletes the staging file at [stagingPath] if present, ignoring missing
  /// files or already-cleaned paths.
  Future<void> deleteStagingFile(String? stagingPath) async {
    if (stagingPath == null || stagingPath.trim().isEmpty) {
      return;
    }

    final File file = File(stagingPath);

    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException {
      // Ignore best-effort cleanup errors when the file was already removed.
    }
  }

  /// Deletes the staging file at [path] best-effort if present, logging any
  /// unexpected error instead of throwing.
  Future<void> deleteIfExistsSafely(String? path) async {
    if (path == null || path.trim().isEmpty) {
      return;
    }

    try {
      await deleteStagingFile(path);
    } on Object catch (error) {
      debugPrint('Failed to delete staging file "$path": $error');
    }
  }

  /// Deletes all staging files in [stagingPaths] best-effort.
  Future<void> deleteStagingFiles(Iterable<String?> stagingPaths) async {
    for (final String? path in stagingPaths) {
      await deleteStagingFile(path);
    }
  }

  /// Deletes regular files inside the staging directory that are not present
  /// in [referencedPaths], skipping subdirectories and symbolic links.
  ///
  /// Returns the number of orphaned files removed.
  Future<int> deleteOrphanedFiles(Set<String> referencedPaths) async {
    final Directory dir = await ensureStagingDirectory();
    final Set<String> resolvedReferenced = <String>{};

    for (final String path in referencedPaths) {
      if (path.trim().isEmpty) {
        continue;
      }

      resolvedReferenced.add(_resolveCanonicalPath(path));
    }

    int deletedCount = 0;

    await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
      if (entity is! File) {
        continue;
      }

      if (await FileSystemEntity.isLink(entity.path)) {
        continue;
      }

      final String resolvedEntityPath = _resolveCanonicalPath(entity.path);

      if (resolvedReferenced.contains(resolvedEntityPath)) {
        continue;
      }

      try {
        await entity.delete();
        deletedCount += 1;
      } on FileSystemException {
        // Ignore best-effort cleanup errors when an orphan was removed concurrently.
      }
    }

    return deletedCount;
  }

  /// Resolves [path] to a canonical filesystem path for stable comparison.
  String _resolveCanonicalPath(String path) {
    try {
      return File(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return p.canonicalize(path);
    }
  }
}
