import 'package:flutter/foundation.dart';

/// A single recording match returned by a MusicBrainz WS v2 search.
@immutable
class MusicBrainzMatch {
  /// Creates an immutable [MusicBrainzMatch].
  const MusicBrainzMatch({
    required this.recordingId,
    required this.title,
    required this.artist,
    required this.album,
    this.releaseId,
    this.releaseGroupId,
    this.releaseDate,
    this.artworkUrl,
  });

  /// MusicBrainz recording MBID.
  final String recordingId;

  /// Matched recording title.
  final String title;

  /// Formatted artist credit string.
  final String artist;

  /// Matched release (album) title, or empty string if unavailable.
  final String album;

  /// Primary MusicBrainz release MBID used for Cover Art Archive lookup.
  final String? releaseId;

  /// Primary MusicBrainz release-group MBID used as Cover Art Archive fallback.
  final String? releaseGroupId;

  /// Release date string (for example `2020-05-14` or `2020`), if present.
  final String? releaseDate;

  /// Optional direct artwork URL (used when falling back to secondary lookup
  /// providers such as iTunes Search).
  final String? artworkUrl;

  /// Extracts a 4-digit release year from [releaseDate], if present.
  String? get releaseYear {
    final String? raw = releaseDate?.trim();
    if (raw == null || raw.length < 4) {
      return null;
    }

    final String prefix = raw.substring(0, 4);
    if (int.tryParse(prefix) == null) {
      return null;
    }

    return prefix;
  }

  /// Whether this match has at least one artwork source available.
  bool get hasCoverArtCandidate =>
      (artworkUrl != null && artworkUrl!.isNotEmpty) ||
      (releaseId != null && releaseId!.isNotEmpty) ||
      (releaseGroupId != null && releaseGroupId!.isNotEmpty);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }

    return other is MusicBrainzMatch &&
        other.recordingId == recordingId &&
        other.title == title &&
        other.artist == artist &&
        other.album == album &&
        other.releaseId == releaseId &&
        other.releaseGroupId == releaseGroupId &&
        other.releaseDate == releaseDate &&
        other.artworkUrl == artworkUrl;
  }

  @override
  int get hashCode => Object.hash(
        recordingId,
        title,
        artist,
        album,
        releaseId,
        releaseGroupId,
        releaseDate,
        artworkUrl,
      );
}

/// Exception thrown when a MusicBrainz metadata lookup fails due to network,
/// timeout, HTTP status, or response parsing errors.
class MetadataLookupException implements Exception {
  /// Creates a [MetadataLookupException] with a user-facing [message].
  const MetadataLookupException(this.message, {this.cause});

  /// Actionable user-facing description of the lookup failure.
  final String message;

  /// Underlying error object, if any.
  final Object? cause;

  @override
  String toString() => 'MetadataLookupException: $message';
}
