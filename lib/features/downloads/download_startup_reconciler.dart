import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/database/download_repository.dart';
import '../../core/models/download_item.dart';
import 'download_staging_store.dart';

/// Callback invoked when persisting a reconciled download row fails.
typedef ReconciliationWriteFailureCallback =
    void Function({
      required String operation,
      required String message,
      required Object cause,
    });

/// Hydrates persisted downloads on startup, reconciles interrupted transfers
/// and missing staging files, and sweeps orphaned files from staging storage.
class DownloadStartupReconciler {
  /// Creates a [DownloadStartupReconciler].
  const DownloadStartupReconciler({
    required this._downloadRepository,
    required this._stagingStore,
  });

  final DownloadRepository _downloadRepository;
  final DownloadStagingStore _stagingStore;

  /// Loads all persisted rows from SQLite, marks interrupted or missing-file
  /// rows as retryable failures, sweeps unreferenced staging files, and
  /// returns the reconciled list.
  ///
  /// When [isDisposed] returns `true` after the initial query, reconciliation
  /// aborts early and returns `null`. Individual row write failures are
  /// contained, reported through [onWriteFailure], and do not abort the rest
  /// of history hydration.
  Future<List<DownloadItem>?> reconcile({
    bool Function()? isDisposed,
    ReconciliationWriteFailureCallback? onWriteFailure,
  }) async {
    final List<DownloadItem> stored = await _downloadRepository
        .getAllDownloads();

    if (isDisposed?.call() ?? false) {
      return null;
    }

    final List<DownloadItem> reconciled = <DownloadItem>[];

    for (final DownloadItem item in stored) {
      reconciled.add(
        await _reconcileItem(item, onWriteFailure: onWriteFailure),
      );
    }

    await _sweepOrphanedStagingFiles(reconciled);
    return reconciled;
  }

  /// Reconciles a single persisted [item] against its staging file on disk.
  Future<DownloadItem> _reconcileItem(
    DownloadItem item, {
    ReconciliationWriteFailureCallback? onWriteFailure,
  }) async {
    if (item.status == DownloadStatus.downloading) {
      await _stagingStore.deleteIfExistsSafely(item.stagingPath);

      final DownloadItem failed = item.copyWith(
        status: DownloadStatus.failed,
        progress: 0.0,
        bytesReceived: 0,
        clearTotalBytes: true,
        clearStagingPath: true,
        errorMessage: 'Download was interrupted. Tap Retry to download again.',
      );
      await _persistReconciledRow(
        failed,
        operation: 'reconcile_interrupted_download',
        userMessage: 'Could not update interrupted download state.',
        onWriteFailure: onWriteFailure,
      );
      return failed;
    }

    if (item.status == DownloadStatus.readyToSave &&
        (item.stagingPath == null ||
            !await _stagingFileExistsSafely(item.stagingPath))) {
      final DownloadItem missing = item.copyWith(
        status: DownloadStatus.failed,
        clearStagingPath: true,
        errorMessage:
            'Staged audio file is no longer available. Tap Retry to download again.',
      );
      await _persistReconciledRow(
        missing,
        operation: 'reconcile_missing_staging_file',
        userMessage: 'Could not update missing download file state.',
        onWriteFailure: onWriteFailure,
      );
      return missing;
    }

    return item;
  }

  /// Checks whether [stagingPath] exists on disk, treating unreadable or
  /// inaccessible paths as missing so a single bad path cannot abort startup
  /// reconciliation.
  Future<bool> _stagingFileExistsSafely(String? stagingPath) async {
    try {
      return await _stagingStore.exists(stagingPath);
    } on FileSystemException catch (error) {
      debugPrint(
        'DownloadStartupReconciler._stagingFileExistsSafely("$stagingPath") '
        'failed: $error',
      );
      return false;
    }
  }

  /// Persists a single reconciled [row], containing errors so remaining rows
  /// still hydrate cleanly.
  Future<void> _persistReconciledRow(
    DownloadItem row, {
    required String operation,
    required String userMessage,
    ReconciliationWriteFailureCallback? onWriteFailure,
  }) async {
    try {
      await _downloadRepository.upsertDownload(row);
    } on Object catch (error) {
      debugPrint(
        'DownloadStartupReconciler.$operation(${row.id}) failed: $error',
      );
      onWriteFailure?.call(
        operation: operation,
        message: userMessage,
        cause: error,
      );
    }
  }

  /// Deletes unreferenced staging files best-effort after row reconciliation.
  Future<void> _sweepOrphanedStagingFiles(List<DownloadItem> reconciled) async {
    final Set<String> referencedPaths = reconciled
        .map((DownloadItem item) => item.stagingPath)
        .whereType<String>()
        .toSet();

    try {
      await _stagingStore.deleteOrphanedFiles(referencedPaths);
    } on Object catch (error) {
      debugPrint('Orphaned staging file sweep failed: $error');
    }
  }
}
