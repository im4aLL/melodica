import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'audio_downloader.dart';
import 'audio_url_validator.dart';
import 'download_staging_store.dart';
import 'download_title_formatter.dart';

export 'audio_downloader.dart';

/// Factory creating a configured [HttpClient] for direct audio downloads.
typedef HttpClientFactory = HttpClient Function();

/// Sentinel exception raised when an active HTTP download stops receiving
/// chunks for longer than [HttpAudioDownloader.stallTimeout].
class _DownloadStalledException implements Exception {
  /// Creates a [_DownloadStalledException].
  const _DownloadStalledException();
}

/// Sentinel exception raised when a download exceeds
/// [HttpAudioDownloader.maxDownloadBytes].
class _DownloadSizeExceededException implements Exception {
  /// Creates a [_DownloadSizeExceededException] for [maxBytes].
  const _DownloadSizeExceededException(this.maxBytes);

  /// Configured maximum allowed download size in bytes.
  final int maxBytes;
}

/// Executes a single direct HTTP/HTTPS audio download to [DownloadStagingStore]
/// with fail-fast response header inspection, stall detection, size capping,
/// and immediate cancellation.
class HttpAudioDownloader implements AudioDownloader {
  /// Creates an [HttpAudioDownloader].
  HttpAudioDownloader({
    required this._stagingStore,
    HttpClientFactory? httpClientFactory,
    this.connectionTimeout = const Duration(seconds: 20),
    this.stallTimeout = const Duration(seconds: 30),
    this.maxDownloadBytes = defaultMaxDownloadBytes,
    this.progressThrottleInterval = const Duration(milliseconds: 100),
  }) : _httpClientFactory = httpClientFactory ?? HttpClient.new {
    if (stallTimeout <= Duration.zero) {
      throw ArgumentError.value(
        stallTimeout,
        'stallTimeout',
        'Must be greater than zero.',
      );
    }

    if (maxDownloadBytes <= 0) {
      throw ArgumentError.value(
        maxDownloadBytes,
        'maxDownloadBytes',
        'Must be greater than 0.',
      );
    }
  }

  /// Default maximum size (500 MiB) permitted for a single audio download.
  static const int defaultMaxDownloadBytes = 500 * 1024 * 1024;

  static const int _maxRedirects = 5;

  final DownloadStagingStore _stagingStore;
  final HttpClientFactory _httpClientFactory;

  /// Timeout applied when establishing HTTP connections.
  final Duration connectionTimeout;

  /// Maximum idle duration permitted between incoming response chunks before
  /// aborting the transfer as stalled.
  final Duration stallTimeout;

  /// Maximum number of bytes accepted for a single audio download.
  final int maxDownloadBytes;

  /// Minimum interval between progress callbacks during streaming.
  final Duration progressThrottleInterval;

