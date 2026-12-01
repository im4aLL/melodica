import 'package:flutter/foundation.dart';

import '../../core/models/download_item.dart';

/// Immutable presentation summary for the Android background download
/// notification derived from the set of currently active downloads.
@immutable
class DownloadNotificationSummary {
  /// Creates a [DownloadNotificationSummary].
  const DownloadNotificationSummary({
    required this.activeCount,
    required this.title,
    required this.detail,
    required this.progressPercent,
  });

  /// Number of active downloads represented by this notification.
  final int activeCount;

  /// Primary notification title.
  final String title;

  /// Secondary notification detail text.
  final String detail;

  /// Determinate progress percentage (`0..100`), or `null` when indeterminate.
  final int? progressPercent;

  /// Builds a [DownloadNotificationSummary] for [activeDownloads], or returns
  /// `null` when [activeDownloads] is empty.
  static DownloadNotificationSummary? fromActiveDownloads(
    List<DownloadItem> activeDownloads,
  ) {
    if (activeDownloads.isEmpty) {
      return null;
    }

    if (activeDownloads.length == 1) {
      final DownloadItem single = activeDownloads.first;
      final int? percent =
          (single.totalBytes != null && single.totalBytes! > 0)
          ? (single.progress * 100).clamp(0, 100).round()
          : null;
      final String label = single.title ?? single.suggestedFileName;
      final String detail = percent != null ? '$label - $percent%' : label;

      return DownloadNotificationSummary(
        activeCount: 1,
        title: 'Downloading audio',
        detail: detail,
        progressPercent: percent,
      );
    }

    final bool allDeterminate = activeDownloads.every(
      (DownloadItem item) => item.totalBytes != null && item.totalBytes! > 0,
    );
    final int? aggregatePercent = allDeterminate
        ? ((activeDownloads.fold<double>(
                    0.0,
                    (double sum, DownloadItem item) => sum + item.progress,
                  ) /
                  activeDownloads.length) *
              100)
              .clamp(0, 100)
              .round()
        : null;

    return DownloadNotificationSummary(
      activeCount: activeDownloads.length,
      title: 'Downloading ${activeDownloads.length} tracks',
      detail: aggregatePercent != null
          ? '$aggregatePercent% overall'
          : 'Downloading in background',
      progressPercent: aggregatePercent,
    );
  }
}
