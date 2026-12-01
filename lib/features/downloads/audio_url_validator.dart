import 'package:flutter/foundation.dart';

/// Supported direct audio file extensions from `product.md`.
const List<String> supportedAudioExtensions = <String>[
  '.mp3',
  '.m4a',
  '.flac',
  '.ogg',
  '.wav',
  '.opus',
];

/// Result of inspecting HTTP response headers for a direct audio download.
@immutable
class AudioResponseInspection {
  /// Creates an accepted [AudioResponseInspection] with [suggestedFileName],
  /// [extension], and optional normalized [mimeType].
  const AudioResponseInspection.accepted({
    required this.suggestedFileName,
    required this.extension,
    this.mimeType,
  }) : isAccepted = true,
       errorMessage = null;

  /// Creates a rejected [AudioResponseInspection] with an actionable
  /// [errorMessage] and optional normalized [mimeType].
  const AudioResponseInspection.rejected({
    required this.errorMessage,
    this.mimeType,
  }) : isAccepted = false,
       suggestedFileName = null,
       extension = null;

  /// Whether the HTTP response represents a supported direct audio file.
  final bool isAccepted;

  /// Actionable user-facing error message when [isAccepted] is `false`.
  final String? errorMessage;

  /// Sanitized filename with audio extension when [isAccepted] is `true`.
  final String? suggestedFileName;

  /// Resolved lowercase audio extension (including leading dot) when accepted.
  final String? extension;

  /// Normalized lowercase MIME type parsed from `Content-Type`, if present.
  final String? mimeType;
}

/// Result of parsing and validating one or more newline-separated audio URLs.
@immutable
class BatchUrlValidationResult {
  /// Creates a valid [BatchUrlValidationResult] with deduplicated [urls].
  const BatchUrlValidationResult.valid(this.urls) : errorMessage = null;

  /// Creates an invalid [BatchUrlValidationResult] with an actionable
  /// [errorMessage].
  const BatchUrlValidationResult.invalid(this.errorMessage)
    : urls = const <String>[];

  /// Validated, trimmed, deduplicated URLs in input order.
  final List<String> urls;

  /// Inline validation error message when any URL is invalid or input is empty.
  final String? errorMessage;

  /// Whether all non-empty lines were valid audio URLs.
  bool get isValid => errorMessage == null && urls.isNotEmpty;
}

/// Validates direct HTTP/HTTPS audio URLs and inspects HTTP response headers
/// (`Content-Type` and `Content-Disposition`) to reject non-audio endpoints
/// fail-fast.
///
/// Validation relies solely on URL and HTTP header inspection (`Content-Type`,
/// `Content-Disposition`, and file extension) and does not inspect container
/// magic bytes; playable audio validation happens at save time during Ticket 16
/// metadata extraction.
abstract final class AudioUrlValidator {
  static const String _supportedFormatsLabel =
      '(.mp3, .m4a, .flac, .ogg, .wav, .opus)';

  static const Map<String, String> _audioMimeToExtension = <String, String>{
    'audio/mpeg': '.mp3',
    'audio/mp3': '.mp3',
    'audio/x-mpeg': '.mp3',
    'audio/mp4': '.m4a',
    'audio/m4a': '.m4a',
    'audio/x-m4a': '.m4a',
    'audio/aac': '.m4a',
    'audio/aacp': '.m4a',
    'audio/flac': '.flac',
    'audio/x-flac': '.flac',
    'audio/ogg': '.ogg',
    'application/ogg': '.ogg',
    'audio/vorbis': '.ogg',
    'audio/wav': '.wav',
    'audio/x-wav': '.wav',
    'audio/wave': '.wav',
    'audio/vnd.wave': '.wav',
    'audio/opus': '.opus',
  };

  static const Set<String> _nonAudioExtensions = <String>{
    '.html',
    '.htm',
    '.xhtml',
    '.js',
    '.mjs',
    '.css',
    '.json',
    '.xml',
    '.txt',
    '.csv',
    '.pdf',
    '.zip',
    '.rar',
    '.7z',
    '.tar',
    '.gz',
    '.apk',
    '.exe',
    '.dmg',
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.svg',
    '.ico',
    '.mp4',
    '.m4v',
    '.mkv',
    '.avi',
    '.mov',
    '.webm',
    '.m3u8',
  };

  static const Set<String> _genericBinaryMimeTypes = <String>{
    'application/octet-stream',
    'binary/octet-stream',
  };

