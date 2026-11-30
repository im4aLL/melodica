import 'package:flutter/material.dart';

import '../models/album_palette.dart';
import '../models/download_item.dart';
import '../models/playback_state.dart';
import '../models/playlist.dart';
import '../models/track.dart';

/// Realistic Phase 1 mock fixtures for Melodica's UI and design system.
abstract final class MockFixtures {
  /// Mock album-art accent palettes for artwork tiles and player accents.
  static const List<AlbumPalette> palettes = <AlbumPalette>[
    AlbumPalette(
      id: 'indigo_nocturne',
      label: 'Electric Violet',
      primaryAccent: Color(0xFF9353F5),
      secondaryTint: Color(0xFF6B2FD9),
      backdropStart: Color(0xFF1F1630),
      backdropEnd: Color(0xFF0E0E0E),
    ),
    AlbumPalette(
      id: 'amber_dusk',
      label: 'Amber Dusk',
      primaryAccent: Color(0xFFE86A33),
      secondaryTint: Color(0xFFC44D1E),
      backdropStart: Color(0xFF2B1810),
      backdropEnd: Color(0xFF0E0E0E),
    ),
    AlbumPalette(
      id: 'emerald_mist',
      label: 'Emerald Mist',
      primaryAccent: Color(0xFF34C77B),
      secondaryTint: Color(0xFF1F8F54),
      backdropStart: Color(0xFF11241B),
      backdropEnd: Color(0xFF0E0E0E),
    ),
    AlbumPalette(
      id: 'crimson_velvet',
      label: 'Vivid Rose',
      primaryAccent: Color(0xFFE84384),
      secondaryTint: Color(0xFFB52B62),
      backdropStart: Color(0xFF29121C),
      backdropEnd: Color(0xFF0E0E0E),
    ),
    AlbumPalette(
      id: 'slate_silver',
      label: 'Neutral Slate',
      primaryAccent: Color(0xFF8C8C8C),
      secondaryTint: Color(0xFF5A5A5A),
      backdropStart: Color(0xFF1C1C1C),
      backdropEnd: Color(0xFF0E0E0E),
    ),
  ];

  /// Looks up a palette by [paletteId], resolving encoded extracted palettes
  /// first and falling back to [palettes.first] when unmapped.
  static AlbumPalette paletteById(String? paletteId) {
    if (paletteId == null) {
      return palettes.first;
    }

    final AlbumPalette? extracted = AlbumPalette.tryParse(paletteId);
    if (extracted != null) {
      return extracted;
    }

    for (final AlbumPalette palette in palettes) {
      if (palette.id == paletteId) {
        return palette;
      }
    }

    return palettes.first;
  }

