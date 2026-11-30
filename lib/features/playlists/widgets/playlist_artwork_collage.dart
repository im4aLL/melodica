import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';

/// Displays a playlist cover artwork collage or smart-list placeholder badge.
class PlaylistArtworkCollage extends StatelessWidget {
  /// Creates a [PlaylistArtworkCollage].
  const PlaylistArtworkCollage({
    required this.playlist,
    required this.tracks,
    this.size = 108,
    this.borderRadius = MelodicaRadii.artworkLarge,
    super.key,
  });

  /// Playlist whose cover is rendered.
  final Playlist playlist;

  /// Resolved tracks belonging to [playlist].
  final List<Track> tracks;

  /// Square dimension of the collage container.
  final double size;

  /// Corner radius applied to the outer artwork container.
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    if (playlist.isSmartList) {
      return _buildSmartListArtwork(context);
    }

    if (tracks.isEmpty) {
      return ArtworkFrame(
        size: size,
        borderRadius: borderRadius,
        placeholderIcon: Ionicons.musicalNotesOutline,
      );
    }

    if (tracks.length == 1) {
      final AlbumPalette palette =
          MockFixtures.paletteById(tracks.first.paletteId);
      return ArtworkFrame(
        size: size,
        artworkCachePath: tracks.first.artworkCachePath,
        borderRadius: borderRadius,
        placeholderTint: palette.primaryAccent,
        placeholderIcon: Ionicons.musicalNote,
      );
    }

    return _buildFourTileCollage(context);
  }

  /// Builds the icon-led artwork tile for a built-in smart list.
  Widget _buildSmartListArtwork(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final (IconData icon, Color tint) = switch (playlist.kind) {
      PlaylistKind.favorites => (Ionicons.heart, colors.accent),
      PlaylistKind.recentlyAdded => (Ionicons.sparkles, const Color(0xFF4C8DFF)),
      PlaylistKind.recentlyPlayed => (
          Ionicons.timeOutline,
          const Color(0xFF38B89A),
        ),
      PlaylistKind.user => (Ionicons.musicalNotesOutline, colors.accent),
    };

    return ArtworkFrame(
      size: size,
      borderRadius: borderRadius,
      placeholderTint: tint,
      placeholderIcon: icon,
    );
  }

  /// Builds a 2x2 grid collage from up to the first 4 tracks in [tracks].
  Widget _buildFourTileCollage(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final List<Track> sample = tracks.take(4).toList(growable: false);
    final double cellSize = size / 2;

    Widget buildTile(int index) {
      if (index >= sample.length) {
        return Expanded(
          child: Container(
            color: colors.surface,
            alignment: Alignment.center,
            child: Icon(
              Ionicons.musicalNoteOutline,
              size: (cellSize * 0.36).clamp(12.0, 24.0),
              color: colors.textMuted,
            ),
          ),
        );
      }

      final Track track = sample[index];
      final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);

      return Expanded(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return ArtworkFrame(
              size: constraints.maxWidth,
              artworkCachePath: track.artworkCachePath,
              borderRadius: BorderRadius.zero,
              placeholderTint: palette.primaryAccent,
              placeholderIcon: Ionicons.musicalNote,
            );
          },
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(
          color: colors.borderHairline,
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Column(
          children: <Widget>[
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  buildTile(0),
                  buildTile(1),
                ],
              ),
            ),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  buildTile(2),
                  buildTile(3),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
