import 'package:flutter/foundation.dart';

import '../../core/models/download_item.dart';
import '../../core/platform/downloads/download_notification_service.dart';
import 'download_notification_summary.dart';

/// Coordinates throttled background progress notifications for active audio
/// downloads and isolates best-effort notification errors from queue execution.
class DownloadNotificationCoordinator {
  /// Creates a [DownloadNotificationCoordinator].
  DownloadNotificationCoordinator({
    required this._notificationService,
    required this.throttleInterval,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// Minimum interval between progress-only notification updates.
  final Duration throttleInterval;

  final DownloadNotificationService _notificationService;
  final DateTime Function() _clock;

  DateTime? _lastSyncAt;
  int _lastNotifiedActiveCount = 0;
  int? _lastNotifiedProgressPercent;

  /// Updates or cancels the OS download notification to match active items in
  /// [items].
  ///
  /// Progress-only updates are throttled to [throttleInterval], while state
  /// changes, active-count changes, indeterminate-to-determinate transitions,
  /// and [force] calls sync immediately.
  Future<void> sync(
    Iterable<DownloadItem> items, {
    bool force = false,
  }) async {
    final List<DownloadItem> active = items
        .where((DownloadItem item) => item.status == DownloadStatus.downloading)
        .toList(growable: false);
    final DownloadNotificationSummary? summary =
        DownloadNotificationSummary.fromActiveDownloads(active);

    if (summary == null) {
      await cancel();
      return;
    }

    final DateTime now = _clock();
    final bool becameDeterminate =
        summary.progressPercent != null && _lastNotifiedProgressPercent == null;

    if (!force &&
        !becameDeterminate &&
        summary.activeCount == _lastNotifiedActiveCount &&
        _lastSyncAt != null &&
        now.difference(_lastSyncAt!) < throttleInterval) {
      return;
    }

    _lastNotifiedActiveCount = summary.activeCount;
    _lastNotifiedProgressPercent = summary.progressPercent;
    _lastSyncAt = now;

    try {
      await _notificationService.showProgress(
        activeCount: summary.activeCount,
        title: summary.title,
        detail: summary.detail,
        progressPercent: summary.progressPercent,
      );
    } on Object catch (error) {
      debugPrint('DownloadNotificationCoordinator.sync failed: $error');
    }
  }

  /// Dismisses any active download notification and resets throttle tracking.
  Future<void> cancel() async {
    _lastNotifiedActiveCount = 0;
    _lastNotifiedProgressPercent = null;
    _lastSyncAt = _clock();

    try {
      await _notificationService.cancel();
    } on Object catch (error) {
      debugPrint('DownloadNotificationCoordinator.cancel failed: $error');
    }
  }
}