  /// Mock tracks across varied artists, albums, loose singles, and missing art.
  static final List<Track> tracks = List<Track>.unmodifiable(<Track>[
    Track(
      id: 'trk_01',
      fileName: '01_glass_harbor.flac',
      title: 'Glass Harbor',
      artist: 'Klara Lindqvist',
      albumArtist: 'Klara Lindqvist',
      album: 'Northern Echoes',
      trackNumber: 1,
      discNumber: 1,
      paletteId: 'indigo_nocturne',
      duration: const Duration(minutes: 4, seconds: 18),
      dateAdded: DateTime(2026, 11, 20, 21, 10),
      lastPlayedAt: DateTime(2026, 11, 29, 18, 30),
      playCount: 14,
      isFavorite: true,
      fileSizeBytes: 31457280,
    ),
    Track(
      id: 'trk_02',
      fileName: '02_sodium_lights.flac',
      title: 'Sodium Lights',
      artist: 'Klara Lindqvist',
      albumArtist: 'Klara Lindqvist',
      album: 'Northern Echoes',
      trackNumber: 2,
      discNumber: 1,
      paletteId: 'indigo_nocturne',
      duration: const Duration(minutes: 3, seconds: 42),
      dateAdded: DateTime(2026, 11, 20, 21, 12),
      lastPlayedAt: DateTime(2026, 11, 29, 18, 26),
      playCount: 11,
      isFavorite: false,
      fileSizeBytes: 27262976,
    ),
    Track(
      id: 'trk_03',
      fileName: '03_frost_on_rail.mp3',
      title: 'Frost on Rail (feat. Soren Vale)',
      artist: 'Klara Lindqvist & Soren Vale',
      albumArtist: 'Klara Lindqvist',
      album: 'Northern Echoes',
      trackNumber: 3,
      discNumber: 1,
      paletteId: 'indigo_nocturne',
      duration: const Duration(minutes: 5, seconds: 04),
      dateAdded: DateTime(2026, 11, 20, 21, 15),
      lastPlayedAt: DateTime(2026, 11, 28, 9, 15),
      playCount: 7,
      isFavorite: true,
      fileSizeBytes: 12582912,
    ),
    Track(
      id: 'trk_04',
      fileName: 'klara_midnight_ferry_single.m4a',
      title: 'Midnight Ferry',
      artist: 'Klara Lindqvist',
      album: 'Unknown Album',
      paletteId: 'slate_silver',
      hasArtwork: false,
      duration: const Duration(minutes: 3, seconds: 19),
      dateAdded: DateTime(2026, 11, 25, 14, 0),
      lastPlayedAt: DateTime(2026, 11, 27, 22, 40),
      playCount: 4,
      isFavorite: false,
      fileSizeBytes: 8388608,
    ),
    Track(
      id: 'trk_05',
      fileName: '01_terracotta_sky.mp3',
      title: 'Terracotta Sky',
      artist: 'Mateo Alvarez',
      albumArtist: 'Mateo Alvarez',
      album: 'Desert Telemetry',
      trackNumber: 1,
      discNumber: 1,
      paletteId: 'amber_dusk',
      duration: const Duration(minutes: 4, seconds: 51),
      dateAdded: DateTime(2026, 11, 18, 16, 20),
      lastPlayedAt: DateTime(2026, 11, 29, 12, 05),
      playCount: 19,
      isFavorite: true,
      fileSizeBytes: 11534336,
    ),
    Track(
      id: 'trk_06',
      fileName: '02_canyon_relay.mp3',
      title: 'Canyon Relay',
      artist: 'Mateo Alvarez',
      albumArtist: 'Mateo Alvarez',
      album: 'Desert Telemetry',
      trackNumber: 2,
      discNumber: 1,
      paletteId: 'amber_dusk',
      duration: const Duration(minutes: 3, seconds: 57),
      dateAdded: DateTime(2026, 11, 18, 16, 22),
      playCount: 6,
      isFavorite: false,
      fileSizeBytes: 9437184,
    ),
    Track(
      id: 'trk_07',
      fileName: 'fern_canopy_drift.opus',
      title: 'Canopy Drift',
      artist: 'Aoi Takahashi',
      albumArtist: 'Aoi Takahashi',
      album: 'Moss & Concrete',
      trackNumber: 1,
      discNumber: 1,
      paletteId: 'emerald_mist',
      duration: const Duration(minutes: 6, seconds: 12),
      dateAdded: DateTime(2026, 11, 26, 10, 45),
      lastPlayedAt: DateTime(2026, 11, 29, 8, 10),
      playCount: 9,
      isFavorite: true,
      fileSizeBytes: 10485760,
    ),
    Track(
      id: 'trk_08',
      fileName: 'rain_on_platform_4.ogg',
      title: 'Rain on Platform 4',
      artist: 'Aoi Takahashi',
      albumArtist: 'Aoi Takahashi',
      album: 'Moss & Concrete',
      trackNumber: 2,
      discNumber: 1,
      paletteId: 'emerald_mist',
      duration: const Duration(minutes: 4, seconds: 08),
      dateAdded: DateTime(2026, 11, 26, 10, 47),
      playCount: 3,
      isFavorite: false,
      fileSizeBytes: 7864320,
    ),
    Track(
      id: 'trk_09',
      fileName: 'velvet_static.flac',
      title: 'Velvet Static',
      artist: 'Nadia Vance',
      albumArtist: 'Nadia Vance',
      album: 'Afterglow Sessions',
      trackNumber: 1,
      discNumber: 1,
      paletteId: 'crimson_velvet',
      duration: const Duration(minutes: 3, seconds: 35),
      dateAdded: DateTime(2026, 11, 27, 19, 30),
      lastPlayedAt: DateTime(2026, 11, 28, 23, 50),
      playCount: 12,
      isFavorite: true,
      fileSizeBytes: 25165824,
    ),
    Track(
      id: 'trk_10',
      fileName: 'untitled_tape_demo.wav',
      title: 'untitled_tape_demo',
      artist: 'Unknown Artist',
      album: 'Unknown Album',
      hasArtwork: false,
      paletteId: 'slate_silver',
      duration: const Duration(minutes: 2, seconds: 14),
      dateAdded: DateTime(2026, 11, 28, 11, 0),
      playCount: 1,
      isFavorite: false,
      fileSizeBytes: 23068672,
    ),
  ]);

