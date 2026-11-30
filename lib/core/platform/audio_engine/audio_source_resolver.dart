import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;

import '../../models/track.dart';

/// Resolves local library [Track] records into `just_audio` [AudioSource]
/// instances and `audio_service` [MediaItem] metadata entries.
class AudioSourceResolver {
  /// Creates an [AudioSourceResolver].
  const AudioSourceResolver();

  /// Supported local audio file extensions for Melodica playback.
  static const Set<String> supportedExtensions = <String>{
    '.mp3',
    '.m4a',
    '.flac',
    '.ogg',
    '.wav',
    '.opus',
  };

  /// Returns `true` when [fileNameOrPath] has a supported audio extension.
  bool isSupportedExtension(String fileNameOrPath) {
    final String extension = p.extension(fileNameOrPath).toLowerCase();

    return supportedExtensions.contains(extension);
  }

  /// Resolves a playable [Uri] from [track.contentUri] or [track.filePath],
  /// returning `null` if the track has no usable URI or an unsupported format.
  Uri? resolvePlayableUri(Track track) {
    if (!_hasSupportedFormat(track)) {
      return null;
    }

    final String? contentUri = track.contentUri?.trim();

    if (contentUri != null && contentUri.isNotEmpty) {
      final Uri? parsed = Uri.tryParse(contentUri);

      if (parsed != null && parsed.hasScheme) {
        return parsed;
      }
    }

    final String? filePath = track.filePath?.trim();

    if (filePath != null && filePath.isNotEmpty) {
      return Uri.file(filePath);
    }

    return null;
  }

  /// Builds an `audio_service` [MediaItem] for lock-screen, notification, and
  /// Bluetooth AVRCP display from [track].
  MediaItem buildMediaItem(Track track) {
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.duration > Duration.zero ? track.duration : null,
      artUri: _resolveArtUri(track.artworkCachePath),
    );
  }

  /// Builds a `just_audio` [AudioSource] tagged with a [MediaItem] for [track],
  /// or returns `null` when [track] cannot be resolved to a playable source.
  AudioSource? buildAudioSource(Track track) {
    final Uri? uri = resolvePlayableUri(track);

    if (uri == null) {
      return null;
    }

    return AudioSource.uri(uri, tag: buildMediaItem(track));
  }

  /// Validates that [track]'s filename or file path uses a supported extension.
  bool _hasSupportedFormat(Track track) {
    final String fileNameExt = p.extension(track.fileName).toLowerCase();

    if (fileNameExt.isNotEmpty) {
      return supportedExtensions.contains(fileNameExt);
    }

    final String? filePath = track.filePath;

    if (filePath != null && filePath.isNotEmpty) {
      final String pathExt = p.extension(filePath).toLowerCase();

      if (pathExt.isNotEmpty) {
        return supportedExtensions.contains(pathExt);
      }
    }

    return false;
  }

  /// Converts a cached local artwork path or URI string into an [Uri].
  Uri? _resolveArtUri(String? artworkCachePath) {
    final String? trimmed = artworkCachePath?.trim();

    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }

    final Uri? parsed = Uri.tryParse(trimmed);

    if (parsed != null && parsed.hasScheme && parsed.scheme.length > 1) {
      return parsed;
    }

    return Uri.file(trimmed);
  }
}
