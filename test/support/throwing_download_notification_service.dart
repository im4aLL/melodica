import 'package:melodica/core/platform/downloads/download_notification_service.dart';

/// [DownloadNotificationService] fake whose platform calls always throw.
///
/// The production contract treats notifications as best effort, so the download
/// manager must keep its queue draining and must not leak an uncaught async
/// error when a platform implementation fails this way.
class ThrowingDownloadNotificationService
    implements DownloadNotificationService {
  /// Creates a [ThrowingDownloadNotificationService].
  ThrowingDownloadNotificationService();

  /// Number of [showProgress] invocations attempted so far.
  int showProgressCount = 0;

  @override
  Future<void> showProgress({
    required int activeCount,
    required String title,
    String? detail,
    int? progressPercent,
  }) async {
    showProgressCount += 1;
    throw StateError('ThrowingDownloadNotificationService.showProgress failed');
  }

  @override
  Future<void> cancel() async {
    throw StateError('ThrowingDownloadNotificationService.cancel failed');
  }
}