  @override
  Future<HttpAudioDownloadResult> download({
    required String downloadId,
    required String url,
    required AudioDownloadCancelToken cancelToken,
    required DownloadProgressCallback onProgress,
  }) async {
    final Uri? initialUri = Uri.tryParse(url.trim());

    if (initialUri == null) {
      return const HttpAudioDownloadResult.failed(
        'Enter a valid http:// or https:// audio URL.',
      );
    }

    if (cancelToken.isCancelled) {
      return const HttpAudioDownloadResult.cancelled();
    }

    final HttpClient client = _httpClientFactory()
      ..connectionTimeout = connectionTimeout;
    HttpClientRequest? activeRequest;
    String? stagingPath;

    void abortRequest() {
      activeRequest?.abort();
    }

    cancelToken.addListener(abortRequest);

    try {
      final HttpClientRequest request = await client.getUrl(initialUri);
      activeRequest = request;
      request
        ..followRedirects = true
        ..maxRedirects = _maxRedirects
        ..headers.set(HttpHeaders.acceptHeader, 'audio/*, */*;q=0.8')
        ..headers.set(HttpHeaders.userAgentHeader, 'Melodica/1.0 (Android)');

      if (cancelToken.isCancelled) {
        request.abort();
        return const HttpAudioDownloadResult.cancelled();
      }

      final HttpClientResponse response = await request.close().timeout(
        stallTimeout,
        onTimeout: () {
          request.abort();
          throw const _DownloadStalledException();
        },
      );

      if (cancelToken.isCancelled) {
        await _abortResponse(response);
        return const HttpAudioDownloadResult.cancelled();
      }

      final Uri effectiveUri = _resolveEffectiveUri(initialUri, response);
      final AudioResponseInspection inspection =
          AudioUrlValidator.inspectResponseHeaders(
            effectiveUri: effectiveUri,
            statusCode: response.statusCode,
            contentType: response.headers.value(HttpHeaders.contentTypeHeader),
            contentDisposition: response.headers.value('content-disposition'),
          );

      if (!inspection.isAccepted) {
        await _abortResponse(response);
        return HttpAudioDownloadResult.failed(
          inspection.errorMessage ??
              'Only direct audio file URLs (.mp3, .m4a, .flac, .ogg, .wav, .opus) are supported.',
        );
      }

      final String resolvedFileName = inspection.suggestedFileName!;
      final String resolvedExtension = inspection.extension!;
      final int? totalBytes = response.contentLength > 0
          ? response.contentLength
          : null;

      if (totalBytes != null && totalBytes > maxDownloadBytes) {
        await _abortResponse(response);
        return HttpAudioDownloadResult.failed(
          _describeSizeLimitError(maxDownloadBytes),
        );
      }

      stagingPath = await _stagingStore.stagingPathFor(
        downloadId: downloadId,
        extension: resolvedExtension,
      );

      _notifyProgressSafely(
        onProgress,
        progress: 0.0,
        bytesReceived: 0,
        totalBytes: totalBytes,
        suggestedFileName: resolvedFileName,
        stagingPath: stagingPath,
      );

      final int bytesReceived = await _streamResponseToFile(
        response: response,
        stagingPath: stagingPath,
        totalBytes: totalBytes,
        suggestedFileName: resolvedFileName,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );

      if (cancelToken.isCancelled) {
        await _stagingStore.deleteStagingFile(stagingPath);
        return const HttpAudioDownloadResult.cancelled();
      }

      if (bytesReceived <= 0) {
        await _stagingStore.deleteStagingFile(stagingPath);
        return const HttpAudioDownloadResult.failed(
          'Downloaded audio file was empty.',
        );
      }

      final bool isCompressedResponse =
          response.headers.value(HttpHeaders.contentEncodingHeader) != null;

      if (totalBytes != null &&
          totalBytes > 0 &&
          !isCompressedResponse &&
          bytesReceived < totalBytes) {
        await _stagingStore.deleteStagingFile(stagingPath);
        return const HttpAudioDownloadResult.failed(
          'Download was interrupted before completing. Check your connection and try again.',
        );
      }

      return HttpAudioDownloadResult.completed(
        stagingPath: stagingPath,
        suggestedFileName: resolvedFileName,
        bytesReceived: bytesReceived,
        totalBytes: totalBytes ?? bytesReceived,
      );
    } on Object catch (error) {
      await _stagingStore.deleteStagingFile(stagingPath);

      if (cancelToken.isCancelled) {
        return const HttpAudioDownloadResult.cancelled();
      }

      return HttpAudioDownloadResult.failed(_describeError(error));
    } finally {
      activeRequest = null;
      cancelToken.removeListener(abortRequest);
      client.close(force: true);
    }
  }

