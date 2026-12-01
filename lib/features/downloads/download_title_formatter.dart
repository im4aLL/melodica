/// Derives a clean filename with extension from [uri]'s non-empty path
/// segments.
///
/// [Uri.pathSegments] already percent-decodes each segment, so no additional
/// decoding pass is performed.
String deriveDownloadFileName(Uri uri) {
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
String deriveDownloadTitleFromFileName(String fileName) {
  final int dotIndex = fileName.lastIndexOf('.');
  final String baseName = (dotIndex > 0 && dotIndex < fileName.length - 1)
      ? fileName.substring(0, dotIndex)
      : fileName;
  final String cleaned = baseName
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

/// Formats [bytes] into a compact human-readable size string for download UI
/// surfaces.
String formatDownloadBytes(int bytes) {
  if (bytes <= 0) {
    return '0.0 MB';
  }

  if (bytes < 1000) {
    return '$bytes B';
  }

  if (bytes < 1000 * 1000) {
    return '${(bytes / 1000).round()} KB';
  }

  final double megabytes = bytes / (1000 * 1000);
  return '${megabytes.toStringAsFixed(1)} MB';
}
