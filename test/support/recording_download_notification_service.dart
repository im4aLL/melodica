import 'package:melodica/core/platform/downloads/download_notification_service.dart';

/// Snapshot of one recorded [DownloadNotificationService.showProgress] call.
class RecordedDownloadNotification {
  /// Creates a recorded notification snapshot.
  const RecordedDownloadNotification({
    required this.activeCount,
    required this.title,
    this.detail,
    this.progressPercent,
  });

  /// Number of active downloads reported to the platform.
  final int activeCount;

  /// Notification title text.
  final String title;

  /// Optional notification detail line.
  final String? detail;

  /// Optional determinate progress percentage.
  final int? progressPercent;
}

/// Recording [DownloadNotificationService] fake capturing every call so tests
/// can assert background notification state without a platform channel.
class RecordingDownloadNotificationService
    implements DownloadNotificationService {
  /// Ordered log of every [showProgress] invocation.
  final List<RecordedDownloadNotification> shown =
      <RecordedDownloadNotification>[];

  /// Number of [cancel] invocations.
  int cancelCount = 0;

  /// Most recent recorded notification, or `null` when none was shown yet.
  RecordedDownloadNotification? get last => shown.isEmpty ? null : shown.last;

  @override
  Future<void> showProgress({
    required int activeCount,
    required String title,
    String? detail,
    int? progressPercent,
  }) async {
    shown.add(
      RecordedDownloadNotification(
        activeCount: activeCount,
        title: title,
        detail: detail,
        progressPercent: progressPercent,
      ),
    );
  }

  @override
  Future<void> cancel() async {
    cancelCount += 1;
  }
}
