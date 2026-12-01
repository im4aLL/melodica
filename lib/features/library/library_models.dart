import 'package:flutter/foundation.dart';

import '../../core/models/track.dart';

/// Primary browsing segments inside the Library tab.
enum LibrarySegment {
  /// Artists grouped by album artist with artist fallback.
  artists('Artists'),

  /// Albums grid view.
  albums('Albums'),

  /// Flat sortable list of all local songs.
  songs('Songs');

  /// Creates a [LibrarySegment] with its display [label].
  const LibrarySegment(this.label);

  /// Human-readable segment label.
  final String label;
}

/// Quick-access strip filter options at the top of the Library tab.
enum QuickAccessFilter {
  /// Tracks ordered by most recent discovery timestamp.
  recentlyAdded('Recently Added'),

  /// Tracks ordered by most recent playback timestamp.
  recentlyPlayed('Recently Played');

  /// Creates a [QuickAccessFilter] with its display [label].
  const QuickAccessFilter(this.label);

  /// Human-readable quick-access label.
  final String label;
}

/// Live sort options for the Songs list view.
enum SongSortOrder {
  /// Alphabetical by track title (A-Z).
  titleAsc('Title A-Z'),

  /// Most recently added tracks first.
  recentlyAdded('Recently Added'),

  /// Alphabetical by artist name, then track title.
  artist('Artist');

  /// Creates a [SongSortOrder] with its display [label].
  const SongSortOrder(this.label);

  /// Human-readable sort label.
  final String label;
}

/// Active presentation state of the Library tab based on runtime permissions
/// and local track availability.
enum LibraryViewState {
  /// Standard populated library view.
  populated('Populated'),

  /// Empty `Music/Melodica/` folder state.
  emptyFolder('Empty Folder'),

  /// Initial storage/audio permission needed explanation screen.
  permissionNeeded('Permission'),

  /// Permanently denied permission recovery screen.
  permissionPermanentlyDenied('Denied');

  /// Creates a [LibraryViewState] with its display [label].
  const LibraryViewState(this.label);

  /// Short human-readable label for this library view state.
  final String label;
}

/// Aggregated album metadata and ordered tracks for Library & Detail views.
@immutable
class AlbumSummary {
  /// Creates an [AlbumSummary].
  const AlbumSummary({
    required this.title,
    required this.artist,
    required this.tracks,
    required this.paletteId,
    required this.totalDuration,
    required this.hasArtwork,
    this.artworkCachePath,
  });

  /// Album title.
  final String title;

  /// Effective album artist name.
  final String artist;

  /// Ordered tracks belonging to this album.
  final List<Track> tracks;

  /// Palette key inherited from the album's representative track.
  final String? paletteId;

  /// Combined duration of all tracks in this album.
  final Duration totalDuration;

  /// Whether at least one track in this album has artwork.
  final bool hasArtwork;

  /// Optional cached thumbnail path from the album's representative track.
  final String? artworkCachePath;

  /// Formatted total duration (`m:ss` or `h:mm:ss`).
  String get formattedDuration => Track.formatDuration(totalDuration);
}

/// Aggregated artist metadata, albums, and loose tracks.
@immutable
class ArtistSummary {
  /// Creates an [ArtistSummary].
  const ArtistSummary({
    required this.name,
    required this.albums,
    required this.looseSongs,
    required this.allSongs,
    required this.paletteId,
    this.artworkCachePath,
  });

  /// Effective album artist name.
  final String name;

  /// Albums attributed to this artist.
  final List<AlbumSummary> albums;

  /// Singles or tracks without a named album (`Unknown Album`).
  final List<Track> looseSongs;

  /// All tracks by this artist across albums and loose singles.
  final List<Track> allSongs;

  /// Representative palette key for artist artwork framing.
  final String? paletteId;

  /// Optional cached thumbnail path from a representative track.
  final String? artworkCachePath;

  /// Formatted album and song count summary (e.g., `1 album - 4 songs`).
  String get metadataSummary {
    final String albumWord = albums.length == 1 ? 'album' : 'albums';
    final String songWord = allSongs.length == 1 ? 'song' : 'songs';

    if (albums.isEmpty) {
      return '${allSongs.length} $songWord';
    }

    return '${albums.length} $albumWord - ${allSongs.length} $songWord';
  }
}