  /// Mock user playlists and built-in smart lists.
  static final List<Playlist> playlists = List<Playlist>.unmodifiable(<Playlist>[
    Playlist(
      id: 'pl_favorites',
      name: 'Favorites',
      kind: PlaylistKind.favorites,
      trackIds: const <String>[
        'trk_01',
        'trk_03',
        'trk_05',
        'trk_07',
        'trk_09',
      ],
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 29),
    ),
    Playlist(
      id: 'pl_recent_added',
      name: 'Recently Added',
      kind: PlaylistKind.recentlyAdded,
      trackIds: const <String>[
        'trk_10',
        'trk_09',
        'trk_08',
        'trk_07',
        'trk_04',
      ],
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 28),
    ),
    Playlist(
      id: 'pl_recent_played',
      name: 'Recently Played',
      kind: PlaylistKind.recentlyPlayed,
      trackIds: const <String>[
        'trk_01',
        'trk_02',
        'trk_05',
        'trk_07',
        'trk_09',
      ],
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 29),
    ),
    Playlist(
      id: 'pl_late_night',
      name: 'Late Night Drive',
      kind: PlaylistKind.user,
      trackIds: const <String>['trk_01', 'trk_02', 'trk_09', 'trk_04'],
      createdAt: DateTime(2026, 11, 15),
      updatedAt: DateTime(2026, 11, 28),
    ),
    Playlist(
      id: 'pl_focus',
      name: 'Focus & Ambient',
      kind: PlaylistKind.user,
      trackIds: const <String>['trk_07', 'trk_08', 'trk_05', 'trk_06'],
      createdAt: DateTime(2026, 11, 18),
      updatedAt: DateTime(2026, 11, 27),
    ),
  ]);

  /// Mock active playback queue state.
  static const PlaybackQueueState initialPlaybackState = PlaybackQueueState(
    currentTrackId: 'trk_01',
    queueTrackIds: <String>['trk_01', 'trk_02', 'trk_03', 'trk_05', 'trk_09'],
    position: Duration(minutes: 1, seconds: 42),
    isPlaying: true,
    isShuffleEnabled: false,
    repeatMode: PlaybackRepeatMode.all,
  );

  /// Mock downloads covering all 5 lifecycle statuses.
  static final List<DownloadItem> downloads =
      List<DownloadItem>.unmodifiable(<DownloadItem>[
    DownloadItem(
      id: 'dl_01',
      url: 'https://cdn.example.org/audio/aurora_station.flac',
      status: DownloadStatus.downloading,
      suggestedFileName: 'aurora_station.flac',
      title: 'Aurora Station',
      artist: 'Klara Lindqvist',
      album: 'Northern Echoes',
      progress: 0.64,
      bytesReceived: 18432000,
      totalBytes: 28800000,
      createdAt: DateTime(2026, 11, 29, 19, 35),
    ),
    DownloadItem(
      id: 'dl_02',
      url: 'https://cdn.example.org/audio/horizon_pulse.mp3',
      status: DownloadStatus.readyToSave,
      suggestedFileName: 'horizon_pulse.mp3',
      title: 'Horizon Pulse',
      artist: 'Mateo Alvarez',
      album: 'Desert Telemetry',
      progress: 1.0,
      bytesReceived: 9830400,
      totalBytes: 9830400,
      createdAt: DateTime(2026, 11, 29, 19, 20),
    ),
    DownloadItem(
      id: 'dl_03',
      url: 'https://cdn.example.org/audio/velvet_static.flac',
      status: DownloadStatus.saved,
      suggestedFileName: 'velvet_static.flac',
      title: 'Velvet Static',
      artist: 'Nadia Vance',
      album: 'Afterglow Sessions',
      progress: 1.0,
      bytesReceived: 25165824,
      totalBytes: 25165824,
      createdAt: DateTime(2026, 11, 27, 19, 28),
    ),
    DownloadItem(
      id: 'dl_04',
      url: 'https://cdn.example.org/audio/live_bootleg_set.wav',
      status: DownloadStatus.cancelled,
      suggestedFileName: 'live_bootleg_set.wav',
      progress: 0.28,
      bytesReceived: 14155776,
      totalBytes: 50556342,
      createdAt: DateTime(2026, 11, 26, 15, 10),
    ),
    DownloadItem(
      id: 'dl_05',
      url: 'https://example.com/watch?v=not-direct-audio',
      status: DownloadStatus.failed,
      suggestedFileName: 'watch.html',
      progress: 0.0,
      errorMessage:
          'URL returned text/html instead of a direct audio file (.mp3, .m4a, .flac, .ogg, .wav, .opus).',
      createdAt: DateTime(2026, 11, 25, 11, 45),
    ),
  ]);
}
