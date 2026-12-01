import 'package:flutter/foundation.dart';

/// Callback reporting live byte transfer progress for an active download.
typedef DownloadProgressCallback = void Function({
  required double progress,
  required int bytesReceived,
  required int? totalBytes,
  required String suggestedFileName,
  required String? stagingPath,
});

/// Cancellation token allowing callers to abort an in-flight audio download.
class AudioDownloadCancelToken {
  /// Creates an active [AudioDownloadCancelToken].
  AudioDownloadCancelToken();

  bool _isCancelled = false;
  final List<VoidCallback> _listeners = <VoidCallback>[];

  /// Whether cancellation has been requested.
  bool get isCancelled => _isCancelled;

  /// Registers [listener] to run immediately when [cancel] is invoked.
  void addListener(VoidCallback listener) {
    if (_isCancelled) {
      listener();
      return;
    }

    _listeners.add(listener);
  }

  /// Removes a previously registered [listener].
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  /// Marks this token cancelled and notifies registered listeners once.
  void cancel() {
    if (_isCancelled) {
      return;
    }

    _isCancelled = true;
    final List<VoidCallback> snapshot = List<VoidCallback>.of(_listeners);
    _listeners.clear();

    for (final VoidCallback listener in snapshot) {
      listener();
    }
  }
}

/// Outcome of a single direct HTTP/HTTPS audio download attempt.
@immutable
class HttpAudioDownloadResult {
  /// Creates a completed [HttpAudioDownloadResult].
  const HttpAudioDownloadResult.completed({
    required this.stagingPath,
    required this.suggestedFileName,
    required this.bytesReceived,
    required this.totalBytes,
  }) : isCompleted = true,
       isCancelled = false,
       errorMessage = null;

  /// Creates a cancelled [HttpAudioDownloadResult].
  const HttpAudioDownloadResult.cancelled()
    : isCompleted = false,
      isCancelled = true,
      stagingPath = null,
      suggestedFileName = null,
      bytesReceived = 0,
      totalBytes = null,
      errorMessage = null;

  /// Creates a failed [HttpAudioDownloadResult] with an actionable
  /// [errorMessage].
  const HttpAudioDownloadResult.failed(this.errorMessage)
    : isCompleted = false,
      isCancelled = false,
      stagingPath = null,
      suggestedFileName = null,
      bytesReceived = 0,
      totalBytes = null;

  /// Whether the audio file finished downloading into staging.
  final bool isCompleted;

  /// Whether the download was aborted by the user.
  final bool isCancelled;

  /// App-private staging file path when [isCompleted] is `true`.
  final String? stagingPath;

  /// Final resolved filename (with audio extension) when [isCompleted] is
  /// `true`.
  final String? suggestedFileName;

  /// Total bytes written to staging when [isCompleted] is `true`.
  final int bytesReceived;

  /// Total expected/final bytes when [isCompleted] is `true`.
  final int? totalBytes;

  /// Actionable error message when neither completed nor cancelled.
  final String? errorMessage;
}

/// Boundary contract for executing a single direct audio file download into
/// app-private staging.
abstract interface class AudioDownloader {
  /// Downloads [url] for [downloadId] into staging, invoking [onProgress] as
  /// chunks arrive and aborting cleanly when [cancelToken] is triggered.
  Future<HttpAudioDownloadResult> download({
    required String downloadId,
    required String url,
    required AudioDownloadCancelToken cancelToken,
    required DownloadProgressCallback onProgress,
  });
}
