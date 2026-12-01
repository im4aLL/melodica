import 'dart:async';

import 'package:melodica/features/downloads/audio_downloader.dart';

/// Test [AudioDownloader] whose transfers stay pending until a test resolves
/// the matching gate.
///
/// Queueing, concurrency, progress, and cancellation behaviour of the download
/// manager can therefore be asserted deterministically without sockets or
/// timers. Triggering the cancel token resolves the pending transfer with
/// [HttpAudioDownloadResult.cancelled] so manager reconciliation runs exactly
/// as it does in production.
class GatedAudioDownloader implements AudioDownloader {
  /// Creates a gated downloader.
  ///
  /// Set [completeOnCancel] to `false` to leave a cancelled transfer
  /// pending, so a test can resolve a stale attempt explicitly and prove
  /// attempt versioning.
  GatedAudioDownloader({this.completeOnCancel = true});

  /// Whether triggering the cancel token resolves the pending transfer with
  /// [HttpAudioDownloadResult.cancelled].
  ///
  /// When `false`, the transfer stays pending so a later explicit
  /// [finishAttempt] can deliver a stale result to the manager.
  final bool completeOnCancel;

  final List<String> _startedIds = <String>[];
  final Map<String, Completer<HttpAudioDownloadResult>> _gates =
      <String, Completer<HttpAudioDownloadResult>>{};
  final Map<String, List<Completer<HttpAudioDownloadResult>>> _gateHistory =
      <String, List<Completer<HttpAudioDownloadResult>>>{};
  final Map<String, DownloadProgressCallback> _progressCallbacks =
      <String, DownloadProgressCallback>{};
  final Set<String> _cancelledIds = <String>{};

  int _runningCount = 0;
  int _maxObservedConcurrency = 0;

  /// Download ids in the order their transfers started.
  List<String> get startedIds => List<String>.unmodifiable(_startedIds);

  /// Ids whose cancel token was triggered while the transfer was pending.
  Set<String> get cancelledIds => Set<String>.unmodifiable(_cancelledIds);

  /// Highest number of transfers pending at the same time.
  int get maxObservedConcurrency => _maxObservedConcurrency;

  /// Whether [downloadId] currently has an unresolved transfer.
  bool isPending(String downloadId) => _gates.containsKey(downloadId);

  @override
  Future<HttpAudioDownloadResult> download({
    required String downloadId,
    required String url,
    required AudioDownloadCancelToken cancelToken,
    required DownloadProgressCallback onProgress,
  }) async {
    _startedIds.add(downloadId);
    _runningCount += 1;

    if (_runningCount > _maxObservedConcurrency) {
      _maxObservedConcurrency = _runningCount;
    }

    final Completer<HttpAudioDownloadResult> gate =
        Completer<HttpAudioDownloadResult>();
    _gates[downloadId] = gate;
    _gateHistory
        .putIfAbsent(
          downloadId,
          () => <Completer<HttpAudioDownloadResult>>[],
        )
        .add(gate);
    _progressCallbacks[downloadId] = onProgress;

    void handleCancel() {
      _cancelledIds.add(downloadId);

      if (completeOnCancel && !gate.isCompleted) {
        gate.complete(const HttpAudioDownloadResult.cancelled());
      }
    }

    cancelToken.addListener(handleCancel);

    try {
      return await gate.future;
    } finally {
      cancelToken.removeListener(handleCancel);

      if (identical(_gates[downloadId], gate)) {
        _gates.remove(downloadId);
      }

      if (identical(_progressCallbacks[downloadId], onProgress)) {
        _progressCallbacks.remove(downloadId);
      }

      _runningCount -= 1;
    }
  }

  /// Emits one progress event for the pending [downloadId] transfer.
  void emitProgress(
    String downloadId, {
    required double progress,
    required int bytesReceived,
    int? totalBytes,
    String suggestedFileName = 'track.mp3',
    String? stagingPath,
  }) {
    _progressCallbacks[downloadId]?.call(
      progress: progress,
      bytesReceived: bytesReceived,
      totalBytes: totalBytes,
      suggestedFileName: suggestedFileName,
      stagingPath: stagingPath,
    );
  }

  /// Resolves the current pending [downloadId] transfer with [result].
  void finish(String downloadId, HttpAudioDownloadResult result) {
    final Completer<HttpAudioDownloadResult>? gate = _gates[downloadId];

    if (gate != null && !gate.isCompleted) {
      gate.complete(result);
    }
  }

  /// Whether the [attemptIndex]-th transfer for [downloadId] is still pending.
  ///
  /// Attempt indexes are zero-based in start order, so index `0` is the first
  /// transfer started for a download id.
  bool isAttemptPending(String downloadId, int attemptIndex) {
    return _attemptGate(downloadId, attemptIndex)?.isCompleted == false;
  }

  /// Resolves the [attemptIndex]-th transfer for [downloadId] with [result].
  ///
  /// This allows a test to deliver a stale result from a previous attempt after
  /// a retry has already started a newer attempt for the same download id.
  void finishAttempt(
    String downloadId,
    int attemptIndex,
    HttpAudioDownloadResult result,
  ) {
    final Completer<HttpAudioDownloadResult>? gate = _attemptGate(
      downloadId,
      attemptIndex,
    );

    if (gate != null && !gate.isCompleted) {
      gate.complete(result);
    }
  }

  /// Returns the gate recorded for [attemptIndex] of [downloadId], if any.
  Completer<HttpAudioDownloadResult>? _attemptGate(
    String downloadId,
    int attemptIndex,
  ) {
    final List<Completer<HttpAudioDownloadResult>>? gates =
        _gateHistory[downloadId];

    if (gates == null || attemptIndex < 0 || attemptIndex >= gates.length) {
      return null;
    }

    return gates[attemptIndex];
  }
}
