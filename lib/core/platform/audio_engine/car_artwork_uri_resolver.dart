import 'package:path/path.dart' as p;

import '../../artwork/artwork_cache_service.dart';

/// Resolves cached album artwork paths, fallback cover art, and Android Auto
/// monochrome vector tab icons into URIs readable by external car head units
/// and Bluetooth AVRCP receivers.
class CarArtworkUriResolver {
  /// Creates a [CarArtworkUriResolver] for [packageName].
  const CarArtworkUriResolver({this.packageName = defaultPackageName});

  /// Default Android application ID for Melodica.
  static const String defaultPackageName = 'com.melodica.app';

  /// Supported cached image file extensions exposed by `ArtworkContentProvider`.
  static const Set<String> supportedImageExtensions = <String>{
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  };

  /// Android package name used as the prefix for content provider and drawable
  /// resource URIs.
  final String packageName;

  /// Content provider authority (`<packageName>.artwork`) serving cached cover
  /// thumbnails and fallback artwork.
  String get artworkAuthority => '$packageName.artwork';

  /// Content URI pointing to Melodica's fallback cover art PNG.
  Uri get fallbackArtworkUri => Uri(
    scheme: 'content',
    host: artworkAuthority,
    pathSegments: const <String>['fallback'],
  );

  /// Resource URI for the monochrome Playlists top-level tab icon.
  Uri get playlistsTabIconUri => drawableResourceUri('ic_car_tab_playlists');

  /// Resource URI for the monochrome Artists top-level tab icon.
  Uri get artistsTabIconUri => drawableResourceUri('ic_car_tab_artists');

  /// Resource URI for the monochrome Albums top-level tab icon.
  Uri get albumsTabIconUri => drawableResourceUri('ic_car_tab_albums');

  /// Resource URI for the monochrome Recent top-level tab icon.
  Uri get recentTabIconUri => drawableResourceUri('ic_car_tab_recent');

  /// Builds an `android.resource://<packageName>/drawable/<resourceName>` URI
  /// for car-safe monochrome vector drawables.
  Uri drawableResourceUri(String resourceName) {
    return Uri(
      scheme: 'android.resource',
      host: packageName,
      pathSegments: <String>['drawable', resourceName],
    );
  }

  /// Resolves [artworkCachePath] into a car-safe [Uri].
  ///
  /// - When [artworkCachePath] is `null` or blank, returns [fallbackArtworkUri]
  ///   if [useFallback] is `true`, or `null` otherwise.
  /// - When [artworkCachePath] is already a `content://`, `android.resource://`,
  ///   or `http(s)://` URI, returns it unchanged.
  /// - When [artworkCachePath] points inside `artwork_cache/` with a safe image
  ///   filename, maps it to `content://<packageName>.artwork/cache/<filename>`.
  /// - Otherwise falls back to a `file://` URI for non-cache local paths.
  Uri? resolveArtworkUri(
    String? artworkCachePath, {
    bool useFallback = true,
  }) {
    final String? trimmed = artworkCachePath?.trim();

    if (trimmed == null || trimmed.isEmpty) {
      return useFallback ? fallbackArtworkUri : null;
    }

    final Uri? parsed = Uri.tryParse(trimmed);

    if (parsed != null && parsed.hasScheme && parsed.scheme.length > 1) {
      if (parsed.scheme == 'file') {
        final String filePath = parsed.toFilePath();
        return _mapLocalPath(filePath, useFallback: useFallback);
      }

      return parsed;
    }

    return _mapLocalPath(trimmed, useFallback: useFallback);
  }

  /// Maps a local filesystem [filePath] into an artwork content URI when it
  /// resides inside `artwork_cache/`, or falls back to `Uri.file`.
  Uri? _mapLocalPath(String filePath, {required bool useFallback}) {
    final String parentName = p.basename(p.dirname(filePath));
    final String fileName = p.basename(filePath);

    if (parentName == ArtworkCacheService.cacheSubdirectory &&
        _isSafeCacheFileName(fileName)) {
      return Uri(
        scheme: 'content',
        host: artworkAuthority,
        pathSegments: <String>['cache', fileName],
      );
    }

    if (filePath.isEmpty) {
      return useFallback ? fallbackArtworkUri : null;
    }

    return Uri.file(filePath);
  }

  /// Validates that [fileName] is a safe cached image filename matching
  /// `ArtworkUriPathResolver.isSafeImageFileName` on Android.
  static bool _isSafeCacheFileName(String fileName) {
    if (fileName.isEmpty ||
        fileName.contains('..') ||
        fileName.startsWith('.') ||
        fileName.contains('/') ||
        fileName.contains(r'\')) {
      return false;
    }

    final String extension = p.extension(fileName).toLowerCase();
    return supportedImageExtensions.contains(extension);
  }
}
