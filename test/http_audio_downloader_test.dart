import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodica/features/downloads/http_audio_downloader.dart';
import 'package:path/path.dart' as p;

import 'support/downloads_test_support.dart';

/// Snapshot of one [DownloadProgressCallback] invocation.
class _ProgressRecord {
  const _ProgressRecord({
    required this.progress,
    required this.bytesReceived,
    required this.totalBytes,
    required this.suggestedFileName,
    required this.stagingPath,
  });

  final double progress;
  final int bytesReceived;
  final int? totalBytes;
  final String suggestedFileName;
  final String? stagingPath;
}

/// Builds deterministic pseudo-audio bytes of [length].
List<int> _audioBytes([int length = 48 * 1024]) {
  return List<int>.generate(length, (int index) => index % 251);
}

/// Runs one download while recording every progress callback.
Future<HttpAudioDownloadResult> _runDownload(
  HttpAudioDownloader downloader, {
  required String url,
  String downloadId = 'dl_audio',
  AudioDownloadCancelToken? cancelToken,
  List<_ProgressRecord>? progressLog,
  void Function(_ProgressRecord record)? onRecord,
}) {
  return downloader.download(
    downloadId: downloadId,
    url: url,
    cancelToken: cancelToken ?? AudioDownloadCancelToken(),
    onProgress:
        ({
          required double progress,
          required int bytesReceived,
          required int? totalBytes,
          required String suggestedFileName,
          required String? stagingPath,
        }) {
          final _ProgressRecord record = _ProgressRecord(
            progress: progress,
            bytesReceived: bytesReceived,
            totalBytes: totalBytes,
            suggestedFileName: suggestedFileName,
            stagingPath: stagingPath,
          );
          progressLog?.add(record);
          onRecord?.call(record);
        },
  );
}

/// Writes [body] as an HTTP response, optionally without `Content-Length`.
Future<void> _writeBody(
  HttpRequest request,
  List<int> body, {
  String? contentType,
  String? contentDisposition,
  bool withContentLength = true,
}) async {
  final HttpResponse response = request.response;

  if (contentType != null) {
    response.headers.contentType = ContentType.parse(contentType);
  }

  if (contentDisposition != null) {
    response.headers.set('content-disposition', contentDisposition);
  }

  if (withContentLength) {
    response.contentLength = body.length;
  }

  const int chunkSize = 16 * 1024;

  for (int offset = 0; offset < body.length; offset += chunkSize) {
    response.add(body.sublist(offset, min(offset + chunkSize, body.length)));
    await response.flush();
  }

  await response.close();
}

/// Responds with a redirect to [location].
Future<void> _redirect(HttpRequest request, String location) async {
  request.response.statusCode = HttpStatus.found;
  request.response.headers.set(HttpHeaders.locationHeader, location);
  await request.response.close();
}

