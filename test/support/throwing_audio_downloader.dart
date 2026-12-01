import 'package:melodica/features/downloads/audio_downloader.dart';

/// [AudioDownloader] fake whose [download] always throws.
///
/// This exercises the download manager's own catch-all, which must map an
/// unexpected downloader throw to a failed row instead of letting an uncaught
/// async error escape.
class ThrowingAudioDownloader implements AudioDownloader {
  /// Creates a [ThrowingAudioDownloader].
  ThrowingAudioDownloader();

  final List<String> _startedIds = <String>[];

  /// Download ids in the order their transfers were attempted.
  List<String> get startedIds => List<String>.unmodifiable(_startedIds);

  @override
  Future<HttpAudioDownloadResult> download({
    required String downloadId,
    required String url,
    required AudioDownloadCancelToken cancelToken,
    required DownloadProgressCallback onProgress,
  }) async {
    _startedIds.add(downloadId);
    throw StateError('ThrowingAudioDownloader.download failed');
  }
}