/// Pure grouping and sorting utilities for Melodica's local track catalog.
abstract final class LibraryCatalog {
  static const String _unknownAlbum = 'Unknown Album';
  static const String _unknownArtist = 'Unknown Artist';

  /// Returns `true` when [track] is a loose single without a named album.
  static bool isLooseSingle(Track track) {
    final String normalized = track.album.trim();
    return normalized.isEmpty ||
        normalized.toLowerCase() == _unknownAlbum.toLowerCase();
  }

  /// Groups [tracks] into sorted [ArtistSummary] entries using
  /// [Track.effectiveAlbumArtist].
  static List<ArtistSummary> groupArtists(List<Track> tracks) {
    final Map<String, List<Track>> byArtistKey = <String, List<Track>>{};
    final Map<String, String> displayNames = <String, String>{};

    for (final Track track in tracks) {
      final String displayName = _normalizeArtistName(track);
      final String key = displayName.toLowerCase();
      displayNames.putIfAbsent(key, () => displayName);
      byArtistKey.putIfAbsent(key, () => <Track>[]).add(track);
    }

    final List<String> artistKeys = byArtistKey.keys.toList()
      ..sort(
        (String a, String b) => _compareNamesWithUnknownLast(
          displayNames[a]!,
          displayNames[b]!,
        ),
      );

    return artistKeys.map((String key) {
      final String artistName = displayNames[key]!;
      final List<Track> artistTracks = byArtistKey[key]!;
      final List<AlbumSummary> albums = groupAlbums(artistTracks);
      final List<Track> looseSongs = artistTracks
          .where(isLooseSingle)
          .toList(growable: false)
        ..sort(_compareTrackTitle);
      final List<Track> allSongs = _orderArtistSongs(albums, looseSongs);
      final String? paletteId = _pickPaletteId(artistTracks);

      return ArtistSummary(
        name: artistName,
        albums: albums,
        looseSongs: looseSongs,
        allSongs: allSongs,
        paletteId: paletteId,
        artworkCachePath: _pickArtworkCachePath(artistTracks),
      );
    }).toList(growable: false);
  }

  /// Groups [tracks] into [AlbumSummary] entries, excluding loose singles.
  static List<AlbumSummary> groupAlbums(List<Track> tracks) {
    final Map<_AlbumKey, List<Track>> grouped = <_AlbumKey, List<Track>>{};

    for (final Track track in tracks) {
      if (isLooseSingle(track)) {
        continue;
      }

      final _AlbumKey key = _AlbumKey(
        artist: _normalizeArtistName(track),
        album: track.album.trim(),
      );
      grouped.putIfAbsent(key, () => <Track>[]).add(track);
    }

    final List<AlbumSummary> albums = grouped.entries.map((
      MapEntry<_AlbumKey, List<Track>> entry,
    ) {
      final List<Track> orderedTracks = List<Track>.of(entry.value)
        ..sort(_compareAlbumTracks);
      final Duration totalDuration = orderedTracks.fold<Duration>(
        Duration.zero,
        (Duration sum, Track item) => sum + item.duration,
      );
      final bool hasArtwork =
          orderedTracks.any((Track item) => item.hasArtwork);

      return AlbumSummary(
        title: entry.key.album,
        artist: entry.key.artist,
        tracks: List<Track>.unmodifiable(orderedTracks),
        paletteId: _pickPaletteId(orderedTracks),
        totalDuration: totalDuration,
        hasArtwork: hasArtwork,
        artworkCachePath: _pickArtworkCachePath(orderedTracks),
      );
    }).toList(growable: false);

    albums.sort(
      (AlbumSummary a, AlbumSummary b) =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );

    return List<AlbumSummary>.unmodifiable(albums);
  }

