import '../../core/models/download_item.dart';
import 'download_title_formatter.dart';

/// Transitions [current] to [DownloadStatus.cancelled], resetting transfer
/// progress, byte counters, staging path, and any prior error message.
DownloadItem applyCancelledTransition(DownloadItem current) {
  return current.copyWith(
    status: DownloadStatus.cancelled,
    progress: 0.0,
    bytesReceived: 0,
    clearTotalBytes: true,
    clearStagingPath: true,
    clearArtworkBytes: true,
    clearArtworkMimeType: true,
    clearErrorMessage: true,
  );
}

/// Transitions [current] back to [DownloadStatus.downloading] for a retry,
/// resetting transfer progress, byte counters, staging path, and any prior
/// error message.
DownloadItem applyRetriedTransition(DownloadItem current) {
  return current.copyWith(
    status: DownloadStatus.downloading,
    progress: 0.0,
    bytesReceived: 0,
    clearTotalBytes: true,
    clearStagingPath: true,
    clearArtworkBytes: true,
    clearArtworkMimeType: true,
    clearErrorMessage: true,
  );
}

/// Transitions [current] to [DownloadStatus.failed] with [errorMessage],
/// resetting transfer progress, byte counters, and staging path.
DownloadItem applyFailedTransition(
  DownloadItem current, {
  required String errorMessage,
}) {
  return current.copyWith(
    status: DownloadStatus.failed,
    progress: 0.0,
    bytesReceived: 0,
    clearTotalBytes: true,
    clearStagingPath: true,
    clearArtworkBytes: true,
    clearArtworkMimeType: true,
    errorMessage: errorMessage,
  );
}

/// Normalizes reviewed save-time metadata for [current] and transitions it to
/// [DownloadStatus.saved].
///
/// Blank [fileName] falls back to [DownloadItem.suggestedFileName], blank
/// [title] falls back to [deriveDownloadTitleFromFileName], and blank [artist]
/// or [album] default to `'Unknown Artist'` and `'Unknown Album'`.
DownloadItem applySavedMetadataTransition(
  DownloadItem current, {
  required String title,
  required String artist,
  required String album,
  required String fileName,
}) {
  final int completedBytes = current.totalBytes ?? current.bytesReceived;
  final String sanitizedFileName = fileName.trim().isEmpty
      ? current.suggestedFileName
      : fileName.trim();
  final String resolvedTitle = title.trim().isEmpty
      ? deriveDownloadTitleFromFileName(sanitizedFileName)
      : title.trim();

  return current.copyWith(
    status: DownloadStatus.saved,
    title: resolvedTitle,
    artist: artist.trim().isEmpty ? 'Unknown Artist' : artist.trim(),
    album: album.trim().isEmpty ? 'Unknown Album' : album.trim(),
    suggestedFileName: sanitizedFileName,
    progress: 1.0,
    bytesReceived: completedBytes,
    totalBytes: completedBytes,
    clearArtworkBytes: true,
    clearArtworkMimeType: true,
    clearErrorMessage: true,
  );
}
