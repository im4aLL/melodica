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

/// Sanitizes [fileName] by replacing illegal filesystem characters (`:*?"<>|`,
/// path separators, and control characters) while preserving its extension.
///
/// Falls back to [fallback] when the sanitized base name is empty or invalid.
String sanitizeDownloadFileName(
  String fileName, {
  String fallback = 'downloaded_track.mp3',
}) {
  final String trimmed = fileName.trim();
  if (trimmed.isEmpty || trimmed == '.' || trimmed == '..') {
    return fallback;
  }

  final int dotIndex = trimmed.lastIndexOf('.');
  final bool hasExtension = dotIndex > 0 && dotIndex < trimmed.length - 1;
  final String rawBase = hasExtension ? trimmed.substring(0, dotIndex) : trimmed;
  final String rawExt = hasExtension ? trimmed.substring(dotIndex) : '';

  final String sanitizedBase = rawBase
      .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  final String sanitizedExt = rawExt
      .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F\s]'), '');

  if (sanitizedBase.isEmpty || sanitizedBase == '.' || sanitizedBase == '..') {
    return fallback;
  }

  return '$sanitizedBase$sanitizedExt';
}

/// Resolves a collision-safe filename from [desiredFileName] against
/// [existingFileNames] using case-insensitive matching.
///
/// Sanitizes illegal filesystem characters via [sanitizeDownloadFileName]
/// before checking for collisions, then appends ` (1)`, ` (2)`, etc. before
/// the file extension (for example `track.mp3` -> `track (1).mp3`) until a
/// unique name is found.
String resolveUniqueDownloadFileName(
  String desiredFileName, {
  required Iterable<String> existingFileNames,
  String fallback = 'downloaded_track.mp3',
}) {
  final String sanitized = sanitizeDownloadFileName(
    desiredFileName,
    fallback: fallback,
  );
  final Set<String> normalizedExisting = <String>{
    for (final String name in existingFileNames) name.trim().toLowerCase(),
  };

  if (!normalizedExisting.contains(sanitized.toLowerCase())) {
    return sanitized;
  }

  final int dotIndex = sanitized.lastIndexOf('.');
  final bool hasExtension = dotIndex > 0 && dotIndex < sanitized.length - 1;
  final String baseName = hasExtension
      ? sanitized.substring(0, dotIndex)
      : sanitized;
  final String extension = hasExtension ? sanitized.substring(dotIndex) : '';

  int counter = 1;
  while (true) {
    final String candidate = '$baseName ($counter)$extension';
    if (!normalizedExisting.contains(candidate.toLowerCase())) {
      return candidate;
    }
    counter += 1;
  }
}

/// Formats [duration] into `m:ss` or `h:mm:ss` for download preview surfaces.
String formatDownloadDuration(Duration duration) {
  final int totalSeconds = duration.inSeconds;
  if (totalSeconds <= 0) {
    return '0:00';
  }

  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  final String paddedSeconds = seconds.toString().padLeft(2, '0');

  if (hours > 0) {
    final String paddedMinutes = minutes.toString().padLeft(2, '0');
    return '$hours:$paddedMinutes:$paddedSeconds';
  }

  return '$minutes:$paddedSeconds';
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
