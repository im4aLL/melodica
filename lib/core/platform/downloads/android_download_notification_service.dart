import 'package:flutter/services.dart';

import 'download_notification_service.dart';

/// Android MethodChannel implementation of [DownloadNotificationService] backed
/// by `DownloadNotificationHandler.kt`.
class AndroidDownloadNotificationService
    implements DownloadNotificationService {
  /// Creates an [AndroidDownloadNotificationService].
  ///
  /// An optional [channel] may be injected for unit tests.
  AndroidDownloadNotificationService({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  /// Canonical MethodChannel name shared with `DownloadNotificationHandler.kt`.
  static const String channelName = 'com.melodica.app/download_notifications';

  final MethodChannel _channel;

  @override
  Future<void> showProgress({
    required int activeCount,
    required String title,
    String? detail,
    int? progressPercent,
  }) async {
    if (activeCount <= 0) {
      await cancel();
      return;
    }

    try {
      await _channel.invokeMethod<void>(
        'showProgress',
        <String, Object?>{
          'activeCount': activeCount,
          'title': title,
          'detail': detail,
          'progressPercent': progressPercent?.clamp(0, 100),
        },
      );
    } on PlatformException {
      // Notifications are best-effort and must never fail an active download.
    } on MissingPluginException {
      // Non-Android or headless test environment without plugin registration.
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on PlatformException {
      // Ignore best-effort notification dismissal errors.
    } on MissingPluginException {
      // Non-Android or headless test environment without plugin registration.
    }
  }
}