  /// Streams [response] bytes into [stagingPath] while enforcing
  /// [stallTimeout], [maxDownloadBytes], [onProgress] throttling, and
  /// [cancelToken].
  Future<int> _streamResponseToFile({
    required HttpClientResponse response,
    required String stagingPath,
    required int? totalBytes,
    required String suggestedFileName,
    required AudioDownloadCancelToken cancelToken,
    required DownloadProgressCallback onProgress,
  }) async {
    final File targetFile = File(stagingPath);
    final IOSink sink = targetFile.openWrite();
    final Completer<int> completer = Completer<int>();
    StreamSubscription<List<int>>? subscription;
    Timer? stallTimer;

    int bytesReceived = 0;
    double lastReportedProgress = 0.0;
    DateTime lastReportAt = DateTime.fromMillisecondsSinceEpoch(0);
    bool isFinished = false;

    Future<void> finishWithError(Object error, StackTrace stackTrace) async {
      if (isFinished) {
        return;
      }

      isFinished = true;
      stallTimer?.cancel();
      await subscription?.cancel();
      await _closeSinkSafely(sink);

      if (!completer.isCompleted) {
        completer.completeError(error, stackTrace);
      }
    }

    Future<void> finishWithCancel() async {
      if (isFinished) {
        return;
      }

      isFinished = true;
      stallTimer?.cancel();
      await subscription?.cancel();
      await _closeSinkSafely(sink);

      if (!completer.isCompleted) {
        completer.complete(bytesReceived);
      }
    }

    void resetStallTimer() {
      stallTimer?.cancel();
      stallTimer = Timer(stallTimeout, () {
        unawaited(
          finishWithError(
            const _DownloadStalledException(),
            StackTrace.current,
          ),
        );
      });
    }

    void handleCancel() {
      unawaited(finishWithCancel());
    }

    unawaited(
      sink.done.then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          unawaited(finishWithError(error, stackTrace));
        },
      ),
    );

    cancelToken.addListener(handleCancel);

    try {
      resetStallTimer();
      subscription = response.listen(
        (List<int> chunk) {
          if (isFinished || cancelToken.isCancelled) {
            return;
          }

          resetStallTimer();

          final int nextBytes = bytesReceived + chunk.length;

          if (nextBytes > maxDownloadBytes) {
            unawaited(
              finishWithError(
                _DownloadSizeExceededException(maxDownloadBytes),
                StackTrace.current,
              ),
            );
            return;
          }

          try {
            sink.add(chunk);
          } on Object catch (error, stackTrace) {
            unawaited(finishWithError(error, stackTrace));
            return;
          }

          bytesReceived = nextBytes;
          final double progress = (totalBytes != null && totalBytes > 0)
              ? (bytesReceived / totalBytes).clamp(0.0, 1.0)
              : 0.0;
          final DateTime now = DateTime.now();
          final bool intervalElapsed =
              now.difference(lastReportAt) >= progressThrottleInterval;
          final bool significantDelta =
              (progress - lastReportedProgress) >= 0.02;

          if (intervalElapsed || significantDelta) {
            lastReportAt = now;
            lastReportedProgress = progress;
            _notifyProgressSafely(
              onProgress,
              progress: progress,
              bytesReceived: bytesReceived,
              totalBytes: totalBytes,
              suggestedFileName: suggestedFileName,
              stagingPath: stagingPath,
            );
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          unawaited(finishWithError(error, stackTrace));
        },
        onDone: () async {
          if (isFinished) {
            return;
          }

          isFinished = true;
          stallTimer?.cancel();

          try {
            await sink.flush();
            await sink.close();

            if (!completer.isCompleted) {
              completer.complete(bytesReceived);
            }
          } on Object catch (error, stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          }
        },
        cancelOnError: true,
      );

      return await completer.future;
    } finally {
      stallTimer?.cancel();
      cancelToken.removeListener(handleCancel);
    }
  }

  /// Invokes [onProgress] best-effort so callback errors never escape the
  /// stream listener as unhandled zone exceptions.
  void _notifyProgressSafely(
    DownloadProgressCallback onProgress, {
    required double progress,
    required int bytesReceived,
    required int? totalBytes,
    required String suggestedFileName,
    required String? stagingPath,
  }) {
    try {
      onProgress(
        progress: progress,
        bytesReceived: bytesReceived,
        totalBytes: totalBytes,
        suggestedFileName: suggestedFileName,
        stagingPath: stagingPath,
      );
    } on Object catch (error) {
      debugPrint('HttpAudioDownloader.onProgress callback failed: $error');
    }
  }

  /// Closes [sink] best-effort without propagating secondary close errors.
  Future<void> _closeSinkSafely(IOSink sink) async {
    try {
      await sink.close();
    } on Object {
      // Ignore close errors during abort, stall, or stream failure.
    }
  }

  /// Resolves the final redirected [Uri] from [initialUri] and [response].
  Uri _resolveEffectiveUri(Uri initialUri, HttpClientResponse response) {
    Uri current = initialUri;

    for (final RedirectInfo redirect in response.redirects) {
      current = current.resolveUri(redirect.location);
    }

    return current;
  }

  /// Aborts reading an unused [response] stream without draining the body.
  Future<void> _abortResponse(HttpClientResponse response) async {
    try {
      final StreamSubscription<List<int>> subscription = response.listen(
        (_) {},
        onError: (Object _) {},
        cancelOnError: true,
      );
      await subscription.cancel();
    } on Object {
      // Ignore abort errors on rejected or cancelled responses.
    }
  }

  /// Formats an actionable error message when a file exceeds [limitBytes].
  String _describeSizeLimitError(int limitBytes) {
    final String limitLabel = formatDownloadBytes(limitBytes);
    return 'Audio file exceeds the $limitLabel download size limit.';
  }

  /// Maps transport, stall, size-limit, and filesystem errors to actionable
  /// user copy.
  String _describeError(Object error) {
    if (error is _DownloadStalledException) {
      return 'Download stalled. Check your connection and try again.';
    }

    if (error is _DownloadSizeExceededException) {
      return _describeSizeLimitError(error.maxBytes);
    }

    if (error is TimeoutException) {
      return 'Download timed out. Check your connection and try again.';
    }

    if (error is HandshakeException || error is TlsException) {
      return 'Secure connection failed. Verify the URL and try again.';
    }

    if (error is SocketException) {
      return 'Network error while downloading. Check your connection and try again.';
    }

    if (error is FileSystemException) {
      if (_isLowStorageException(error)) {
        return 'Not enough storage space to download this audio file. Free up space and try again.';
      }

      return 'Could not write audio file to storage. Check available space and try again.';
    }

    if (error is HttpException) {
      return 'HTTP error while downloading audio: ${error.message}';
    }

    return 'Download failed unexpectedly. Tap Retry to try again.';
  }

  /// Returns `true` when [error] indicates an out-of-space (`ENOSPC`) condition.
  static bool _isLowStorageException(FileSystemException error) {
    final int? errorCode = error.osError?.errorCode;

    if (errorCode == 28) {
      return true;
    }

    final String combined =
        '${error.message} ${error.osError?.message ?? ''}'.toLowerCase();
    return combined.contains('no space') ||
        combined.contains('enospc') ||
        combined.contains('not enough space') ||
        combined.contains('disk full');
  }
}
