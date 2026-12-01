/// Platform boundary for displaying an ongoing OS notification while direct
/// audio downloads are active in the background.
abstract interface class DownloadNotificationService {
  /// Displays or updates the active download progress notification.
  ///
  /// When [progressPercent] is `null`, the notification renders an
  /// indeterminate progress indicator.
  Future<void> showProgress({
    required int activeCount,
    required String title,
    String? detail,
    int? progressPercent,
  });

  /// Dismisses any active download progress notification.
  Future<void> cancel();
}

/// No-op [DownloadNotificationService] used in unit tests and non-Android
/// environments.
class NoopDownloadNotificationService implements DownloadNotificationService {
  /// Creates a [NoopDownloadNotificationService].
  const NoopDownloadNotificationService();

  @override
  Future<void> showProgress({
    required int activeCount,
    required String title,
    String? detail,
    int? progressPercent,
  }) async {}

  @override
  Future<void> cancel() async {}
}
