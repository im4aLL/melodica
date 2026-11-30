import 'package:flutter/services.dart';

import 'metadata_models.dart';
import 'metadata_service.dart';

/// Android platform-channel implementation of [MetadataService] backed by
/// `MediaMetadataRetriever` for `.mp3`, `.m4a`, `.flac`, `.ogg`, `.wav`, and
/// `.opus` audio files.
class AndroidMetadataService implements MetadataService {
  /// Creates an [AndroidMetadataService].
  ///
  /// An optional [channel] may be injected for unit tests.
  AndroidMetadataService({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  /// Canonical MethodChannel name shared with `MetadataHandler.kt`.
  static const String channelName = 'com.melodica.app/metadata';

  final MethodChannel _channel;

  @override
  Future<ExtractedAudioMetadata> readMetadata({
    String? filePath,
    String? contentUri,
  }) async {
    final String? normalizedPath = _trimToNull(filePath);
    final String? normalizedUri = _trimToNull(contentUri);

    if (normalizedPath == null && normalizedUri == null) {
      return ExtractedAudioMetadata.empty;
    }

    try {
      final Map<Object?, Object?>? raw =
          await _channel.invokeMapMethod<Object?, Object?>(
        'readMetadata',
        <String, Object?>{
          'filePath': normalizedPath,
          'contentUri': normalizedUri,
        },
      );

      if (raw == null || raw.isEmpty) {
        return ExtractedAudioMetadata.empty;
      }

      return fromMap(raw);
    } on PlatformException {
      return ExtractedAudioMetadata.empty;
    } on MissingPluginException {
      return ExtractedAudioMetadata.empty;
    }
  }

  @override
  Future<bool> writeMetadata({
    required String filePath,
    required AudioMetadataTagUpdate tags,
  }) async {
    final String? normalizedPath = _trimToNull(filePath);
    if (normalizedPath == null) {
      return false;
    }

    try {
      final bool? written = await _channel.invokeMethod<bool>(
        'writeMetadata',
        <String, Object?>{
          'filePath': normalizedPath,
          'title': tags.title,
          'artist': tags.artist,
          'albumArtist': tags.albumArtist,
          'album': tags.album,
          'trackNumber': tags.trackNumber,
          'discNumber': tags.discNumber,
        },
      );
      return written ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Parses a raw platform-channel map into an [ExtractedAudioMetadata].
  static ExtractedAudioMetadata fromMap(Map<Object?, Object?> raw) {
    final int? durationMs = _asNonNegativeInt(raw['durationMs']);
    final Uint8List? artworkBytes = _asArtworkBytes(raw['artworkBytes']);

    return ExtractedAudioMetadata(
      title: _trimToNull(raw['title'] as String?),
      artist: _trimToNull(raw['artist'] as String?),
      albumArtist: _trimToNull(raw['albumArtist'] as String?),
      album: _trimToNull(raw['album'] as String?),
      trackNumber: parsePositiveInt(raw['trackNumber']),
      discNumber: parsePositiveInt(raw['discNumber']),
      duration: durationMs != null ? Duration(milliseconds: durationMs) : null,
      artworkBytes: artworkBytes,
      artworkMimeType: artworkBytes != null
          ? _trimToNull(raw['artworkMimeType'] as String?)
          : null,
    );
  }

  /// Parses an integer or slash-delimited string (e.g. `"3/12"`) into a
  /// positive integer, returning `null` if missing or non-positive.
  static int? parsePositiveInt(Object? raw) {
    if (raw is int) {
      return raw > 0 ? raw : null;
    }
    if (raw is num) {
      final int value = raw.toInt();
      return value > 0 ? value : null;
    }
    if (raw is String) {
      final String token = raw.trim().split('/').first.trim();
      final int? parsed = int.tryParse(token);
      return (parsed != null && parsed > 0) ? parsed : null;
    }
    return null;
  }

  /// Converts [raw] to a non-negative integer, or `null` when absent/invalid.
  static int? _asNonNegativeInt(Object? raw) {
    if (raw is int) {
      return raw >= 0 ? raw : null;
    }
    if (raw is num) {
      final int value = raw.toInt();
      return value >= 0 ? value : null;
    }
    return null;
  }

  /// Converts [raw] to a non-empty [Uint8List], or `null` when absent/empty.
  static Uint8List? _asArtworkBytes(Object? raw) {
    if (raw is Uint8List) {
      return raw.isEmpty ? null : raw;
    }
    if (raw is List<int> && raw.isNotEmpty) {
      return Uint8List.fromList(raw);
    }
    return null;
  }

  /// Trims [value] and returns `null` when empty or `null`.
  static String? _trimToNull(String? value) {
    final String? trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      return null;
    }
    return trimmed;
  }
}
