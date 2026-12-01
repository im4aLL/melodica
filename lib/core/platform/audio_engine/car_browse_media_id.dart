/// Parsed representation of a playable Android Auto / CarPlay media identifier.
sealed class ParsedPlayMediaId {
  /// Creates a [ParsedPlayMediaId].
  const ParsedPlayMediaId();
}

/// Play a track within a playlist (either Favorites or a user playlist).
final class PlayPlaylistTrackId extends ParsedPlayMediaId {
  /// Creates a [PlayPlaylistTrackId].
  const PlayPlaylistTrackId({
    required this.playlistId,
    required this.trackId,
  });

  /// Identifier of the playlist (`pl_favorites` or user playlist ID).
  final String playlistId;

  /// Identifier of the selected track, or `null` to start at index 0.
  final String? trackId;
}

/// Play a track within an artist's songs list.
final class PlayArtistTrackId extends ParsedPlayMediaId {
  /// Creates a [PlayArtistTrackId].
  const PlayArtistTrackId({
    required this.artistName,
    required this.trackId,
  });

  /// Effective album artist display name.
  final String artistName;

  /// Identifier of the selected track, or `null` to start at index 0.
  final String? trackId;
}

/// Play a track within an album's ordered tracklist.
final class PlayAlbumTrackId extends ParsedPlayMediaId {
  /// Creates a [PlayAlbumTrackId].
  const PlayAlbumTrackId({
    required this.artistName,
    required this.albumTitle,
    required this.trackId,
  });

  /// Effective album artist display name.
  final String artistName;

  /// Album title.
  final String albumTitle;

  /// Identifier of the selected track, or `null` to start at index 0.
  final String? trackId;
}

/// Play a track within the Recently Played smart list.
final class PlayRecentlyPlayedTrackId extends ParsedPlayMediaId {
  /// Creates a [PlayRecentlyPlayedTrackId].
  const PlayRecentlyPlayedTrackId({required this.trackId});

  /// Identifier of the selected track, or `null` to start at index 0.
  final String? trackId;
}

/// Play a track within the Recently Added smart list.
final class PlayRecentlyAddedTrackId extends ParsedPlayMediaId {
  /// Creates a [PlayRecentlyAddedTrackId].
  const PlayRecentlyAddedTrackId({required this.trackId});

  /// Identifier of the selected track, or `null` to start at index 0.
  final String? trackId;
}

/// Resume the last persisted playback session.
final class PlayResumeLastId extends ParsedPlayMediaId {
  /// Creates a [PlayResumeLastId].
  const PlayResumeLastId();
}

/// Fallback for a raw track identifier passed directly by the OS.
final class PlayDirectTrackId extends ParsedPlayMediaId {
  /// Creates a [PlayDirectTrackId].
  const PlayDirectTrackId({required this.trackId});

  /// Raw track identifier.
  final String trackId;
}

/// Encodes and decodes collision-safe media identifiers for Melodica's car
/// browse tree using URI component escaping so artist/album names containing
/// colons or punctuation round-trip cleanly.
abstract final class CarBrowseMediaId {
  static const String _playlistPrefix = 'playlist:';
  static const String _artistPrefix = 'artist:';
  static const String _albumPrefix = 'album:';
  static const String _playPrefix = 'play:';

  /// Encodes a browsable playlist node ID.
  static String playlistNode(String playlistId) =>
      '$_playlistPrefix${Uri.encodeComponent(playlistId)}';

  /// Encodes a browsable artist node ID.
  static String artistNode(String artistName) =>
      '$_artistPrefix${Uri.encodeComponent(artistName)}';

  /// Encodes a browsable album node ID scoped by [artistName] and [albumTitle].
  static String albumNode({
    required String artistName,
    required String albumTitle,
  }) {
    final String encodedArtist = Uri.encodeComponent(artistName);
    final String encodedAlbum = Uri.encodeComponent(albumTitle);
    return '$_albumPrefix$encodedArtist:$encodedAlbum';
  }

  /// Encodes a playable track node ID inside a playlist.
  static String playPlaylistTrack({
    required String playlistId,
    required String trackId,
  }) {
    return '${_playPrefix}playlist:'
        '${Uri.encodeComponent(playlistId)}:'
        '${Uri.encodeComponent(trackId)}';
  }

  /// Encodes a playable track node ID inside an artist's songs list.
  static String playArtistTrack({
    required String artistName,
    required String trackId,
  }) {
    return '${_playPrefix}artist:'
        '${Uri.encodeComponent(artistName)}:'
        '${Uri.encodeComponent(trackId)}';
  }

  /// Encodes a playable track node ID inside an album tracklist.
  static String playAlbumTrack({
    required String artistName,
    required String albumTitle,
    required String trackId,
  }) {
    return '${_playPrefix}album:'
        '${Uri.encodeComponent(artistName)}:'
        '${Uri.encodeComponent(albumTitle)}:'
        '${Uri.encodeComponent(trackId)}';
  }

  /// Encodes a playable track node ID inside Recently Played.
  static String playRecentlyPlayedTrack(String trackId) =>
      '${_playPrefix}recent_played:${Uri.encodeComponent(trackId)}';

