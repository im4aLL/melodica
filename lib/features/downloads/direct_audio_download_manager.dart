import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../core/artwork/artwork_cache_service.dart';
import '../../core/database/download_repository.dart';
import '../../core/database/track_repository.dart';
import '../../core/models/download_item.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/platform/downloads/download_notification_service.dart';
import '../../core/platform/media_storage/media_storage_gateway.dart';
import '../../core/platform/metadata/metadata_models.dart';
import '../../core/platform/metadata/metadata_service.dart';
import 'audio_url_validator.dart';
import 'download_item_transitions.dart';
import 'download_notification_coordinator.dart';
import 'download_save_coordinator.dart';
import 'download_staging_store.dart';
import 'download_startup_reconciler.dart';
import 'download_title_formatter.dart';
import 'http_audio_downloader.dart';

/// Clock callback returning the current timestamp for new download records.
typedef DownloadClock = DateTime Function();

/// Manages queued and concurrent direct-URL audio downloads, SQLite
/// persistence, app-private staging cleanup, live progress streaming, and
/// background Android notifications.
class DirectAudioDownloadManager {
  /// Creates a [DirectAudioDownloadManager].
  ///
  /// Throws an [ArgumentError] when [maxConcurrentDownloads] is less than `1`.
  DirectAudioDownloadManager({
    required this._downloadRepository,
    required DownloadStagingStore stagingStore,
    AudioDownloader? downloader,
    DownloadNotificationService notificationService =
        const NoopDownloadNotificationService(),
    MetadataService? metadataService,
    MediaStorageGateway? mediaStorageGateway,
    TrackRepository? trackRepository,
    ArtworkCacheService? artworkCacheService,
    this.maxConcurrentDownloads = 3,
    this.notificationThrottleInterval = const Duration(seconds: 1),
    DownloadClock? clock,
  }) : _stagingStore = stagingStore,
       _downloader =
           downloader ?? HttpAudioDownloader(stagingStore: stagingStore),
       _clock = clock ?? DateTime.now,
       _notificationCoordinator = DownloadNotificationCoordinator(
         notificationService: notificationService,
         throttleInterval: notificationThrottleInterval,
         clock: clock,
       ),
       _startupReconciler = DownloadStartupReconciler(
         downloadRepository: _downloadRepository,
         stagingStore: stagingStore,
       ),
       _saveCoordinator = DownloadSaveCoordinator(
         metadataService: metadataService,
         mediaStorageGateway: mediaStorageGateway,
         trackRepository: trackRepository,
         artworkCacheService: artworkCacheService,
       ) {
    if (maxConcurrentDownloads <= 0) {
      throw ArgumentError.value(
        maxConcurrentDownloads,
        'maxConcurrentDownloads',
        'Must be greater than 0.',
      );
    }
  }

  /// Maximum number of HTTP downloads executed concurrently.
  final int maxConcurrentDownloads;

  /// Minimum interval between progress-only notification updates.
  final Duration notificationThrottleInterval;

  final DownloadRepository _downloadRepository;
  final DownloadStagingStore _stagingStore;
  final AudioDownloader _downloader;
  final DownloadClock _clock;
  final DownloadNotificationCoordinator _notificationCoordinator;
  final DownloadStartupReconciler _startupReconciler;
  final DownloadSaveCoordinator _saveCoordinator;

  final List<DownloadItem> _items = <DownloadItem>[];
  final Queue<String> _pendingQueue = Queue<String>();
  final Map<String, AudioDownloadCancelToken> _activeTokens =
      <String, AudioDownloadCancelToken>{};
  final Map<String, int> _attempts = <String, int>{};
  final Set<String> _savingIds = <String>{};
  final Set<Future<void>> _pendingWrites = <Future<void>>{};
  final StreamController<List<DownloadItem>> _itemsController =
      StreamController<List<DownloadItem>>.broadcast();
  final StreamController<PersistenceFailure> _failureController =
      StreamController<PersistenceFailure>.broadcast();

  Future<void>? _initializeFuture;
  Object? _initializationError;
  bool _hasInitialized = false;
  bool _isDisposed = false;
  int _idSequence = 1;

