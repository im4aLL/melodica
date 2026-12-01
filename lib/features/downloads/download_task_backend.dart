import 'package:flutter/foundation.dart';

import '../../core/models/download_item.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/platform/metadata/metadata_models.dart';
import 'direct_audio_download_manager.dart';

export 'live_download_task_backend.dart';
export 'simulated_download_task_backend.dart';

/// Strategy contract backing `DownloadsController` for either live HTTP/SQLite
/// downloads or in-memory simulated downloads.
abstract interface class DownloadTaskBackend {
  /// Whether this backend is driven by a live [DirectAudioDownloadManager].
  bool get isLive;

  /// Whether URL submission requires an explicit audio file extension up front.
  bool get requiresAudioExtensionOnSubmit;

  /// Whether initial download history has finished loading.
  bool get hasInitialized;

  /// Most recent error encountered while loading saved downloads, if any.
  Object? get initializationError;

  /// Broadcast stream of recoverable persistence failures.
  Stream<PersistenceFailure> get failureStream;

  /// Unmodifiable snapshot of download items in display order.
  List<DownloadItem> get items;

  /// Registers [listener] to be called whenever backend state changes.
  void attachListener(VoidCallback listener);

  /// Hydrates persisted download history when applicable.
  Future<void> initialize();

  /// Reconciles the OS download notification with the current active downloads.
  Future<void> syncNotification();

  /// Enqueues or starts a download for a validated, trimmed [url].
  void submitUrl(String url);

  /// Cancels an active download matching [id].
  void cancelDownload(String id);

  /// Retries a cancelled or failed download matching [id].
  void retryDownload(String id);

  /// Removes download [id] from history.
  void dismissDownload(String id);

  /// Cancels active downloads and clears download history.
  void clearAll();

  /// Reads embedded metadata from [stagingPath] when supported, or `null`.
  Future<ExtractedAudioMetadata?> readStagingMetadata(String? stagingPath);

  /// Commits reviewed save-time metadata for [id], returning `null` on success
  /// or an actionable error message on failure.
  Future<String?> saveReviewedMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
    required String fileName,
    Uint8List? artworkBytes,
  });

  /// Releases subscriptions, timers, and owned resources.
  void dispose();
}
