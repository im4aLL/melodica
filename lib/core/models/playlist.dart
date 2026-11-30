import 'package:flutter/foundation.dart';

/// Distinguishes user-curated playlists from built-in smart lists.
enum PlaylistKind {
  /// User-created and editable playlist.
  user,

  /// Built-in Favorites smart list.
  favorites,

  /// Built-in Recently Added smart list.
  recentlyAdded,

  /// Built-in Recently Played smart list.
  recentlyPlayed,
}

/// Represents a playlist or smart list in Melodica.
@immutable
class Playlist {
  /// Creates an immutable [Playlist] instance.
  const Playlist({
    required this.id,
    required this.name,
    required this.trackIds,
    required this.createdAt,
    required this.updatedAt,
    this.kind = PlaylistKind.user,
  });

  /// Unique playlist identifier.
  final String id;

  /// Display name of the playlist.
  final String name;

  /// Ordered list of track IDs in the playlist.
  final List<String> trackIds;

  /// Timestamp when the playlist was created.
  final DateTime createdAt;

  /// Timestamp when the playlist was last modified.
  final DateTime updatedAt;

  /// Whether this is a user playlist or a built-in smart list.
  final PlaylistKind kind;

  /// Whether this playlist is a system-managed smart list.
  bool get isSmartList => kind != PlaylistKind.user;

  /// Returns a copy of this [Playlist] with the specified fields updated.
  Playlist copyWith({
    String? id,
    String? name,
    List<String>? trackIds,
    DateTime? createdAt,
    DateTime? updatedAt,
    PlaylistKind? kind,
  }) {
    return Playlist(
      id: id ?? this.id,
      name: name ?? this.name,
      trackIds: trackIds ?? this.trackIds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      kind: kind ?? this.kind,
    );
  }
}
