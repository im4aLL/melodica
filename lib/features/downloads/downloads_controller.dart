import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/download_item.dart';

/// Supported direct audio file extensions from `product.md`.
const List<String> supportedAudioExtensions = <String>[
  '.mp3',
  '.m4a',
  '.flac',
  '.ogg',
  '.wav',
  '.opus',
];

/// In-memory Phase 1 controller managing direct-URL download state,
/// validation, and simulated progress transitions.
class DownloadsController extends ChangeNotifier {
  /// Creates a [DownloadsController] seeded with [initialItems] or
  /// [MockFixtures.downloads].
  DownloadsController({
    List<DownloadItem>? initialItems,
    this.simulationTickDuration = const Duration(milliseconds: 350),
  }) : _items = List<DownloadItem>.of(initialItems ?? MockFixtures.downloads);

  /// Interval between simulated progress ticks for Phase 1 mock downloads.
  final Duration simulationTickDuration;

  final List<DownloadItem> _items;
  final Map<String, Timer> _activeTimers = <String, Timer>{};
  int _nextIdCounter = 1;

  /// Unmodifiable snapshot of download items in display order.
  List<DownloadItem> get items => List<DownloadItem>.unmodifiable(_items);

  /// Validates [rawUrl] as a direct HTTP/HTTPS audio URL.
  ///
  /// Returns a human-readable validation error message, or `null` if valid.
  static String? validateAudioUrl(String rawUrl) {
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return 'Paste a direct audio URL to start downloading.';
    }

    final Uri? uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return 'Enter a valid http:// or https:// audio URL.';
    }

    final String lowerPath = uri.path.toLowerCase();
    final bool hasSupportedExtension = supportedAudioExtensions.any(
      (String ext) => lowerPath.endsWith(ext),
    );
    if (!hasSupportedExtension) {
      return 'URL must point to a direct audio file (.mp3, .m4a, .flac, .ogg, .wav, .opus).';
    }

    return null;
  }

  /// Derives a clean filename with extension from [uri].
  ///
  /// [Uri.pathSegments] already percent-decodes each segment, so no additional
  /// decoding pass is performed.
  static String deriveFileName(Uri uri) {
    final List<String> segments = uri.pathSegments
        .where((String segment) => segment.trim().isNotEmpty)
        .toList(growable: false);

    if (segments.isNotEmpty) {
      return segments.last;
    }

    return 'downloaded_track.mp3';
  }

  /// Derives a readable track title from [fileName] by stripping its extension
  /// and replacing separators with spaces.
  static String deriveTitleFromFileName(String fileName) {
    final ({String baseName, String extension}) parts = splitFileName(fileName);
    final String cleaned = parts.baseName
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (cleaned.isEmpty) {
      return 'Untitled Track';
    }

    return cleaned
        .split(' ')
        .map((String word) {
          if (word.isEmpty) {
            return word;
          }
          return '${word[0].toUpperCase()}${word.substring(1)}';
        })
        .join(' ');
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

  /// Formats [bytes] into a compact human-readable megabyte string.
  static String formatBytes(int bytes) {
    final double megabytes = bytes / (1000 * 1000);
    return '${megabytes.toStringAsFixed(1)} MB';
  }

  /// Validates [rawUrl], adds a new mock download item if valid, and starts
  /// simulated progress toward [DownloadStatus.readyToSave].
  ///
  /// Returns a validation error message if [rawUrl] is invalid, or `null` on
  /// success.
  String? submitUrl(String rawUrl) {
    final String? error = validateAudioUrl(rawUrl);
    if (error != null) {
      return error;
    }

    final Uri uri = Uri.parse(rawUrl.trim());
    final String fileName = deriveFileName(uri);
    final String derivedTitle = deriveTitleFromFileName(fileName);
    final String id = 'dl_mock_${_nextIdCounter++}';
    const int mockTotalBytes = 12400000;

    final DownloadItem item = DownloadItem(
      id: id,
      url: rawUrl.trim(),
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
    notifyListeners();
    _startSimulation(id);
    return null;
  }

  /// Cancels an active download matching [id], transitioning it to
  /// [DownloadStatus.cancelled].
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

    _items[index] = current.copyWith(status: DownloadStatus.cancelled);
    notifyListeners();
  }

  /// Retries a cancelled or failed download matching [id], restarting
  /// simulated progress toward [DownloadStatus.readyToSave].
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

    final int totalBytes = current.totalBytes ?? 12400000;
    final String fileName = current.suggestedFileName;
    final String title = current.title ?? deriveTitleFromFileName(fileName);

    _items[index] = current.copyWith(
      status: DownloadStatus.downloading,
      title: title,
      progress: 0.05,
      bytesReceived: (totalBytes * 0.05).round(),
      totalBytes: totalBytes,
      clearErrorMessage: true,
    );
    notifyListeners();
    _startSimulation(id);
  }

  /// Removes the download item matching [id] from the list.
  void dismissDownload(String id) {
    _cancelTimer(id);
    final int index = _indexById(id);
    if (index == -1) {
      return;
    }

    _items.removeAt(index);
    notifyListeners();
  }

  /// Clears all items from the download list and cancels any active timers.
  void clearAll() {
    for (final Timer timer in _activeTimers.values) {
      timer.cancel();
    }
    _activeTimers.clear();
    if (_items.isEmpty) {
      return;
    }

    _items.clear();
    notifyListeners();
  }

  /// Commits edited save-time metadata for [id] and transitions it to
  /// [DownloadStatus.saved].
  void saveReviewedMetadata({
    required String id,
    required String title,
    required String artist,
    required String album,
    required String fileName,
  }) {
    _cancelTimer(id);
    final int index = _indexById(id);
    if (index == -1) {
      return;
    }

    final DownloadItem current = _items[index];
    final int completedBytes = current.totalBytes ?? current.bytesReceived;
    final String sanitizedFileName = fileName.trim().isEmpty
        ? current.suggestedFileName
        : fileName.trim();
    final String resolvedTitle = title.trim().isEmpty
        ? deriveTitleFromFileName(sanitizedFileName)
        : title.trim();

    _items[index] = current.copyWith(
      status: DownloadStatus.saved,
      title: resolvedTitle,
      artist: artist.trim().isEmpty ? 'Unknown Artist' : artist.trim(),
      album: album.trim().isEmpty ? 'Unknown Album' : album.trim(),
      suggestedFileName: sanitizedFileName,
      progress: 1.0,
      bytesReceived: completedBytes,
      totalBytes: completedBytes,
      clearErrorMessage: true,
    );
    notifyListeners();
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

      notifyListeners();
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

  @override
  void dispose() {
    for (final Timer timer in _activeTimers.values) {
      timer.cancel();
    }
    _activeTimers.clear();
    super.dispose();
  }
}
