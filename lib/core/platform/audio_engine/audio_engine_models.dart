import 'package:flutter/foundation.dart';

/// Top-level browse category identifiers exposed to car head units (Android
/// Auto `MediaBrowserService` in v1, Apple CarPlay in future iOS builds).
abstract final class CarBrowseNodeIds {
  /// Root browse tree node identifier.
  static const String root = 'root';

  /// Top-level Playlists tab (`Favorites` + user playlists).
  static const String playlists = 'tab_playlists';

  /// Top-level Artists tab.
  static const String artists = 'tab_artists';

  /// Top-level Albums tab.
  static const String albums = 'tab_albums';

  /// Top-level Recent tab (`Recently Played` + `Recently Added`).
  static const String recent = 'tab_recent';
}

/// Represents a browsable category or playable media entry exposed to car
/// infotainment systems (Android Auto / CarPlay).
@immutable
class MediaBrowseNode {
  /// Creates an immutable [MediaBrowseNode].
  const MediaBrowseNode({
    required this.id,
    required this.title,
    required this.isPlayable,
    required this.isBrowsable,
    this.subtitle,
    this.artworkUri,
  });

  /// Stable media identifier passed back to
  /// [MediaBrowseCatalogDelegate.getChildren] or
  /// [MediaBrowseCatalogDelegate.playFromMediaId].
  final String id;

  /// Primary display label shown on the car screen.
  final String title;

  /// Optional secondary metadata label (such as artist or track count).
  final String? subtitle;

  /// Optional content or file URI pointing to cached artwork or vector icon.
  final Uri? artworkUri;

  /// Whether tapping this node initiates audio playback directly.
  final bool isPlayable;

  /// Whether tapping this node drills into child [MediaBrowseNode] items.
  final bool isBrowsable;
}

/// Reports a non-fatal playback error when a track is corrupted, missing, or
/// unreadable so the UI can notify the user while skipping gracefully.
@immutable
class AudioPlaybackFailure {
  /// Creates an immutable [AudioPlaybackFailure].
  const AudioPlaybackFailure({
    required this.trackId,
    required this.message,
  });

  /// Identifier of the track that failed to load or decode.
  final String trackId;

  /// User-facing explanation of the playback failure.
  final String message;
}

/// Supplies browse-tree nodes and media-ID playback resolution for car
/// media integrations (Android Auto and CarPlay).
abstract interface class MediaBrowseCatalogDelegate {
  /// Returns the child [MediaBrowseNode] entries under [parentNodeId].
  Future<List<MediaBrowseNode>> getChildren(String parentNodeId);

  /// Starts contextual playback for the item identified by [mediaId].
  Future<void> playFromMediaId(String mediaId);

  /// Handles an OS media-button or car-connect resume signal when no queue is
  /// actively loaded in memory.
  Future<void> onCarAutoResumeRequested();
}
