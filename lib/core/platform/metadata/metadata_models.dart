import 'package:flutter/foundation.dart';

/// Embedded metadata and cover art extracted from a local or staged audio file.
@immutable
class ExtractedAudioMetadata {
  /// Creates an immutable [ExtractedAudioMetadata] snapshot.
  const ExtractedAudioMetadata({
    this.title,
    this.artist,
    this.albumArtist,
    this.album,
    this.trackNumber,
    this.discNumber,
    this.duration,
    this.artworkBytes,
    this.artworkMimeType,
  });

  /// Empty metadata instance when a file has no readable tags.
  static const ExtractedAudioMetadata empty = ExtractedAudioMetadata();

  /// Embedded track title tag, if present.
  final String? title;

  /// Embedded track artist tag, if present.
  final String? artist;

  /// Embedded album artist tag, if present.
  final String? albumArtist;

  /// Embedded album title tag, if present.
  final String? album;

  /// Embedded 1-based track number within the disc/album, if present.
  final int? trackNumber;

  /// Embedded 1-based disc number, if present.
  final int? discNumber;

  /// Decoded audio stream duration, if determined.
  final Duration? duration;

  /// Raw embedded cover artwork image bytes, if present.
  final Uint8List? artworkBytes;

  /// MIME type of [artworkBytes] (for example `image/jpeg` or `image/png`).
  final String? artworkMimeType;

  /// Whether non-empty embedded artwork bytes were extracted.
  bool get hasArtwork => artworkBytes != null && artworkBytes!.isNotEmpty;
}

/// User-reviewed metadata tags to write into a staged audio file before
/// committing it to the library during the download save flow.
@immutable
class AudioMetadataTagUpdate {
  /// Creates an immutable [AudioMetadataTagUpdate].
  const AudioMetadataTagUpdate({
    this.title,
    this.artist,
    this.albumArtist,
    this.album,
    this.trackNumber,
    this.discNumber,
  });

  /// Updated track title tag.
  final String? title;

  /// Updated track artist tag.
  final String? artist;

  /// Updated album artist tag.
  final String? albumArtist;

  /// Updated album title tag.
  final String? album;

  /// Optional track number tag.
  final int? trackNumber;

  /// Optional disc number tag.
  final int? discNumber;
}