void main() {
  late Directory stagingDirectory;
  late HttpAudioDownloader downloader;
  late HttpServer server;
  late String origin;

  setUp(() async {
    stagingDirectory = await Directory.systemTemp.createTemp(
      'melodica_http_download_',
    );
    downloader = HttpAudioDownloader(
      stagingStore: createStagingStore(stagingDirectory),
      progressThrottleInterval: Duration.zero,
      connectionTimeout: const Duration(seconds: 10),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    origin = 'http://${server.address.host}:${server.port}';
  });

  tearDown(() async {
    await server.close(force: true);

    if (stagingDirectory.existsSync()) {
      await stagingDirectory.delete(recursive: true);
    }
  });

  /// Routes requests to [handlers] keyed by path, ignoring client aborts.
  void serve(Map<String, Future<void> Function(HttpRequest)> handlers) {
    server.listen((HttpRequest request) async {
      final Future<void> Function(HttpRequest)? handler =
          handlers[request.uri.path];

      try {
        if (handler == null) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }

        await handler(request);
      } on Object {
        // The downloader aborts sockets mid-response during cancel tests.
      }
    });
  }

  group('successful downloads', () {
    test('streams a direct audio file to staging with live progress', () async {
      final List<int> body = _audioBytes();
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/Ghost%20Notes.mp3': (HttpRequest request) => _writeBody(
          request,
          body,
          contentType: 'audio/mpeg',
        ),
      });

      final List<_ProgressRecord> progress = <_ProgressRecord>[];
      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: '$origin/audio/Ghost%20Notes.mp3',
        downloadId: 'dl_audio',
        progressLog: progress,
      );

      expect(result.isCompleted, isTrue);
      expect(result.isCancelled, isFalse);
      expect(result.errorMessage, isNull);
      expect(result.suggestedFileName, 'Ghost Notes.mp3');
      expect(result.bytesReceived, body.length);
      expect(result.totalBytes, body.length);
      expect(result.stagingPath, isNotNull);
      expect(p.dirname(result.stagingPath!), stagingDirectory.path);
      expect(p.basename(result.stagingPath!), 'dl_audio.mp3');
      expect(await File(result.stagingPath!).readAsBytes(), body);

      expect(progress, isNotEmpty);
      expect(progress.first.progress, 0.0);
      expect(progress.first.bytesReceived, 0);
      expect(progress.first.totalBytes, body.length);
      expect(progress.first.stagingPath, result.stagingPath);
      expect(progress.last.progress, 1.0);
      expect(progress.last.bytesReceived, body.length);
      expect(
        progress.length,
        greaterThanOrEqualTo(2),
        reason: 'Loopback reads may coalesce chunks, so only the initial 0.0 '
            'callback plus at least one streaming callback are guaranteed.',
      );

      for (int index = 1; index < progress.length; index++) {
        expect(
          progress[index].bytesReceived,
          greaterThanOrEqualTo(progress[index - 1].bytesReceived),
        );
        expect(progress[index].progress, inInclusiveRange(0.0, 1.0));
      }
    });

    test('follows relative and absolute redirects to the final file', () async {
      final List<int> body = _audioBytes(8192);
      serve(<String, Future<void> Function(HttpRequest)>{
        '/start.mp3': (HttpRequest request) => _redirect(request, '/hop/'),
        '/hop/': (HttpRequest request) =>
            _redirect(request, '$origin/final/harbor_lights.m4a'),
        '/final/harbor_lights.m4a': (HttpRequest request) =>
            _writeBody(request, body, contentType: 'audio/mp4'),
      });

      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: '$origin/start.mp3',
        downloadId: 'dl_redirect',
      );

      expect(result.isCompleted, isTrue);
      expect(result.suggestedFileName, 'harbor_lights.m4a');
      expect(result.bytesReceived, body.length);
      expect(result.stagingPath, endsWith('.m4a'));
      expect(await File(result.stagingPath!).readAsBytes(), body);
    });

    test('completes chunked responses without Content-Length', () async {
      final List<int> body = _audioBytes(20 * 1024);
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/chunked.opus': (HttpRequest request) => _writeBody(
          request,
          body,
          contentType: 'audio/opus',
          withContentLength: false,
        ),
      });

      final List<_ProgressRecord> progress = <_ProgressRecord>[];
      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: '$origin/audio/chunked.opus',
        downloadId: 'dl_chunked',
        progressLog: progress,
      );

      expect(result.isCompleted, isTrue);
      expect(result.bytesReceived, body.length);
      expect(result.totalBytes, body.length);
      expect(progress.every((_ProgressRecord r) => r.totalBytes == null), isTrue);
      expect(await File(result.stagingPath!).length(), body.length);
    });

    test('honors Content-Disposition filenames including filename*', () async {
      final List<int> body = _audioBytes(4096);
      serve(<String, Future<void> Function(HttpRequest)>{
        '/dl/quoted': (HttpRequest request) => _writeBody(
          request,
          body,
          contentType: 'audio/flac',
          contentDisposition: 'attachment; filename="Northern Lights Mix.flac"',
        ),
        '/dl/encoded': (HttpRequest request) => _writeBody(
          request,
          body,
          contentType: 'audio/ogg',
          contentDisposition:
              "attachment; filename*=UTF-8''Harbor%20Bells%20%28Live%29.ogg",
        ),
      });

      final HttpAudioDownloadResult quoted = await _runDownload(
        downloader,
        url: '$origin/dl/quoted',
        downloadId: 'dl_quoted',
      );

      expect(quoted.isCompleted, isTrue);
      expect(quoted.suggestedFileName, 'Northern Lights Mix.flac');
      expect(quoted.stagingPath, endsWith('.flac'));

      final HttpAudioDownloadResult encoded = await _runDownload(
        downloader,
        url: '$origin/dl/encoded',
        downloadId: 'dl_encoded',
      );

      expect(encoded.isCompleted, isTrue);
      expect(encoded.suggestedFileName, 'Harbor Bells (Live).ogg');
      expect(encoded.stagingPath, endsWith('.ogg'));
    });
  });

  group('progress callback failures', () {
    test('completes the transfer when onProgress throws on the 0% callback', () async {
      final List<int> body = _audioBytes(32 * 1024);
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/guarded_progress.mp3': (HttpRequest request) => _writeBody(
          request,
          body,
          contentType: 'audio/mpeg',
        ),
      });

      final List<_ProgressRecord> progress = <_ProgressRecord>[];
      final List<Object> uncaughtZoneErrors = <Object>[];
      final Completer<HttpAudioDownloadResult> completion =
          Completer<HttpAudioDownloadResult>();

      unawaited(
        runZonedGuarded(
          () async {
            try {
              completion.complete(
                await _runDownload(
                  downloader,
                  url: '$origin/audio/guarded_progress.mp3',
                  downloadId: 'dl_guarded_progress',
                  progressLog: progress,
                  onRecord: (_ProgressRecord record) {
                    if (record.bytesReceived == 0) {
                      throw StateError(
                        'onProgress rejected the initial 0% callback',
                      );
                    }

                    throw StateError(
                      'onProgress rejected the mid-stream callback at '
                      '${record.bytesReceived} bytes',
                    );
                  },
                ),
              );
            } on Object catch (error, stackTrace) {
              completion.completeError(error, stackTrace);
            }
          },
          (Object error, StackTrace stackTrace) {
            uncaughtZoneErrors.add(error);
          },
        ),
      );

      final HttpAudioDownloadResult result = await completion.future;
      await pumpEventQueue();

      expect(result.isCompleted, isTrue);
      expect(result.isCancelled, isFalse);
      expect(result.errorMessage, isNull);
      expect(result.bytesReceived, body.length);
      expect(result.totalBytes, body.length);
      expect(
        await File(result.stagingPath!).readAsBytes(),
        body,
        reason: 'a throwing callback must not truncate the staged file',
      );
      expect(
        progress.first.bytesReceived,
        0,
        reason: 'the initial 0% callback must still be attempted',
      );
      expect(
        progress.any((_ProgressRecord record) => record.bytesReceived > 0),
        isTrue,
        reason: 'a mid-stream callback must be attempted so the throw crosses '
            'the stream-listener progress path',
      );
      expect(progress.last.progress, 1.0);
      expect(
        uncaughtZoneErrors,
        isEmpty,
        reason: 'the guarded helper must swallow callback throws',
      );
    });
  });

  group('rejected responses', () {
    test('rejects HTML pages without leaving a staging file', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/watch': (HttpRequest request) => _writeBody(
          request,
          '<html><body>Login required</body></html>'.codeUnits,
          contentType: 'text/html; charset=utf-8',
        ),
      });

      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: '$origin/watch',
        downloadId: 'dl_html',
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(
        result.errorMessage,
        startsWith('URL returned text/html instead of a direct audio file.'),
      );
      expect(result.stagingPath, isNull);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('rejects JSON and image payloads', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/api/track': (HttpRequest request) => _writeBody(
          request,
          '{"error":"login required"}'.codeUnits,
          contentType: 'application/json',
        ),
        '/image/cover.png': (HttpRequest request) =>
            _writeBody(request, _audioBytes(2048), contentType: 'image/png'),
      });

      final HttpAudioDownloadResult json = await _runDownload(
        downloader,
        url: '$origin/api/track',
        downloadId: 'dl_json',
      );

      expect(json.isCompleted, isFalse);
      expect(
        json.errorMessage,
        startsWith('URL returned application/json instead of a direct audio file.'),
      );

      final HttpAudioDownloadResult image = await _runDownload(
        downloader,
        url: '$origin/image/cover.png',
        downloadId: 'dl_image',
      );

      expect(image.isCompleted, isFalse);
      expect(
        image.errorMessage,
        startsWith('URL returned image/png instead of a direct audio file.'),
      );
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('fails with actionable copy for HTTP 404 and 403 responses', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/missing.mp3': (HttpRequest request) async {
          request.response.statusCode = HttpStatus.notFound;
          await _writeBody(request, <int>[], contentType: 'text/plain');
        },
        '/audio/private.mp3': (HttpRequest request) async {
          request.response.statusCode = HttpStatus.forbidden;
          await _writeBody(request, <int>[], contentType: 'text/html');
        },
      });

      final HttpAudioDownloadResult missing = await _runDownload(
        downloader,
        url: '$origin/audio/missing.mp3',
        downloadId: 'dl_404',
      );

      expect(missing.isCompleted, isFalse);
      expect(
        missing.errorMessage,
        'Audio file not found (HTTP 404). Check the URL and try again.',
      );

      final HttpAudioDownloadResult forbidden = await _runDownload(
        downloader,
        url: '$origin/audio/private.mp3',
        downloadId: 'dl_403',
      );

      expect(forbidden.isCompleted, isFalse);
      expect(
        forbidden.errorMessage,
        startsWith('Access denied (HTTP 403). Login-protected pages'),
      );
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('fails an empty audio response', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/empty.mp3': (HttpRequest request) =>
            _writeBody(request, <int>[], contentType: 'audio/mpeg'),
      });

      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: '$origin/audio/empty.mp3',
        downloadId: 'dl_empty',
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(result.errorMessage, 'Downloaded audio file was empty.');
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('fails when the connection drops mid-stream', () async {
      final ServerSocket rawServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(rawServer.close);

      rawServer.listen((Socket socket) {
        socket.listen(
          (List<int> _) {},
          onDone: socket.destroy,
          onError: (Object _) => socket.destroy(),
        );
        socket.write(
          'HTTP/1.1 200 OK\r\n'
          'Content-Type: audio/mpeg\r\n'
          'Content-Length: 65536\r\n'
          'Connection: close\r\n'
          '\r\n',
        );
        socket.add(List<int>.filled(512, 7));
        unawaited(socket.flush().then((_) => socket.destroy()));
      });

      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: 'http://127.0.0.1:${rawServer.port}/audio/broken.mp3',
        downloadId: 'dl_broken',
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(result.errorMessage, isNotNull);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('rejects a playlist response that only claims to be audio', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/stream/playlist': (HttpRequest request) => _writeBody(
          request,
          '#EXTM3U\n#EXTINF:3,\nhttps://cdn.example.org/stream/1.mp3\n'.codeUnits,
          contentType: 'audio/mpegurl',
        ),
      });

      final HttpAudioDownloadResult result = await _runDownload(
        downloader,
        url: '$origin/stream/playlist',
        downloadId: 'dl_playlist',
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(
        result.errorMessage,
        startsWith(
          'URL returned audio/mpegurl instead of a direct audio file.',
        ),
      );
      expect(result.stagingPath, isNull);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });
  });

  group('stall detection', () {
    /// Builds a downloader with a short stall watchdog for watchdog tests.
    HttpAudioDownloader stallWatchedDownloader() {
      return HttpAudioDownloader(
        stagingStore: createStagingStore(stagingDirectory),
        progressThrottleInterval: Duration.zero,
        stallTimeout: const Duration(milliseconds: 200),
      );
    }

    test('fails a transfer that goes silent after the headers', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/goes_silent.mp3': (HttpRequest request) async {
          final HttpResponse response = request.response;
          response.headers.contentType = ContentType('audio', 'mpeg');
          response.contentLength = 64 * 1024;
          response.add(List<int>.filled(1024, 7));
          await response.flush();
          // Stay silent forever; the test server is force-closed in tearDown.
          await Completer<void>().future;
        },
      });

      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      final HttpAudioDownloadResult result = await _runDownload(
        stallWatchedDownloader(),
        url: '$origin/audio/goes_silent.mp3',
        downloadId: 'dl_stalled',
        cancelToken: token,
      ).timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException(
          'stall watchdog must complete the transfer',
        ),
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(
        result.errorMessage,
        'Download stalled. Check your connection and try again.',
      );
      expect(result.stagingPath, isNull);
      expect(token.isCancelled, isFalse);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('fails a transfer that never receives response headers', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/stream/never_responds': (HttpRequest request) async {
          // Accept the request but never send headers or a body.
          await Completer<void>().future;
        },
      });

      final HttpAudioDownloadResult result = await _runDownload(
        stallWatchedDownloader(),
        url: '$origin/stream/never_responds',
        downloadId: 'dl_no_headers',
      ).timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException(
          'stall watchdog must complete the transfer',
        ),
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(
        result.errorMessage,
        'Download stalled. Check your connection and try again.',
      );
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });
  });

  group('download size cap', () {
    const int sizeCap = 2 * 1024 * 1024;

    /// Builds a downloader capped at [sizeCap] for size-limit tests.
    HttpAudioDownloader cappedDownloader() {
      return HttpAudioDownloader(
        stagingStore: createStagingStore(stagingDirectory),
        progressThrottleInterval: Duration.zero,
        maxDownloadBytes: sizeCap,
      );
    }

    test('rejects a declared Content-Length above the cap before staging', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/declared_huge.mp3': (HttpRequest request) => _writeBody(
          request,
          _audioBytes(sizeCap + 8192),
          contentType: 'audio/mpeg',
        ),
      });

      final HttpAudioDownloadResult result = await _runDownload(
        cappedDownloader(),
        url: '$origin/audio/declared_huge.mp3',
        downloadId: 'dl_declared_huge',
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(
        result.errorMessage,
        'Audio file exceeds the 2.1 MB download size limit.',
      );
      expect(result.stagingPath, isNull);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('aborts a chunked body that overruns the cap and deletes it', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/streamed_huge': (HttpRequest request) => _writeBody(
          request,
          _audioBytes(sizeCap + 64 * 1024),
          contentType: 'audio/mpeg',
          withContentLength: false,
        ),
      });

      final HttpAudioDownloadResult result = await _runDownload(
        cappedDownloader(),
        url: '$origin/audio/streamed_huge',
        downloadId: 'dl_streamed_huge',
      );

      expect(result.isCompleted, isFalse);
      expect(result.isCancelled, isFalse);
      expect(
        result.errorMessage,
        'Audio file exceeds the 2.1 MB download size limit.',
      );
      expect(result.stagingPath, isNull);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });
  });

  group('constructor contracts', () {
    test('rejects zero and negative stall timeouts', () {
      for (final Duration stallTimeout in <Duration>[
        Duration.zero,
        const Duration(milliseconds: -1),
      ]) {
        expect(
          () => HttpAudioDownloader(
            stagingStore: createStagingStore(stagingDirectory),
            stallTimeout: stallTimeout,
          ),
          throwsArgumentError,
          reason: '$stallTimeout',
        );
      }
    });

    test('rejects non-positive download size caps', () {
      for (final int maxDownloadBytes in <int>[0, -1]) {
        expect(
          () => HttpAudioDownloader(
            stagingStore: createStagingStore(stagingDirectory),
            maxDownloadBytes: maxDownloadBytes,
          ),
          throwsArgumentError,
          reason: '$maxDownloadBytes',
        );
      }
    });
  });

  group('cancellation', () {
    test('aborts an in-flight transfer and deletes the partial file', () async {
      serve(<String, Future<void> Function(HttpRequest)>{
        '/audio/long_stream.mp3': (HttpRequest request) async {
          final HttpResponse response = request.response;
          response.headers.contentType = ContentType('audio', 'mpeg');
          response.contentLength = 4 * 1024 * 1024;
          final List<int> chunk = List<int>.filled(16 * 1024, 9);

          try {
            for (int index = 0; index < 64; index++) {
              response.add(chunk);
              await response.flush();
              await Future<void>.delayed(const Duration(milliseconds: 2));
            }

            await response.close();
          } on Object {
            // Expected once the client aborts the request.
          }
        },
      });

      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      final Completer<void> firstBytes = Completer<void>();
      final List<_ProgressRecord> progress = <_ProgressRecord>[];

      final Future<HttpAudioDownloadResult> pending = _runDownload(
        downloader,
        url: '$origin/audio/long_stream.mp3',
        downloadId: 'dl_cancel',
        cancelToken: token,
        progressLog: progress,
        onRecord: (_ProgressRecord record) {
          if (record.bytesReceived > 0 && !firstBytes.isCompleted) {
            firstBytes.complete();
          }
        },
      );

      await firstBytes.future;
      expect(token.isCancelled, isFalse);
      await waitUntil(
        () => stagingFilesIn(stagingDirectory).isNotEmpty,
        reason: 'the partial staging file to appear on disk',
      );

      token.cancel();
      final HttpAudioDownloadResult result = await pending;

      expect(result.isCancelled, isTrue);
      expect(result.isCompleted, isFalse);
      expect(result.stagingPath, isNull);
      expect(result.errorMessage, isNull);
      expect(progress.any((_ProgressRecord r) => r.bytesReceived > 0), isTrue);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });

    test('cancelling before the request starts writes no network or files', () async {
      int clientFactoryCalls = 0;
      final HttpAudioDownloader countingDownloader = HttpAudioDownloader(
        stagingStore: createStagingStore(stagingDirectory),
        httpClientFactory: () {
          clientFactoryCalls += 1;
          return HttpClient();
        },
      );
      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      token.cancel();
      final List<_ProgressRecord> progress = <_ProgressRecord>[];

      final HttpAudioDownloadResult result = await _runDownload(
        countingDownloader,
        url: 'http://127.0.0.1:1/audio/song.mp3',
        downloadId: 'dl_precancelled',
        cancelToken: token,
        progressLog: progress,
      );

      expect(result.isCancelled, isTrue);
      expect(result.isCompleted, isFalse);
      expect(clientFactoryCalls, 0);
      expect(progress, isEmpty);
      expect(stagingFilesIn(stagingDirectory), isEmpty);
    });
  });

  group('AudioDownloadCancelToken', () {
    test('reports cancellation and notifies each listener exactly once', () {
      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      int firstCalls = 0;
      int secondCalls = 0;
      token.addListener(() => firstCalls += 1);
      token.addListener(() => secondCalls += 1);

      expect(token.isCancelled, isFalse);

      token.cancel();
      expect(token.isCancelled, isTrue);
      expect(firstCalls, 1);
      expect(secondCalls, 1);

      token.cancel();
      expect(firstCalls, 1);
      expect(secondCalls, 1);
    });

    test('invokes listeners added after cancellation immediately', () {
      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      token.cancel();

      int calls = 0;
      token.addListener(() => calls += 1);

      expect(calls, 1);
    });

    test('removes listeners without invoking them', () {
      final AudioDownloadCancelToken token = AudioDownloadCancelToken();
      int removedCalls = 0;
      int keptCalls = 0;

      void removedListener() => removedCalls += 1;

      token.addListener(removedListener);
      token.addListener(() => keptCalls += 1);
      token.removeListener(removedListener);

      token.cancel();

      expect(removedCalls, 0);
      expect(keptCalls, 1);
    });
  });
}