  /// Encodes a playable track node ID inside Recently Added.
  static String playRecentlyAddedTrack(String trackId) =>
      '${_playPrefix}recent_added:${Uri.encodeComponent(trackId)}';

  /// Decodes a browsable playlist node ID, returning the playlist ID or `null`.
  static String? decodePlaylistNode(String nodeId) {
    if (!nodeId.startsWith(_playlistPrefix)) {
      return null;
    }

    return _tryDecode(nodeId.substring(_playlistPrefix.length));
  }

  /// Decodes a browsable artist node ID, returning the artist name or `null`.
  static String? decodeArtistNode(String nodeId) {
    if (!nodeId.startsWith(_artistPrefix)) {
      return null;
    }

    return _tryDecode(nodeId.substring(_artistPrefix.length));
  }

  /// Decodes a browsable album node ID into `(artistName, albumTitle)`, or
  /// returns `null` when [nodeId] is not a valid album node ID.
  static ({String artistName, String albumTitle})? decodeAlbumNode(
    String nodeId,
  ) {
    if (!nodeId.startsWith(_albumPrefix)) {
      return null;
    }

    final List<String> parts = nodeId
        .substring(_albumPrefix.length)
        .split(':');

    if (parts.length != 2) {
      return null;
    }

    final String? artist = _tryDecode(parts[0]);
    final String? album = _tryDecode(parts[1]);

    if (artist == null || album == null) {
      return null;
    }

    return (artistName: artist, albumTitle: album);
  }

  /// Parses any playable or container [mediaId] passed to `playFromMediaId`.
  static ParsedPlayMediaId? parsePlayableId(String mediaId) {
    if (mediaId == 'resume_last') {
      return const PlayResumeLastId();
    }

    if (mediaId == 'recent_played') {
      return const PlayRecentlyPlayedTrackId(trackId: null);
    }

    if (mediaId == 'recent_added') {
      return const PlayRecentlyAddedTrackId(trackId: null);
    }

    if (mediaId.startsWith(_playPrefix)) {
      return _parsePrefixedPlayId(mediaId.substring(_playPrefix.length));
    }

    final String? playlistId = decodePlaylistNode(mediaId);

    if (playlistId != null) {
      return PlayPlaylistTrackId(playlistId: playlistId, trackId: null);
    }

    final String? artistName = decodeArtistNode(mediaId);

    if (artistName != null) {
      return PlayArtistTrackId(artistName: artistName, trackId: null);
    }

    final ({String artistName, String albumTitle})? album = decodeAlbumNode(
      mediaId,
    );

    if (album != null) {
      return PlayAlbumTrackId(
        artistName: album.artistName,
        albumTitle: album.albumTitle,
        trackId: null,
      );
    }

    final String trimmed = mediaId.trim();

    if (trimmed.isEmpty) {
      return null;
    }

    return PlayDirectTrackId(trackId: trimmed);
  }

  /// Parses the segment payload after `play:`.
  static ParsedPlayMediaId? _parsePrefixedPlayId(String payload) {
    final List<String> parts = payload.split(':');

    if (parts.isEmpty) {
      return null;
    }

    switch (parts[0]) {
      case 'playlist':
        if (parts.length != 3) {
          return null;
        }

        final String? playlistId = _tryDecode(parts[1]);
        final String? trackId = _tryDecode(parts[2]);

        if (playlistId == null || trackId == null) {
          return null;
        }

        return PlayPlaylistTrackId(playlistId: playlistId, trackId: trackId);

      case 'artist':
        if (parts.length != 3) {
          return null;
        }

        final String? artistName = _tryDecode(parts[1]);
        final String? trackId = _tryDecode(parts[2]);

        if (artistName == null || trackId == null) {
          return null;
        }

        return PlayArtistTrackId(artistName: artistName, trackId: trackId);

      case 'album':
        if (parts.length != 4) {
          return null;
        }

        final String? artistName = _tryDecode(parts[1]);
        final String? albumTitle = _tryDecode(parts[2]);
        final String? trackId = _tryDecode(parts[3]);

        if (artistName == null || albumTitle == null || trackId == null) {
          return null;
        }

        return PlayAlbumTrackId(
          artistName: artistName,
          albumTitle: albumTitle,
          trackId: trackId,
        );

      case 'recent_played':
        if (parts.length != 2) {
          return null;
        }

        final String? trackId = _tryDecode(parts[1]);

        if (trackId == null) {
          return null;
        }

        return PlayRecentlyPlayedTrackId(trackId: trackId);

      case 'recent_added':
        if (parts.length != 2) {
          return null;
        }

        final String? trackId = _tryDecode(parts[1]);

        if (trackId == null) {
          return null;
        }

        return PlayRecentlyAddedTrackId(trackId: trackId);

      default:
        return null;
    }
  }

  /// Decodes a URI-escaped component, returning `null` if malformed or empty.
  static String? _tryDecode(String encoded) {
    if (encoded.isEmpty) {
      return null;
    }

    try {
      return Uri.decodeComponent(encoded);
    } on ArgumentError {
      return null;
    }
  }
}