  /// Validates [rawUrl] as an HTTP/HTTPS URL before initiating a download.
  ///
  /// When [requireAudioExtension] is `true`, the URL path must end with one of
  /// [supportedAudioExtensions]. When `false`, extensionless URLs are allowed
  /// so `Content-Type` and `Content-Disposition` can be verified over HTTP,
  /// while URLs ending in known non-audio extensions (such as `.html`) are
  /// still rejected immediately.
  static String? validateUrl(
    String rawUrl, {
    bool requireAudioExtension = false,
  }) {
    final String trimmed = rawUrl.trim();

    if (trimmed.isEmpty) {
      return 'Paste a direct audio URL to start downloading.';
    }

    final Uri? uri = Uri.tryParse(trimmed);

    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return 'Enter a valid http:// or https:// audio URL.';
    }

    final String lowerPath = uri.path.toLowerCase();

    if (_hasKnownNonAudioExtension(lowerPath)) {
      return 'Only direct audio file URLs $_supportedFormatsLabel are supported.';
    }

    if (requireAudioExtension && _supportedExtensionOf(lowerPath) == null) {
      return 'URL must point to a direct audio file $_supportedFormatsLabel.';
    }

    return null;
  }

  /// Parses newline-separated URLs from [rawInput], ignores blank lines, and
  /// validates every URL using [validateUrl] with all-or-nothing semantics.
  ///
  /// Duplicate URLs within the same batch are deduplicated while preserving
  /// their original order.
  static BatchUrlValidationResult validateUrlBatch(
    String rawInput, {
    bool requireAudioExtension = false,
  }) {
    final List<String> rawLines = rawInput.split(RegExp(r'\r?\n'));
    final List<({int lineNumber, String url})> entries =
        <({int lineNumber, String url})>[];

    for (int index = 0; index < rawLines.length; index++) {
      final String trimmed = rawLines[index].trim();
      if (trimmed.isNotEmpty) {
        entries.add((lineNumber: index + 1, url: trimmed));
      }
    }

    if (entries.isEmpty) {
      return BatchUrlValidationResult.invalid(
        validateUrl('', requireAudioExtension: requireAudioExtension),
      );
    }

    if (entries.length == 1) {
      final String singleUrl = entries.first.url;
      final String? error = validateUrl(
        singleUrl,
        requireAudioExtension: requireAudioExtension,
      );
      if (error != null) {
        return BatchUrlValidationResult.invalid(error);
      }
      return BatchUrlValidationResult.valid(<String>[singleUrl]);
    }

    final Set<String> uniqueUrls = <String>{};

    for (final ({int lineNumber, String url}) entry in entries) {
      final String? error = validateUrl(
        entry.url,
        requireAudioExtension: requireAudioExtension,
      );
      if (error != null) {
        return BatchUrlValidationResult.invalid(
          'Line ${entry.lineNumber}: $error',
        );
      }
      uniqueUrls.add(entry.url);
    }

    return BatchUrlValidationResult.valid(
      List<String>.unmodifiable(uniqueUrls),
    );
  }

  /// Inspects HTTP response [statusCode], [contentType], and
  /// [contentDisposition] for [effectiveUri] before streaming bytes to staging.
  static AudioResponseInspection inspectResponseHeaders({
    required Uri effectiveUri,
    required int statusCode,
    String? contentType,
    String? contentDisposition,
  }) {
    final String? statusError = _validateStatusCode(statusCode);

    if (statusError != null) {
      return AudioResponseInspection.rejected(errorMessage: statusError);
    }

    final String? mimeType = normalizeMimeType(contentType);
    final String? dispositionName = parseContentDispositionFileName(
      contentDisposition,
    );
    final String? uriFileName = _extractUriFileName(effectiveUri);

    if (mimeType != null && _isExplicitlyNonAudioMime(mimeType)) {
      return AudioResponseInspection.rejected(
        mimeType: mimeType,
        errorMessage:
            'URL returned $mimeType instead of a direct audio file. '
            'Only direct audio file URLs $_supportedFormatsLabel are supported.',
      );
    }

    final String? dispositionExt = _supportedExtensionOf(dispositionName);
    final String? uriExt = _supportedExtensionOf(uriFileName);
    final String? mimeExt = mimeType != null
        ? _audioMimeToExtension[mimeType]
        : null;

    if (mimeExt != null) {
      final String extension = dispositionExt ?? uriExt ?? mimeExt;
      final String fileName = _resolveSuggestedFileName(
        dispositionName: dispositionName,
        uriFileName: uriFileName,
        extension: extension,
      );

      return AudioResponseInspection.accepted(
        suggestedFileName: fileName,
        extension: extension,
        mimeType: mimeType,
      );
    }

    final bool isUnknownAudioMime =
        mimeType != null && mimeType.startsWith('audio/');
    final bool isGenericOrMissingMime =
        mimeType == null || _genericBinaryMimeTypes.contains(mimeType);

    if (isUnknownAudioMime || isGenericOrMissingMime) {
      final String? inferredExt = dispositionExt ?? uriExt;

      if (inferredExt != null) {
        final String fileName = _resolveSuggestedFileName(
          dispositionName: dispositionName,
          uriFileName: uriFileName,
          extension: inferredExt,
        );

        return AudioResponseInspection.accepted(
          suggestedFileName: fileName,
          extension: inferredExt,
          mimeType: mimeType,
        );
      }

      return AudioResponseInspection.rejected(
        mimeType: mimeType,
        errorMessage:
            'Unsupported content type (${mimeType ?? 'unknown'}). '
            'Only direct audio file URLs $_supportedFormatsLabel are supported.',
      );
    }

    return AudioResponseInspection.rejected(
      mimeType: mimeType,
      errorMessage:
          'URL returned $mimeType instead of a direct audio file. '
          'Only direct audio file URLs $_supportedFormatsLabel are supported.',
    );
  }

  /// Normalizes a raw `Content-Type` [header] into a lowercase MIME type
  /// without parameters (e.g., `"audio/mpeg; charset=utf-8"` -> `"audio/mpeg"`).
  static String? normalizeMimeType(String? header) {
    if (header == null) {
      return null;
    }

    final String normalized = header.split(';').first.trim().toLowerCase();
    return normalized.isEmpty ? null : normalized;
  }

  /// Extracts a sanitized filename from a `Content-Disposition` [header],
  /// supporting both RFC 5987 `filename*` and standard `filename` parameters.
  static String? parseContentDispositionFileName(String? header) {
    if (header == null || header.trim().isEmpty) {
      return null;
    }

    final RegExp extMatch = RegExp(
      r'''filename\*\s*=\s*(?:[^']*'[^']*')?([^;\r\n]+)''',
      caseSensitive: false,
    );
    final RegExpMatch? rfc5987 = extMatch.firstMatch(header);

    if (rfc5987 != null) {
      final String rawValue = rfc5987.group(1)!.trim().replaceAll('"', '');
      final String decoded = _safePercentDecode(rawValue);
      final String? sanitized = _stripPathComponents(decoded);

      if (sanitized != null) {
        return sanitized;
      }
    }

    final RegExp quotedMatch = RegExp(
      r'''filename\s*=\s*"([^"]+)"''',
      caseSensitive: false,
    );
    final RegExpMatch? quoted = quotedMatch.firstMatch(header);

    if (quoted != null) {
      final String? sanitized = _stripPathComponents(quoted.group(1)!);

      if (sanitized != null) {
        return sanitized;
      }
    }

    final RegExp unquotedMatch = RegExp(
      r'''filename\s*=\s*([^;\r\n]+)''',
      caseSensitive: false,
    );
    final RegExpMatch? unquoted = unquotedMatch.firstMatch(header);

    if (unquoted != null) {
      final String? sanitized = _stripPathComponents(unquoted.group(1)!);

      if (sanitized != null) {
        return sanitized;
      }
    }

    return null;
  }

  /// Returns the matching lowercase extension from [supportedAudioExtensions]
  /// if [pathOrName] ends with one, or `null` otherwise.
  static String? supportedExtensionFor(String? pathOrName) {
    return _supportedExtensionOf(pathOrName);
  }

  /// Derives a sanitized placeholder filename from [uri] before HTTP response
  /// headers arrive.
  ///
  /// Strips path traversal segments and invalid filename characters, falling
  /// back to [fallbackFileName] when [uri] has no usable filename segment.
  static String deriveInitialFileName(
    Uri uri, {
    String fallbackFileName = 'downloading_track.mp3',
  }) {
    final String? candidate = _extractUriFileName(uri);

    if (candidate == null || candidate.isEmpty) {
      return fallbackFileName;
    }

    final String? sanitized = _sanitizeFileName(candidate);

    return sanitized ?? fallbackFileName;
  }

  /// Validates an HTTP [statusCode], returning an actionable error or `null`.
  static String? _validateStatusCode(int statusCode) {
    if (statusCode >= 200 && statusCode < 300) {
      return null;
    }

    if (statusCode == 401 || statusCode == 403) {
      return 'Access denied (HTTP $statusCode). Login-protected pages are not '
          'supported; use a direct audio file URL.';
    }

    if (statusCode == 404) {
      return 'Audio file not found (HTTP 404). Check the URL and try again.';
    }

    return 'Server returned HTTP $statusCode. Check the URL and try again.';
  }

  /// Returns `true` when [lowerPath] ends with a known non-audio extension.
  static bool _hasKnownNonAudioExtension(String lowerPath) {
    for (final String ext in _nonAudioExtensions) {
      if (lowerPath.endsWith(ext)) {
        return true;
      }
    }

    return false;
  }

  /// Returns `true` when [mimeType] is definitively non-audio (such as HTML,
  /// playlists, JSON, images, or video streams).
  static bool _isExplicitlyNonAudioMime(String mimeType) {
    if (mimeType.startsWith('text/') ||
        mimeType.startsWith('image/') ||
        mimeType.startsWith('video/')) {
      return true;
    }

    return mimeType == 'audio/mpegurl' ||
        mimeType == 'audio/x-mpegurl' ||
        mimeType == 'audio/x-scpls' ||
        mimeType == 'application/vnd.apple.mpegurl' ||
        mimeType == 'application/x-mpegurl' ||
        mimeType == 'application/xhtml+xml' ||
        mimeType == 'application/json' ||
        mimeType == 'application/xml' ||
        mimeType == 'application/pdf' ||
        mimeType == 'application/zip' ||
        mimeType == 'application/x-www-form-urlencoded';
  }

  /// Returns the supported audio extension at the end of [value], or `null`.
  static String? _supportedExtensionOf(String? value) {
    if (value == null || value.trim().isEmpty) {
      return null;
    }

    final String lower = value.trim().toLowerCase();

    for (final String ext in supportedAudioExtensions) {
      if (lower.endsWith(ext)) {
        return ext;
      }
    }

    return null;
  }

  /// Extracts a candidate filename from [uri]'s path or query parameters.
  ///
  /// Prefers the last non-empty path segment when it already carries a
  /// supported audio extension; otherwise checks query parameter values for a
  /// filename with a supported audio extension (such as `?file=a.mp3`) before
  /// falling back to the last non-empty path segment.
  static String? _extractUriFileName(Uri uri) {
    final List<String> segments = uri.pathSegments
        .where((String segment) => segment.trim().isNotEmpty)
        .toList(growable: false);
    final String? pathName = segments.isEmpty
        ? null
        : _stripPathComponents(segments.last);

    if (pathName != null && _supportedExtensionOf(pathName) != null) {
      return pathName;
    }

    if (uri.hasQuery) {
      try {
        for (final String value in uri.queryParameters.values) {
          final String? queryName = _stripPathComponents(value);

          if (queryName != null && _supportedExtensionOf(queryName) != null) {
            return queryName;
          }
        }
      } on ArgumentError {
        // Ignore malformed percent-encoding in query parameters.
      }
    }

    return pathName;
  }

  /// Resolves a clean suggested filename preserving [extension].
  static String _resolveSuggestedFileName({
    required String? dispositionName,
    required String? uriFileName,
    required String extension,
  }) {
    final String? candidate = dispositionName ?? uriFileName;

    if (candidate == null || candidate.isEmpty) {
      return 'downloaded_track$extension';
    }

    final String? sanitized = _sanitizeFileName(candidate);

    if (sanitized == null) {
      return 'downloaded_track$extension';
    }

    if (_supportedExtensionOf(sanitized) != null) {
      return sanitized;
    }

    return '$sanitized$extension';
  }

  /// Replaces control and reserved filesystem characters in [candidate],
  /// returning `null` when the resulting name is empty or a dot segment.
  static String? _sanitizeFileName(String candidate) {
    final String sanitized = candidate
        .replaceAll(RegExp(r'[\x00-\x1F<>:"/\\|?*]'), '_')
        .trim();

    if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
      return null;
    }

    return sanitized;
  }

  /// Strips directory prefixes and control characters from a raw filename.
  static String? _stripPathComponents(String raw) {
    final String normalized = raw.trim().replaceAll('\\', '/');
    final String baseName = normalized.split('/').last.trim();

    if (baseName.isEmpty || baseName == '.' || baseName == '..') {
      return null;
    }

    return baseName;
  }

  /// Percent-decodes [value] safely, returning [value] on malformed encoding.
  static String _safePercentDecode(String value) {
    try {
      return Uri.decodeComponent(value);
    } on ArgumentError {
      return value;
    }
  }
}