  /// Whether persisted download history has been loaded and reconciled.
  bool get hasInitialized => _hasInitialized;

  /// Most recent error encountered during [initialize], or `null` when healthy.
  Object? get initializationError => _initializationError;

  /// Unmodifiable snapshot of download items in newest-first display order.
  List<DownloadItem> get items => List<DownloadItem>.unmodifiable(_items);

  /// Broadcast stream emitting updated download lists whenever state changes.
  Stream<List<DownloadItem>> get itemsStream => _itemsController.stream;

  /// Broadcast stream emitting recoverable SQLite or staging persistence
  /// failures for user-facing feedback.
  Stream<PersistenceFailure> get failureStream => _failureController.stream;

  /// Loads persisted downloads from SQLite and reconciles any interrupted
  /// transfers, missing staging files, and orphaned files from previous runs.
  ///
  /// If initialization fails, the cached future is cleared so a subsequent call
  /// can retry cleanly.
  Future<void> initialize() {
    if (_isDisposed) {
      return Future<void>.value();
    }

    return _initializeFuture ??= _runInitialize();
  }

  /// Waits until all in-flight asynchronous SQLite writes have settled.
  Future<void> flushPendingWrites() async {
    while (_pendingWrites.isNotEmpty) {
      await Future.wait<void>(List<Future<void>>.of(_pendingWrites));
    }
  }

  /// Reconciles the OS download notification with the current set of active
  /// downloads, cancelling any stale notification when nothing is downloading.
  Future<void> syncNotification() => _syncNotification(force: true);

  /// Enqueues a new direct audio download for [rawUrl], persists it in SQLite,
  /// and starts transfer immediately when a concurrency slot is available.
  ///
  /// Throws an [ArgumentError] when [rawUrl] is not a valid direct HTTP/HTTPS
  /// URL.
  Future<DownloadItem> enqueueDownload(String rawUrl) async {
    final String? validationError = AudioUrlValidator.validateUrl(
      rawUrl,
      requireAudioExtension: false,
    );

    if (validationError != null) {
      throw ArgumentError.value(rawUrl, 'rawUrl', validationError);
    }

    await initialize();

    final String trimmedUrl = rawUrl.trim();
    final Uri uri = Uri.parse(trimmedUrl);
    final String initialFileName = AudioUrlValidator.deriveInitialFileName(uri);
    final String initialTitle = deriveDownloadTitleFromFileName(
      initialFileName,
    );
    final DateTime now = _clock();
    final String id = 'dl_${now.microsecondsSinceEpoch}_${_idSequence++}';

    final DownloadItem item = DownloadItem(
      id: id,
      url: trimmedUrl,
      status: DownloadStatus.downloading,
      suggestedFileName: initialFileName,
      title: initialTitle,
      progress: 0.0,
      bytesReceived: 0,
      createdAt: now,
    );

    _items.insert(0, item);
    _emitItems();

    final bool persisted = await _trackWrite(
      operation: 'enqueue_download',
      userMessage: 'Could not save download state. Tap Retry to try again.',
      action: () => _downloadRepository.upsertDownload(item),
    );

    if (!persisted) {
      final DownloadItem failed = applyFailedTransition(
        item,
        errorMessage: 'Could not save download state. Tap Retry to try again.',
      );
      final int index = _indexById(id);

      if (index != -1) {
        _items[index] = failed;
        _emitItems();
      }

      return failed;
    }

    _pendingQueue.addLast(id);
    _pumpQueue();
    unawaited(_syncNotification(force: true));

    return item;
  }

  /// Aborts an active or queued download matching [id], deletes any partial
  /// staging file, and transitions its persisted status to
  /// [DownloadStatus.cancelled].
  Future<void> cancelDownload(String id) async {
    await initialize();

    _pendingQueue.remove(id);
    _activeTokens[id]?.cancel();

    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    final DownloadItem current = _items[index];

    if (current.status != DownloadStatus.downloading) {
      return;
    }

    final String? previousStagingPath = current.stagingPath;
    final DownloadItem cancelled = applyCancelledTransition(current);

    _items[index] = cancelled;
    _emitItems();

    await _stagingStore.deleteIfExistsSafely(previousStagingPath);
    await _trackWrite(
      operation: 'cancel_download',
      userMessage: 'Could not save cancelled download state.',
      action: () => _downloadRepository.upsertDownload(cancelled),
    );
    _pumpQueue();
    await _syncNotification(force: true);
  }

