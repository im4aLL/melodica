import 'package:flutter/foundation.dart';

import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/download_item.dart';
import '../../core/models/persistence_failure.dart';
import '../../core/platform/metadata/metadata_models.dart';
import 'audio_url_validator.dart';
import 'direct_audio_download_manager.dart';
import 'download_task_backend.dart';
import 'download_title_formatter.dart';

export 'audio_url_validator.dart' show supportedAudioExtensions;

/// Controller managing direct-URL download state for the Downloads tab UI.
///
/// Use [DownloadsController.live] in production to back downloads with
/// [DirectAudioDownloadManager], SQLite persistence, and app-private staging.
/// The default constructor runs in-memory simulated transfers for isolated
/// widget testing and design previews.
class DownloadsController extends ChangeNotifier {
  /// Creates a simulated in-memory [DownloadsController] seeded with
  /// [initialItems] or [MockFixtures.downloads].
  DownloadsController({
    List<DownloadItem>? initialItems,
    Duration simulationTickDuration = const Duration(milliseconds: 350),
  }) : this._(
         backend: SimulatedDownloadTaskBackend(
           initialItems: initialItems ?? MockFixtures.downloads,
           simulationTickDuration: simulationTickDuration,
         ),
         simulationTickDuration: simulationTickDuration,
       );

  /// Creates a live [DownloadsController] backed by [downloadManager].
  DownloadsController.live({
    required DirectAudioDownloadManager downloadManager,
  }) : this._(
         backend: LiveDownloadTaskBackend(downloadManager: downloadManager),
         simulationTickDuration: Duration.zero,
       );

  /// Creates a [DownloadsController] wired to [backend].
  DownloadsController._({
    required this._backend,
    required this.simulationTickDuration,
  }) {
    _backend.attachListener(_handleBackendChanged);
  }

  /// Interval between simulated progress ticks for mock downloads.
  final Duration simulationTickDuration;

  final DownloadTaskBackend _backend;
  bool _isDisposed = false;

  /// Whether this controller is backed by a live [DirectAudioDownloadManager].
  bool get isLive => _backend.isLive;

  /// Whether initial download history has finished loading.
  bool get hasInitialized => _backend.hasInitialized;

  /// Most recent error encountered while loading saved downloads, if any.
  Object? get initializationError => _backend.initializationError;

  /// Stream of recoverable SQLite or staging persistence failures in live mode.
  Stream<PersistenceFailure> get failureStream => _backend.failureStream;

  /// Unmodifiable snapshot of download items in display order.
  List<DownloadItem> get items => _backend.items;

  /// Hydrates persisted download history when backed by a live manager.
  ///
  /// Errors are captured in [initializationError] rather than thrown so
  /// fire-and-forget UI callers can render a retryable state safely.
  Future<void> initialize() => _backend.initialize();

  /// Reconciles the OS download notification with the current set of active
  /// downloads.
  Future<void> syncNotification() => _backend.syncNotification();

  /// Validates [rawUrl] as a direct HTTP/HTTPS audio URL.
  ///
  /// When [requireAudioExtension] is `true`, the URL path must end with one of
  /// [supportedAudioExtensions]. Returns a human-readable validation error
  /// message, or `null` if valid.
  static String? validateAudioUrl(
    String rawUrl, {
    bool requireAudioExtension = true,
  }) {
    return AudioUrlValidator.validateUrl(
      rawUrl,
      requireAudioExtension: requireAudioExtension,
    );
  }

  /// Parses and validates one or more newline-separated direct audio URLs.
  static BatchUrlValidationResult validateAudioUrlBatch(
    String rawInput, {
    bool requireAudioExtension = true,
  }) {
    return AudioUrlValidator.validateUrlBatch(
      rawInput,
      requireAudioExtension: requireAudioExtension,
    );
  }

  /// Derives a clean filename with extension from [uri].
  ///
  /// [Uri.pathSegments] already percent-decodes each segment, so no additional
  /// decoding pass is performed.
  static String deriveFileName(Uri uri) => deriveDownloadFileName(uri);

  /// Derives a readable track title from [fileName] by stripping its extension
  /// and replacing separators with spaces.
  static String deriveTitleFromFileName(String fileName) {
    return deriveDownloadTitleFromFileName(fileName);
  }

  /// Splits [fileName] into its base name and trailing audio extension
  /// (including the leading dot, e.g. `.mp3`).
  static ({String baseName, String extension}) splitFileName(
    String fileName,
  ) {
    final int dotIndex = fileName.lastIndexOf('.');

    if (dotIndex <= 0 || dotIndex == fileName.length - 1) {
      return (baseName: fileName, extension: '');
    }

    return (
      baseName: fileName.substring(0, dotIndex),
      extension: fileName.substring(dotIndex),
    );
  }

  /// Formats [bytes] into a compact human-readable size string.
  static String formatBytes(int bytes) => formatDownloadBytes(bytes);

  /// Validates [rawUrl] and starts a direct download (live or simulated).
  ///
  /// Returns an inline validation error message if [rawUrl] is invalid, or
  /// `null` when the download has been accepted.
  String? submitUrl(String rawUrl) {
    final String? error = validateAudioUrl(
      rawUrl,
      requireAudioExtension: _backend.requiresAudioExtensionOnSubmit,
    );

    if (error != null) {
      return error;
    }

    _backend.submitUrl(rawUrl.trim());
    return null;
  }

  /// Parses newline-separated URLs in [rawInput], validates every non-empty
  /// line (all-or-nothing), and enqueues each unique URL on success.
  ///
  /// Returns an inline validation error message if [rawInput] is empty or any
  /// line is invalid, or `null` when all URLs have been accepted.
  String? submitUrls(String rawInput) {
    final BatchUrlValidationResult result = validateAudioUrlBatch(
      rawInput,
      requireAudioExtension: _backend.requiresAudioExtensionOnSubmit,
    );

    if (!result.isValid) {
      return result.errorMessage;
    }

    for (final String url in result.urls) {
      _backend.submitUrl(url);
    }
    return null;
  }

  /// Cancels an active download matching [id], transitioning it to
  /// [DownloadStatus.cancelled].
  void cancelDownload(String id) => _backend.cancelDownload(id);

  /// Retries a cancelled or failed download matching [id].
  void retryDownload(String id) => _backend.retryDownload(id);

  /// Removes the download item matching [id] from the list and cleans up any
  /// staged file in live mode.
  void dismissDownload(String id) => _backend.dismissDownload(id);

  /// Clears all items from the download list and cancels any active transfers.
  void clearAll() => _backend.clearAll();

  /// Reads embedded audio metadata from [stagingPath] when backed by a live
  /// [MetadataService], or returns `null` otherwise.
  Future<ExtractedAudioMetadata?> readStagingMetadata(String? stagingPath) {
    return _backend.readStagingMetadata(stagingPath);
  }

  /// Commits edited save-time metadata for [id] and transitions it to
  /// [DownloadStatus.saved], returning `null` on success or an error message
  /// if committing failed.
  Future<String?> saveReviewedMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
    required String fileName,
    Uint8List? artworkBytes,
  }) {
    return _backend.saveReviewedMetadata(
      id: id,
      title: title,
      artist: artist,
      album: album,
      fileName: fileName,
      artworkBytes: artworkBytes,
    );
  }

  /// Forwards backend state changes to [ChangeNotifier] listeners while active.
  void _handleBackendChanged() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _backend.dispose();
    super.dispose();
  }
}
