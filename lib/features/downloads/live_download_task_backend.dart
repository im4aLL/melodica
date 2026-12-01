import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/download_item.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/platform/metadata/metadata_models.dart';
import 'direct_audio_download_manager.dart';
import 'download_task_backend.dart';

/// Live [DownloadTaskBackend] delegating state and actions to
/// [DirectAudioDownloadManager].
class LiveDownloadTaskBackend implements DownloadTaskBackend {
  /// Creates a [LiveDownloadTaskBackend] backed by [downloadManager].
  LiveDownloadTaskBackend({
    required DirectAudioDownloadManager downloadManager,
  }) : _downloadManager = downloadManager,
       _items = List<DownloadItem>.of(downloadManager.items) {
    _itemsSubscription = downloadManager.itemsStream.listen(
      _handleLiveItemsChanged,
    );
  }

  final DirectAudioDownloadManager _downloadManager;
  final List<DownloadItem> _items;
  StreamSubscription<List<DownloadItem>>? _itemsSubscription;
  VoidCallback? _onChanged;
  Object? _initializationError;
  bool _isDisposed = false;

  @override
  bool get isLive => true;

  @override
  bool get requiresAudioExtensionOnSubmit => false;

  @override
  bool get hasInitialized => _downloadManager.hasInitialized;

  @override
  Object? get initializationError =>
      _initializationError ?? _downloadManager.initializationError;

  @override
  Stream<PersistenceFailure> get failureStream =>
      _downloadManager.failureStream;

  @override
  List<DownloadItem> get items => List<DownloadItem>.unmodifiable(_items);

  @override
  void attachListener(VoidCallback listener) {
    _onChanged = listener;
  }

  @override
  Future<void> initialize() async {
    try {
      await _downloadManager.initialize();
      _initializationError = null;
      _handleLiveItemsChanged(_downloadManager.items);
    } on Object catch (error) {
      _initializationError = error;
      _notifyChanged();
    }
  }

  @override
  Future<void> syncNotification() => _downloadManager.syncNotification();

  @override
  void submitUrl(String url) {
    _runLiveAction('submitUrl', () => _downloadManager.enqueueDownload(url));
  }

  @override
  void cancelDownload(String id) {
    _runLiveAction('cancelDownload', () => _downloadManager.cancelDownload(id));
  }

  @override
  void retryDownload(String id) {
    _runLiveAction('retryDownload', () => _downloadManager.retryDownload(id));
  }

  @override
  void dismissDownload(String id) {
    _runLiveAction(
      'dismissDownload',
      () => _downloadManager.dismissDownload(id),
    );
  }

  @override
  void clearAll() {
    _runLiveAction('clearAll', _downloadManager.clearAll);
  }

  @override
  Future<ExtractedAudioMetadata?> readStagingMetadata(String? stagingPath) {
    return _downloadManager.readStagingMetadata(stagingPath);
  }

  @override
  Future<String?> saveReviewedMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
    required String fileName,
    Uint8List? artworkBytes,
  }) async {
    try {
      return await _downloadManager.saveReviewedMetadata(
        id: id,
        title: title,
        artist: artist,
        album: album,
        fileName: fileName,
        artworkBytes: artworkBytes,
      );
    } on Object catch (error) {
      debugPrint('DownloadsController.saveReviewedMetadata failed: $error');

      if (!_isDisposed && _downloadManager.initializationError != null) {
        _initializationError = _downloadManager.initializationError;
        _notifyChanged();
      }
      return 'Could not save file to Music/Melodica/.';
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _onChanged = null;
    unawaited(_itemsSubscription?.cancel());
  }

  /// Runs an async manager [action] safely so transient initialization or
  /// persistence errors never escape as unhandled async exceptions.
  void _runLiveAction(String actionName, Future<Object?> Function() action) {
    unawaited(
      action().then<void>((_) {}, onError: (Object error) {
        debugPrint('DownloadsController.$actionName failed: $error');

        if (!_isDisposed && _downloadManager.initializationError != null) {
          _initializationError = _downloadManager.initializationError;
          _notifyChanged();
        }
      }),
    );
  }

  /// Replaces [_items] from a live [DirectAudioDownloadManager] snapshot.
  void _handleLiveItemsChanged(List<DownloadItem> nextItems) {
    if (_isDisposed) {
      return;
    }

    _items
      ..clear()
      ..addAll(nextItems);
    _notifyChanged();
  }

  /// Invokes the attached change listener when this backend is still active.
  void _notifyChanged() {
    if (!_isDisposed) {
      _onChanged?.call();
    }
  }
}