  /// Re-queues a cancelled or failed download matching [id].
  Future<void> retryDownload(String id) async {
    await initialize();

    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    final DownloadItem current = _items[index];

    if (current.status != DownloadStatus.cancelled &&
        current.status != DownloadStatus.failed) {
      return;
    }

    _bumpAttempt(id);

    final String? staleStagingPath = current.stagingPath;
    final DownloadItem restarted = applyRetriedTransition(current);

    _items[index] = restarted;
    _emitItems();

    await _stagingStore.deleteIfExistsSafely(staleStagingPath);
    final bool persisted = await _trackWrite(
      operation: 'retry_download',
      userMessage: 'Could not restart download. Tap Retry to try again.',
      action: () => _downloadRepository.upsertDownload(restarted),
    );

    if (!persisted) {
      final int currentIndex = _indexById(id);

      if (currentIndex != -1) {
        _items[currentIndex] = applyFailedTransition(
          restarted,
          errorMessage: 'Could not restart download. Tap Retry to try again.',
        );
        _emitItems();
      }

      return;
    }

    if (!_pendingQueue.contains(id)) {
      _pendingQueue.addLast(id);
    }

    _pumpQueue();
    await _syncNotification(force: true);
  }

  /// Removes download [id] from history, aborting if active and deleting any
  /// associated or orphaned staging file.
  Future<void> dismissDownload(String id) async {
    await initialize();

    _attempts.remove(id);
    _pendingQueue.remove(id);
    _activeTokens[id]?.cancel();

    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    final DownloadItem removed = _items.removeAt(index);
    _emitItems();

    await _stagingStore.deleteIfExistsSafely(removed.stagingPath);
    await _trackWrite(
      operation: 'dismiss_download',
      userMessage: 'Could not remove download from history.',
      action: () => _downloadRepository.deleteDownload(id),
    );
    _pumpQueue();
    await _syncNotification(force: true);
  }

  /// Cancels active downloads, deletes all staging files, and clears download
  /// history from SQLite.
  Future<void> clearAll() async {
    await initialize();

    _attempts.clear();
    _pendingQueue.clear();

    final List<AudioDownloadCancelToken> tokens =
        List<AudioDownloadCancelToken>.of(_activeTokens.values);

    for (final AudioDownloadCancelToken token in tokens) {
      token.cancel();
    }

    final List<String?> stagingPaths = _items
        .map((DownloadItem item) => item.stagingPath)
        .toList(growable: false);

    _items.clear();
    _emitItems();

    await _deleteStagingFilesSafely(stagingPaths);
    await _trackWrite(
      operation: 'clear_downloads',
      userMessage: 'Could not clear download history.',
      action: () => _downloadRepository.clearAllDownloads(),
    );
    await _notificationCoordinator.cancel();
  }

  /// Reads embedded audio metadata from [stagingPath] when [MetadataService]
  /// is configured, returning `null` otherwise.
  Future<ExtractedAudioMetadata?> readStagingMetadata(String? stagingPath) {
    return _saveCoordinator.readStagingMetadata(stagingPath);
  }

