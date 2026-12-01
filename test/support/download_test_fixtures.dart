import 'package:melodica/core/models/download_item.dart';

/// Builds a deterministic [DownloadItem] fixture for download tests.
///
/// Defaults describe a completed `readyToSave` transfer with known byte counts
/// so tests only override the fields that matter for their scenario.
DownloadItem buildDownloadItem({
  required String id,
  DownloadStatus status = DownloadStatus.readyToSave,
  String? url,
  String suggestedFileName = 'track.mp3',
  String? stagingPath,
  String? title,
  String? artist,
  String? album,
  double progress = 1.0,
  int bytesReceived = 1000,
  int? totalBytes = 1000,
  String? errorMessage,
  DateTime? createdAt,
}) {
  return DownloadItem(
    id: id,
    url: url ?? 'https://cdn.example.org/audio/$suggestedFileName',
    status: status,
    stagingPath: stagingPath,
    suggestedFileName: suggestedFileName,
    title: title,
    artist: artist,
    album: album,
    progress: progress,
    bytesReceived: bytesReceived,
    totalBytes: totalBytes,
    errorMessage: errorMessage,
    createdAt: createdAt ?? DateTime.utc(2026, 5, 1, 12),
  );
}
