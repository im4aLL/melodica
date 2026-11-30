import 'package:flutter/material.dart';

import '../../app/shell/melodica_shell_scope.dart';
import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import '../../core/fixtures/mock_fixtures.dart';
import '../../core/models/album_palette.dart';
import '../../core/models/track.dart';
import '../../core/widgets/artwork_frame.dart';
import '../../core/widgets/editorial_header.dart';
import '../../core/widgets/empty_error_state.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/widgets/translucent_surface.dart';
import '../player/mock_playback_controller.dart';

/// Phase 1 Library tab screen displaying mock local tracks and a sample
/// nested album route to verify independent per-tab navigation stacks.
class LibraryTabScreen extends StatelessWidget {
  /// Creates a [LibraryTabScreen].
  const LibraryTabScreen({
    required this.controller,
    required this.onToggleTheme,
    super.key,
  });

  /// Playback controller updated when a track row is tapped.
  final MockPlaybackController controller;

  /// Callback to toggle between dark and light theme modes.
  final VoidCallback onToggleTheme;

  /// Opens a sample nested route inside the Library tab's navigator.
  void _openAlbumDetail(BuildContext context, Track featuredTrack) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext routeContext) {
          return _LibraryAlbumPreviewPage(
            track: featuredTrack,
            controller: controller,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final bool isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final List<Track> tracks = controller.tracks;
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Column(
      children: <Widget>[
        EditorialHeader(
          title: 'Library',
          subtitle: '${tracks.length} local tracks',
          actions: <Widget>[
            PressableScale(
              semanticLabel:
                  isDarkMode ? 'Switch to light mode' : 'Switch to dark mode',
              onTap: onToggleTheme,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.sm,
                  vertical: MelodicaSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: MelodicaRadii.pillRadius,
                  border: Border.all(
                    color: colors.borderHairline,
                    width: MelodicaSpacing.hairline,
                  ),
                ),
                child: Icon(
                  isDarkMode
                      ? Icons.light_mode_rounded
                      : Icons.dark_mode_rounded,
                  size: 18,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: tracks.isEmpty
              ? Padding(
                  padding: EdgeInsets.only(bottom: bottomInset),
                  child: const EmptyErrorState(
                    icon: Icons.library_music_outlined,
                    title: 'No Local Tracks',
                    message:
                        'Add audio files to Music/Melodica to populate your library.',
                  ),
                )
              : ListenableBuilder(
                  listenable: controller,
                  builder: (BuildContext context, Widget? child) {
                    final String? activeTrackId = controller.currentTrack?.id;

                    return ListView.separated(
                      key: const PageStorageKey<String>('library_tab_scroll'),
                      padding: EdgeInsets.fromLTRB(
                        MelodicaSpacing.screenHorizontal,
                        MelodicaSpacing.xs,
                        MelodicaSpacing.screenHorizontal,
                        bottomInset,
                      ),
                      itemCount: tracks.length + 1,
                      separatorBuilder: (BuildContext context, int index) {
                        return const SizedBox(
                          height: MelodicaSpacing.listItemGap,
                        );
                      },
                      itemBuilder: (BuildContext context, int index) {
                        if (index == 0) {
                          final Track featured = tracks.first;

                          return _FeaturedAlbumCard(
                            track: featured,
                            onTap: () => _openAlbumDetail(context, featured),
                          );
                        }

                        final Track track = tracks[index - 1];

                        return _LibraryTrackRow(
                          track: track,
                          isCurrent: track.id == activeTrackId,
                          onTap: () =>
                              controller.playTrack(track, queue: tracks),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Featured album entry card at the top of [LibraryTabScreen].
class _FeaturedAlbumCard extends StatelessWidget {
  /// Creates a [_FeaturedAlbumCard].
  const _FeaturedAlbumCard({
    required this.track,
    required this.onTap,
  });

  final Track track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);

    return PressableScale(
      semanticLabel: 'Open featured album ${track.album}',
      onTap: onTap,
      child: TranslucentSurface(
        tintColor: palette.primaryAccent,
        padding: const EdgeInsets.all(MelodicaSpacing.md),
        child: Row(
          children: <Widget>[
            ArtworkFrame(
              size: 56,
              placeholderTint: palette.primaryAccent,
            ),
            const SizedBox(width: MelodicaSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    track.album,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.titleLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${track.effectiveAlbumArtist} - Inspect album',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.bodyMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Single track row inside [LibraryTabScreen].
class _LibraryTrackRow extends StatelessWidget {
  /// Creates a [_LibraryTrackRow].
  const _LibraryTrackRow({
    required this.track,
    required this.isCurrent,
    required this.onTap,
  });

  final Track track;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);

    return PressableScale(
      semanticLabel: 'Play ${track.title} by ${track.artist}',
      onTap: onTap,
      child: TranslucentSurface(
        tintColor: isCurrent ? palette.primaryAccent : null,
        borderColor: isCurrent ? colors.accent : colors.borderHairline,
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.sm,
          vertical: MelodicaSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            ArtworkFrame(
              size: 46,
              placeholderTint: palette.primaryAccent,
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: isCurrent ? colors.accent : colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${track.artist} - ${track.album}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MelodicaTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: MelodicaSpacing.sm),
            Text(
              track.formattedDuration,
              style: MelodicaTypography.timestamp.copyWith(
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sample nested detail page inside the Library tab's navigation stack.
class _LibraryAlbumPreviewPage extends StatelessWidget {
  /// Creates a [_LibraryAlbumPreviewPage] for [track].
  const _LibraryAlbumPreviewPage({
    required this.track,
    required this.controller,
  });

  final Track track;
  final MockPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final AlbumPalette palette = MockFixtures.paletteById(track.paletteId);
    final List<Track> albumTracks = controller.tracks
        .where((Track item) => item.album == track.album)
        .toList(growable: false);
    final double bottomInset = MelodicaShellScope.bottomInsetOf(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: Column(
        children: <Widget>[
          EditorialHeader(
            title: track.album,
            subtitle: track.effectiveAlbumArtist,
            compact: true,
            leading: PressableScale(
              semanticLabel: 'Back to Library',
              onTap: () => Navigator.of(context).pop(),
              child: Padding(
                padding: const EdgeInsets.all(MelodicaSpacing.xs),
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                MelodicaSpacing.screenHorizontal,
                MelodicaSpacing.sm,
                MelodicaSpacing.screenHorizontal,
                bottomInset,
              ),
              itemCount: albumTracks.length,
              separatorBuilder: (BuildContext context, int index) {
                return const SizedBox(height: MelodicaSpacing.listItemGap);
              },
              itemBuilder: (BuildContext context, int index) {
                final Track item = albumTracks[index];

                return PressableScale(
                  onTap: () => controller.playTrack(item, queue: albumTracks),
                  child: TranslucentSurface(
                    tintColor: palette.primaryAccent,
                    padding: const EdgeInsets.all(MelodicaSpacing.md),
                    child: Row(
                      children: <Widget>[
                        Text(
                          '${index + 1}'.padLeft(2, '0'),
                          style: MelodicaTypography.timestamp.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                        const SizedBox(width: MelodicaSpacing.md),
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MelodicaTypography.titleMedium.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          item.formattedDuration,
                          style: MelodicaTypography.timestamp.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
