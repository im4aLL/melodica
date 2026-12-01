import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/download_item.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/platform/metadata/metadata_models.dart';
import 'download_item_transitions.dart';
import 'download_task_backend.dart';
import 'download_title_formatter.dart';

/// In-memory simulated [DownloadTaskBackend] used for isolated widget tests
/// and UI previews.
class SimulatedDownloadTaskBackend implements DownloadTaskBackend {
  /// Creates a [SimulatedDownloadTaskBackend] seeded with [initialItems].
  SimulatedDownloadTaskBackend({
    required List<DownloadItem> initialItems,
    required this.simulationTickDuration,
  }) : _items = List<DownloadItem>.of(initialItems);

  /// Interval between simulated progress ticks.
  final Duration simulationTickDuration;

  final List<DownloadItem> _items;
  final Map<String, Timer> _activeTimers = <String, Timer>{};
  VoidCallback? _onChanged;
  int _nextIdCounter = 1;
  bool _isDisposed = false;

  @override
  bool get isLive => false;

  @override
  bool get requiresAudioExtensionOnSubmit => true;

  @override
  bool get hasInitialized => true;

  @override
  Object? get initializationError => null;

  @override
  Stream<PersistenceFailure> get failureStream =>
      const Stream<PersistenceFailure>.empty();

  @override
  List<DownloadItem> get items => List<DownloadItem>.unmodifiable(_items);

  @override
  void attachListener(VoidCallback listener) {
    _onChanged = listener;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> syncNotification() async {}

  @override
  void submitUrl(String url) {
    final Uri uri = Uri.parse(url);
    final String fileName = deriveDownloadFileName(uri);
    final String derivedTitle = deriveDownloadTitleFromFileName(fileName);
    final String id = 'dl_mock_${_nextIdCounter++}';
    const int mockTotalBytes = 12400000;

    final DownloadItem item = DownloadItem(
      id: id,
      url: url,
      status: DownloadStatus.downloading,
      suggestedFileName: fileName,
      title: derivedTitle,
      artist: 'Unknown Artist',
      album: 'Unknown Album',
      progress: 0.05,
      bytesReceived: (mockTotalBytes * 0.05).round(),
      totalBytes: mockTotalBytes,
      createdAt: DateTime.now(),
    );

    _items.insert(0, item);
    _notifyChanged();
    _startSimulation(id);
  }

  @override
  void cancelDownload(String id) {
    _cancelTimer(id);
    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    final DownloadItem current = _items[index];

    if (current.status != DownloadStatus.downloading) {
      return;
    }

    _items[index] = applyCancelledTransition(current);
    _notifyChanged();
  }

  @override
  void retryDownload(String id) {
    _cancelTimer(id);
    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    final DownloadItem current = _items[index];

    if (current.status != DownloadStatus.cancelled &&
        current.status != DownloadStatus.failed) {
      return;
    }

    _items[index] = applyRetriedTransition(current);
    _notifyChanged();
    _startSimulation(id);
  }

  @override
  void dismissDownload(String id) {
    _cancelTimer(id);
    final int index = _indexById(id);

    if (index == -1) {
      return;
    }

    _items.removeAt(index);
    _notifyChanged();
  }

  @override
  void clearAll() {
    for (final Timer timer in _activeTimers.values) {
      timer.cancel();
    }

    _activeTimers.clear();

    if (_items.isEmpty) {
      return;
    }

    _items.clear();
    _notifyChanged();
  }

  @override
  Future<ExtractedAudioMetadata?> readStagingMetadata(String? stagingPath) {
    return Future<ExtractedAudioMetadata?>.value();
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
    _cancelTimer(id);
    final int index = _indexById(id);

    if (index == -1) {
      return null;
    }

    final DownloadItem current = _items[index];

    final DownloadItem saved = applySavedMetadataTransition(
      current,
      title: title,
      artist: artist,
      album: album,
      fileName: sanitizeDownloadFileName(
        fileName,
        fallback: current.suggestedFileName,
      ),
    );
    _items[index] = (artworkBytes != null && artworkBytes.isNotEmpty)
        ? saved.copyWith(artworkBytes: artworkBytes)
        : saved;
    _notifyChanged();
    return null;
  }

  @override
  void dispose() {
    _isDisposed = true;
    _onChanged = null;

    for (final Timer timer in _activeTimers.values) {
      timer.cancel();
    }

    _activeTimers.clear();
  }

  /// Starts a finite simulated download progression for [id].
  void _startSimulation(String id) {
    _cancelTimer(id);
    const List<double> steps = <double>[0.35, 0.72, 1.0];
    int stepIndex = 0;

    _activeTimers[id] = Timer.periodic(simulationTickDuration, (Timer timer) {
      final int index = _indexById(id);

      if (index == -1 || _items[index].status != DownloadStatus.downloading) {
        _cancelTimer(id);
        return;
      }

      final DownloadItem current = _items[index];
      final double nextProgress = steps[stepIndex];
      final int totalBytes = current.totalBytes ?? 12400000;
      final int nextBytes = (totalBytes * nextProgress).round();
      stepIndex += 1;

      if (nextProgress >= 1.0) {
        _items[index] = current.copyWith(
          status: DownloadStatus.readyToSave,
          progress: 1.0,
          bytesReceived: totalBytes,
          totalBytes: totalBytes,
        );
        _cancelTimer(id);
      } else {
        _items[index] = current.copyWith(
          progress: nextProgress,
          bytesReceived: nextBytes,
          totalBytes: totalBytes,
        );
      }

      _notifyChanged();
    });
  }

  /// Cancels and removes any active timer associated with [id].
  void _cancelTimer(String id) {
    _activeTimers.remove(id)?.cancel();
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

  /// Invokes the attached change listener when this backend is still active.
  void _notifyChanged() {
    if (!_isDisposed) {
      _onChanged?.call();
    }
  }
}