  /// Returns a sorted copy of [tracks] according to [order].
  static List<Track> sortSongs(List<Track> tracks, SongSortOrder order) {
    final List<Track> sorted = List<Track>.of(tracks);

    switch (order) {
      case SongSortOrder.titleAsc:
        sorted.sort(_compareTrackTitle);
      case SongSortOrder.recentlyAdded:
        sorted.sort((Track a, Track b) {
          final int dateCompare = b.dateAdded.compareTo(a.dateAdded);
          if (dateCompare != 0) {
            return dateCompare;
          }
          return _compareTrackTitle(a, b);
        });
      case SongSortOrder.artist:
        sorted.sort((Track a, Track b) {
          final int artistCompare =
              _compareNamesWithUnknownLast(a.artist, b.artist);
          if (artistCompare != 0) {
            return artistCompare;
          }
          return _compareTrackTitle(a, b);
        });
    }

    return List<Track>.unmodifiable(sorted);
  }

  /// Returns up to [limit] most recently added tracks.
  static List<Track> recentlyAdded(List<Track> tracks, {int limit = 6}) {
    final List<Track> sorted = sortSongs(tracks, SongSortOrder.recentlyAdded);
    return sorted.take(limit).toList(growable: false);
  }

  /// Returns up to [limit] most recently played tracks.
  static List<Track> recentlyPlayed(List<Track> tracks, {int limit = 6}) {
    final List<Track> played = tracks
        .where((Track item) => item.lastPlayedAt != null)
        .toList(growable: false)
      ..sort(
        (Track a, Track b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!),
      );

    return played.take(limit).toList(growable: false);
  }

  /// Orders all songs for an artist: album tracks first, then loose singles.
  static List<Track> _orderArtistSongs(
    List<AlbumSummary> albums,
    List<Track> looseSongs,
  ) {
    final List<Track> combined = <Track>[
      for (final AlbumSummary album in albums) ...album.tracks,
      ...looseSongs,
    ];
    return List<Track>.unmodifiable(combined);
  }

  /// Picks the first available palette ID from [tracks].
  static String? _pickPaletteId(List<Track> tracks) {
    for (final Track track in tracks) {
      if (track.hasArtwork && track.paletteId != null) {
        return track.paletteId;
      }
    }
    return tracks.isNotEmpty ? tracks.first.paletteId : null;
  }

  /// Picks the first available cached artwork path from [tracks].
  static String? _pickArtworkCachePath(List<Track> tracks) {
    for (final Track track in tracks) {
      final String? path = track.artworkCachePath;
      if (track.hasArtwork && path != null && path.isNotEmpty) {
        return path;
      }
    }
    return null;
  }

  /// Compares tracks inside an album by disc number, track number, then title.
  static int _compareAlbumTracks(Track a, Track b) {
    final int discCompare = (a.discNumber ?? 1).compareTo(b.discNumber ?? 1);
    if (discCompare != 0) {
      return discCompare;
    }

    final int trackCompare =
        (a.trackNumber ?? 9999).compareTo(b.trackNumber ?? 9999);
    if (trackCompare != 0) {
      return trackCompare;
    }

    return _compareTrackTitle(a, b);
  }

  /// Case-insensitive track title comparator.
  static int _compareTrackTitle(Track a, Track b) {
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  /// Normalizes [Track.effectiveAlbumArtist], falling back to `'Unknown Artist'`.
  static String _normalizeArtistName(Track track) {
    final String trimmed = track.effectiveAlbumArtist.trim();
    return trimmed.isEmpty ? _unknownArtist : trimmed;
  }

  /// Alphabetical comparator that places `'Unknown Artist'` at the end.
  static int _compareNamesWithUnknownLast(String a, String b) {
    final bool aUnknown = a.toLowerCase() == _unknownArtist.toLowerCase();
    final bool bUnknown = b.toLowerCase() == _unknownArtist.toLowerCase();
    if (aUnknown != bUnknown) {
      return aUnknown ? 1 : -1;
    }
    return a.toLowerCase().compareTo(b.toLowerCase());
  }
}

/// Composite key identifying an album by effective artist and album title.
@immutable
class _AlbumKey {
  /// Creates an [_AlbumKey].
  const _AlbumKey({
    required this.artist,
    required this.album,
  });

  final String artist;
  final String album;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is _AlbumKey &&
        other.artist.toLowerCase() == artist.toLowerCase() &&
        other.album.toLowerCase() == album.toLowerCase();
  }

  @override
  int get hashCode =>
      Object.hash(artist.toLowerCase(), album.toLowerCase());
}