  /// Persists reviewed save-time metadata for [id], commits the staged file
  /// into `Music/Melodica/` when [MediaStorageGateway] is wired, and
  /// transitions it to [DownloadStatus.saved].
  ///
  /// Returns `null` on success or a user-facing error message if committing
  /// failed (preserving the staging file and [DownloadStatus.readyToSave]).
  Future<String?> saveReviewedMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
    required String fileName,
    Uint8List? artworkBytes,
  }) async {
    await initialize();

    final int index = _indexById(id);

    if (index == -1) {
      return null;
    }

    final DownloadItem current = _items[index];

    if (_savingIds.contains(id) ||
        current.status != DownloadStatus.readyToSave) {
      return null;
    }

    _savingIds.add(id);
    try {
      if (_saveCoordinator.hasLiveCommitPipeline) {
        final DownloadSaveResult saveResult = await _saveCoordinator
            .commitToLibrary(
              current,
              title: title,
              artist: artist,
              album: album,
              fileName: fileName,
              artworkBytes: artworkBytes,
            );

        if (!saveResult.isSuccess) {
          final String message =
              saveResult.errorMessage ??
              'Could not save file to Music/Melodica/.';
          _emitPersistenceFailure(
            operation: 'save_download_to_mediastore',
            message: message,
            cause: saveResult.cause ?? StateError(message),
          );
          return message;
        }

        final int latestIndex = _indexById(id);
        if (latestIndex != -1) {
          final DownloadItem saved = applySavedMetadataTransition(
            _items[latestIndex],
            title: saveResult.resolvedTitle!,
            artist: saveResult.resolvedArtist!,
            album: saveResult.resolvedAlbum!,
            fileName: saveResult.committed!.resolvedFileName,
          ).copyWith(clearStagingPath: true);

          _items[latestIndex] = saved;
          _emitItems();

          await _trackWrite(
            operation: 'save_download_metadata',
            userMessage: 'Could not save track metadata.',
            action: () => _downloadRepository.upsertDownload(saved),
          );
        }

        await _stagingStore.deleteIfExistsSafely(current.stagingPath);
        return null;
      }

      final DownloadItem saved = applySavedMetadataTransition(
        current,
        title: title,
        artist: artist,
        album: album,
        fileName: fileName,
      );

      _items[index] = saved;
      _emitItems();

      await _trackWrite(
        operation: 'save_download_metadata',
        userMessage: 'Could not save track metadata.',
        action: () => _downloadRepository.upsertDownload(saved),
      );
      return null;
    } finally {
      _savingIds.remove(id);
    }
  }

  /// Cancels active work, dismisses any active notification, and closes
  /// streams.
  Future<void> dispose() async {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;
    _pendingQueue.clear();
    _attempts.clear();

    for (final AudioDownloadCancelToken token in _activeTokens.values) {
      token.cancel();
    }

    _activeTokens.clear();
    await _notificationCoordinator.cancel();
    await _itemsController.close();
    await _failureController.close();
  }

  /// Derives a readable track title from [fileName] by stripping its extension
  /// and replacing separators with spaces.
  static String deriveTitleFromFileName(String fileName) {
    return deriveDownloadTitleFromFileName(fileName);
  }

  /// Executes [_performInitialize] while ensuring failures clear
  /// [_initializeFuture] so callers can retry later.
  Future<void> _runInitialize() async {
    try {
      await _performInitialize();
      _initializationError = null;
    } on Object catch (error, stackTrace) {
      _initializeFuture = null;
      _initializationError = error;
      debugPrint('DirectAudioDownloadManager.initialize failed: $error');
      _emitPersistenceFailure(
        operation: 'initialize_downloads',
        message: 'Could not load saved downloads. Please try again.',
        cause: error,
      );
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// Performs one-time SQLite hydration via [_startupReconciler].
  Future<void> _performInitialize() async {
    final List<DownloadItem>? reconciled = await _startupReconciler.reconcile(
      isDisposed: () => _isDisposed,
      onWriteFailure: _emitPersistenceFailure,
    );

    if (reconciled == null || _isDisposed) {
      return;
    }

    _items
      ..clear()
      ..addAll(reconciled);
    _hasInitialized = true;
    _emitItems();
  }

  /// Starts queued downloads while concurrency slots remain available without
  /// discarding ids whose previous attempt is still winding down.
  void _pumpQueue() {
    final List<String> deferred = <String>[];

    while (!_isDisposed &&
        _activeTokens.length < maxConcurrentDownloads &&
        _pendingQueue.isNotEmpty) {
      final String nextId = _pendingQueue.removeFirst();

      if (_activeTokens.containsKey(nextId)) {
        deferred.add(nextId);
        continue;
      }

      final int index = _indexById(nextId);

      if (index == -1 || _items[index].status != DownloadStatus.downloading) {
        continue;
      }

      final int attempt = _attempts.putIfAbsent(nextId, () => 1);
      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      _activeTokens[nextId] = token;
      unawaited(_runDownload(nextId, token, attempt));
    }

    for (int i = deferred.length - 1; i >= 0; i--) {
      _pendingQueue.addFirst(deferred[i]);
    }
  }

  /// Executes a single queued download [attempt] and reconciles its terminal
  /// outcome.
  Future<void> _runDownload(
    String id,
    AudioDownloadCancelToken token,
    int attempt,
  ) async {
    try {
      final int initialIndex = _indexById(id);

      if (initialIndex == -1) {
        return;
      }

      final String url = _items[initialIndex].url;
      final HttpAudioDownloadResult result = await _downloader.download(
        downloadId: id,
        url: url,
        cancelToken: token,
        onProgress: ({
          required double progress,
          required int bytesReceived,
          required int? totalBytes,
          required String suggestedFileName,
          required String? stagingPath,
        }) {
          _handleProgressUpdate(
            id: id,
            token: token,
            attempt: attempt,
            progress: progress,
            bytesReceived: bytesReceived,
            totalBytes: totalBytes,
            suggestedFileName: suggestedFileName,
            stagingPath: stagingPath,
          );
        },
      );

      await _applyDownloadResult(id, token, attempt, result);
    } on Object catch (error) {
      debugPrint('DirectAudioDownloadManager._runDownload($id) failed: $error');

      if (!_isDisposed && _attempts[id] == attempt) {
        final int index = _indexById(id);

        if (index != -1 && _items[index].status == DownloadStatus.downloading) {
          await _failAttempt(
            index,
            _items[index],
            errorMessage: 'Download failed unexpectedly. Tap Retry to try again.',
          );
        }
      }
    } finally {
      if (identical(_activeTokens[id], token)) {
        _activeTokens.remove(id);
      }

      if (!_isDisposed) {
        _pumpQueue();
        await _syncNotification(force: true);
      }
    }
  }

  /// Applies [result] for an in-flight download [attempt] when it is still
  /// current, deleting orphaned staging files for stale or dismissed runs.
  Future<void> _applyDownloadResult(
    String id,
    AudioDownloadCancelToken token,
    int attempt,
    HttpAudioDownloadResult result,
  ) async {
    if (_isDisposed || _attempts[id] != attempt) {
      await _stagingStore.deleteIfExistsSafely(result.stagingPath);
      return;
    }

    final int index = _indexById(id);

    if (index == -1) {
      await _stagingStore.deleteIfExistsSafely(result.stagingPath);
      return;
    }

    final DownloadItem current = _items[index];

    if (result.isCancelled ||
        token.isCancelled ||
        current.status == DownloadStatus.cancelled) {
      await _cancelAttempt(index, current, result.stagingPath);
      return;
    }

    if (result.isCompleted) {
      await _completeAttempt(index, current, result, attempt, token);
      return;
    }

    await _failAttempt(
      index,
      current,
      errorMessage: result.errorMessage ?? 'Download failed.',
      extraStagingPath: result.stagingPath,
    );
  }

  /// Transitions [current] at [index] to [DownloadStatus.cancelled] and cleans
  /// up any partial staging files.
  Future<void> _cancelAttempt(
    int index,
    DownloadItem current,
    String? resultStagingPath,
  ) async {
    await _stagingStore.deleteIfExistsSafely(resultStagingPath);
    await _stagingStore.deleteIfExistsSafely(current.stagingPath);

    final DownloadItem cancelled = applyCancelledTransition(current);

    _items[index] = cancelled;
    _emitItems();

    await _trackWrite(
      operation: 'cancel_download_attempt',
      userMessage: 'Could not save cancelled download state.',
      action: () => _downloadRepository.upsertDownload(cancelled),
    );
  }

  /// Transitions [current] at [index] to [DownloadStatus.readyToSave] after
  /// extracting any embedded metadata from the staged file, reverting to
  /// [DownloadStatus.failed] if persistence throws.
  Future<void> _completeAttempt(
    int index,
    DownloadItem current,
    HttpAudioDownloadResult result,
    int attempt,
    AudioDownloadCancelToken token,
  ) async {
    final String finalFileName = sanitizeDownloadFileName(
      result.suggestedFileName ?? current.suggestedFileName,
      fallback: current.suggestedFileName,
    );
    final ExtractedAudioMetadata? metadata = await _saveCoordinator
        .readStagingMetadata(result.stagingPath);

    if (_isDisposed || token.isCancelled || _attempts[current.id] != attempt) {
      await _stagingStore.deleteIfExistsSafely(result.stagingPath);
      return;
    }

    final int latestIndex = _indexById(current.id);
    if (latestIndex == -1 ||
        _items[latestIndex].status != DownloadStatus.downloading) {
      await _stagingStore.deleteIfExistsSafely(result.stagingPath);
      return;
    }

    final String resolvedTitle =
        (metadata?.title != null && metadata!.title!.trim().isNotEmpty)
        ? metadata.title!.trim()
        : deriveDownloadTitleFromFileName(finalFileName);

    final DownloadItem ready = _items[latestIndex].copyWith(
      status: DownloadStatus.readyToSave,
      stagingPath: result.stagingPath,
      suggestedFileName: finalFileName,
      title: resolvedTitle,
      artist: metadata?.artist,
      albumArtist: metadata?.albumArtist,
      album: metadata?.album,
      duration: metadata?.duration,
      artworkBytes: metadata?.artworkBytes,
      artworkMimeType: metadata?.artworkMimeType,
      trackNumber: metadata?.trackNumber,
      discNumber: metadata?.discNumber,
      progress: 1.0,
      bytesReceived: result.bytesReceived,
      totalBytes: result.totalBytes ?? result.bytesReceived,
      clearErrorMessage: true,
    );

    _items[latestIndex] = ready;
    _emitItems();

    final bool persisted = await _trackWrite(
      operation: 'complete_download',
      userMessage: 'Could not save completed download. Tap Retry to try again.',
      action: () => _downloadRepository.upsertDownload(ready),
    );

    if (!persisted) {
      await _stagingStore.deleteIfExistsSafely(result.stagingPath);
      final int currentIndex = _indexById(current.id);

      if (currentIndex != -1) {
        _items[currentIndex] = applyFailedTransition(
          ready,
          errorMessage:
              'Could not save completed download. Tap Retry to try again.',
        );
        _emitItems();
      }
    }
  }

  /// Transitions [current] at [index] to [DownloadStatus.failed] with
  /// [errorMessage] and cleans up any partial staging files.
  Future<void> _failAttempt(
    int index,
    DownloadItem current, {
    required String errorMessage,
    String? extraStagingPath,
  }) async {
    await _stagingStore.deleteIfExistsSafely(extraStagingPath);
    await _stagingStore.deleteIfExistsSafely(current.stagingPath);

    final DownloadItem failed = applyFailedTransition(
      current,
      errorMessage: errorMessage,
    );

    _items[index] = failed;
    _emitItems();

    await _trackWrite(
      operation: 'fail_download',
      userMessage: 'Could not save download failure state.',
      action: () => _downloadRepository.upsertDownload(failed),
    );
  }

  /// Applies a throttled live progress event for [id] and [attempt].
  void _handleProgressUpdate({
    required String id,
    required AudioDownloadCancelToken token,
    required int attempt,
    required double progress,
    required int bytesReceived,
    required int? totalBytes,
    required String suggestedFileName,
    required String? stagingPath,
  }) {
    if (_isDisposed || token.isCancelled || _attempts[id] != attempt) {
      return;
    }

    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    final DownloadItem current = _items[index];

    if (current.status != DownloadStatus.downloading) {
      return;
    }

    final bool fileMetadataChanged =
        current.suggestedFileName != suggestedFileName ||
        current.stagingPath != stagingPath;
    final DownloadItem updated = current.copyWith(
      suggestedFileName: suggestedFileName,
      title: fileMetadataChanged
          ? deriveDownloadTitleFromFileName(suggestedFileName)
          : current.title,
      stagingPath: stagingPath,
      progress: progress,
      bytesReceived: bytesReceived,
      totalBytes: totalBytes,
    );

    _items[index] = updated;
    _emitItems();

    if (fileMetadataChanged) {
      unawaited(
        _trackWrite(
          operation: 'update_download_metadata',
          userMessage: 'Could not update download metadata.',
          surfaceFailure: false,
          action: () => _downloadRepository.upsertDownload(updated),
        ),
      );
    } else {
      unawaited(
        _trackWrite(
          operation: 'update_download_progress',
          userMessage: 'Could not update download progress.',
          surfaceFailure: false,
          action: () => _downloadRepository.updateProgress(
            id,
            progress: progress,
            bytesReceived: bytesReceived,
            totalBytes: totalBytes,
          ),
        ),
      );
    }

    unawaited(_syncNotification(force: false));
  }

  /// Delegates notification updates to [_notificationCoordinator] while
  /// guarding against disposal and unexpected errors.
  Future<void> _syncNotification({bool force = false}) async {
    if (_isDisposed) {
      return;
    }

    try {
      await _notificationCoordinator.sync(_items, force: force);
    } on Object catch (error) {
      debugPrint('DirectAudioDownloadManager._syncNotification failed: $error');
    }
  }

  /// Executes and tracks an async repository write, logging and optionally
  /// surfacing [PersistenceFailure] on error.
  Future<bool> _trackWrite({
    required String operation,
    required String userMessage,
    required Future<void> Function() action,
    bool surfaceFailure = true,
  }) {
    final Future<bool> tracked = _executeWrite(
      operation: operation,
      userMessage: userMessage,
      action: action,
      surfaceFailure: surfaceFailure,
    );
    _pendingWrites.add(tracked);
    tracked.whenComplete(() {
      _pendingWrites.remove(tracked);
    });
    return tracked;
  }

  /// Runs a repository [action], catching errors so they never escape as
  /// unhandled async exceptions.
  Future<bool> _executeWrite({
    required String operation,
    required String userMessage,
    required Future<void> Function() action,
    required bool surfaceFailure,
  }) async {
    try {
      await action();
      return true;
    } on Object catch (error) {
      debugPrint('DirectAudioDownloadManager.$operation failed: $error');

      if (surfaceFailure) {
        _emitPersistenceFailure(
          operation: operation,
          message: userMessage,
          cause: error,
        );
      }

      return false;
    }
  }

  /// Deletes multiple staging files best-effort, logging unexpected errors.
  Future<void> _deleteStagingFilesSafely(Iterable<String?> stagingPaths) async {
    try {
      await _stagingStore.deleteStagingFiles(stagingPaths);
    } on Object catch (error) {
      debugPrint('Failed to delete staging files: $error');
    }
  }

  /// Increments the attempt version for [id] so stale in-flight runs bail out.
  int _bumpAttempt(String id) {
    final int next = (_attempts[id] ?? 0) + 1;
    _attempts[id] = next;
    return next;
  }

  /// Finds the index of the item matching [id], or `-1` if absent.
  int _indexById(String id) {
    for (int i = 0; i < _items.length; i++) {
      if (_items[i].id == id) {
        return i;
      }
    }

    return -1;
  }

  /// Emits a recoverable [PersistenceFailure] when listeners are attached.
  void _emitPersistenceFailure({
    required String operation,
    required String message,
    required Object cause,
  }) {
    if (!_isDisposed && !_failureController.isClosed) {
      _failureController.add(
        PersistenceFailure(
          operation: operation,
          message: message,
          cause: cause,
        ),
      );
    }
  }

  /// Emits an unmodifiable snapshot of [_items] to stream listeners.
  void _emitItems() {
    if (!_isDisposed && !_itemsController.isClosed) {
      _itemsController.add(List<DownloadItem>.unmodifiable(_items));
    }
  }
}
