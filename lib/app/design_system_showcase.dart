import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../core/fixtures/mock_fixtures.dart';
import '../core/models/album_palette.dart';
import '../core/models/track.dart';
import '../core/widgets/artwork_frame.dart';
import '../core/widgets/editorial_header.dart';
import '../core/widgets/empty_error_state.dart';
import '../core/widgets/melodica_bottom_sheet.dart';
import '../core/widgets/pressable_scale.dart';
import '../core/widgets/translucent_surface.dart';
import 'theme/melodica_colors.dart';
import 'theme/melodica_radii.dart';
import 'theme/melodica_spacing.dart';
import 'theme/melodica_typography.dart';

/// Interactive visual showcase of Melodica's design tokens and UI primitives.
///
/// Serves as the bootstrap landing screen until the 4-tab app shell is wired.
class DesignSystemShowcase extends StatelessWidget {
  /// Creates the design system showcase screen.
  const DesignSystemShowcase({
    required this.isDarkMode,
    required this.onToggleTheme,
    required this.selectedPalette,
    required this.onSelectPalette,
    super.key,
  });

  /// Whether the active theme is dark mode.
  final bool isDarkMode;

  /// Callback to toggle between dark and light themes.
  final VoidCallback onToggleTheme;

  /// Currently selected album-art accent palette.
  final AlbumPalette selectedPalette;

  /// Callback invoked when a palette chip is tapped.
  final ValueChanged<AlbumPalette> onSelectPalette;

  @override
  Widget build(BuildContext context) {
    final Track featuredTrack = MockFixtures.tracks.first;
    final Track missingArtTrack = MockFixtures.tracks.firstWhere(
      (Track track) => !track.hasArtwork,
    );

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: EditorialHeader(
              title: 'Melodica',
              subtitle: 'Atmospheric local-first design system',
              actions: <Widget>[
                _ThemeTogglePill(
                  isDarkMode: isDarkMode,
                  onToggle: onToggleTheme,
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(
              horizontal: MelodicaSpacing.screenHorizontal,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate(<Widget>[
                _PaletteSelector(
                  selectedPalette: selectedPalette,
                  onSelectPalette: onSelectPalette,
                ),
                const SizedBox(height: MelodicaSpacing.sectionGap),
                _TrackShowcaseSection(
                  featuredTrack: featuredTrack,
                  missingArtTrack: missingArtTrack,
                  accentColor: selectedPalette.primaryAccent,
                ),
                const SizedBox(height: MelodicaSpacing.lg),
                _BottomSheetPreviewButton(
                  onTap: () => _openPreviewSheet(context),
                ),
                const SizedBox(height: MelodicaSpacing.sectionGap),
                TranslucentSurface(
                  padding: const EdgeInsets.symmetric(
                    vertical: MelodicaSpacing.md,
                  ),
                  child: EmptyErrorState(
                    icon: Ionicons.discOutline,
                    title: 'Music/Melodica is Ready',
                    message:
                        '${MockFixtures.tracks.length} mock tracks, '
                        '${MockFixtures.playlists.length} playlists, and '
                        '${MockFixtures.downloads.length} download states loaded.',
                  ),
                ),
                const SizedBox(height: MelodicaSpacing.xxl),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens a modal preview of [MelodicaBottomSheet].
  void _openPreviewSheet(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    showMelodicaBottomSheet<void>(
      context: context,
      title: 'Custom Sheet Primitive',
      subtitle: 'Hairline borders, drag pill, and zero Material elevation.',
      builder: (BuildContext sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Mock Queue (${MockFixtures.initialPlaybackState.queueTrackIds.length} tracks)',
              style: MelodicaTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.md),
            PressableScale(
              onTap: () => Navigator.of(sheetContext).pop(),
              semanticLabel: 'Close preview sheet',
              child: TranslucentSurface(
                padding: const EdgeInsets.symmetric(
                  vertical: MelodicaSpacing.sm,
                ),
                child: Center(
                  child: Text(
                    'Dismiss',
                    style: MelodicaTypography.labelMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Pill button in the header for switching between Dark and Light themes.
class _ThemeTogglePill extends StatelessWidget {
  /// Creates a theme toggle pill button.
  const _ThemeTogglePill({
    required this.isDarkMode,
    required this.onToggle,
  });

  final bool isDarkMode;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PressableScale(
      onTap: onToggle,
      semanticLabel:
          isDarkMode ? 'Switch to light theme' : 'Switch to dark theme',
      child: TranslucentSurface(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.sm,
          vertical: MelodicaSpacing.xs,
        ),
        borderRadius: MelodicaRadii.pillRadius,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              isDarkMode ? Ionicons.sunny : Ionicons.moon,
              size: 16,
              color: colors.accent,
            ),
            const SizedBox(width: MelodicaSpacing.xxs),
            Text(
              isDarkMode ? 'Light' : 'Dark',
              style: MelodicaTypography.labelMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive wrap of mock album-art accent palette chips.
class _PaletteSelector extends StatelessWidget {
  /// Creates a palette selector section.
  const _PaletteSelector({
    required this.selectedPalette,
    required this.onSelectPalette,
  });

  final AlbumPalette selectedPalette;
  final ValueChanged<AlbumPalette> onSelectPalette;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'DYNAMIC ARTWORK PALETTES',
          style: MelodicaTypography.labelSmall.copyWith(
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: MelodicaSpacing.xs),
        Wrap(
          spacing: MelodicaSpacing.xs,
          runSpacing: MelodicaSpacing.xs,
          children: MockFixtures.palettes.map((AlbumPalette palette) {
            final bool isSelected = palette.id == selectedPalette.id;

            return PressableScale(
              onTap: () => onSelectPalette(palette),
              semanticLabel: 'Select ${palette.label} palette',
              child: TranslucentSurface(
                tintColor: isSelected ? palette.primaryAccent : null,
                borderColor:
                    isSelected ? colors.accent : colors.borderHairline,
                borderRadius: MelodicaRadii.pillRadius,
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.sm,
                  vertical: MelodicaSpacing.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: palette.primaryAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: MelodicaSpacing.xs),
                    Text(
                      palette.label,
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: isSelected
                            ? colors.textPrimary
                            : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

/// Showcases tinted surface cards, artwork frames, and tabular timestamps.
class _TrackShowcaseSection extends StatelessWidget {
  /// Creates the track showcase section.
  const _TrackShowcaseSection({
    required this.featuredTrack,
    required this.missingArtTrack,
    required this.accentColor,
  });

  final Track featuredTrack;
  final Track missingArtTrack;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final String elapsedFormatted = Track.formatDuration(
      MockFixtures.initialPlaybackState.position,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'SURFACE & ARTWORK PRIMITIVES',
          style: MelodicaTypography.labelSmall.copyWith(
            color: colors.textMuted,
          ),
        ),
        const SizedBox(height: MelodicaSpacing.xs),
        TranslucentSurface(
          tintColor: accentColor,
          padding: const EdgeInsets.all(MelodicaSpacing.md),
          child: Row(
            children: <Widget>[
              ArtworkFrame(
                size: 72,
                borderRadius: MelodicaRadii.card,
                placeholderTint: accentColor,
              ),
              const SizedBox(width: MelodicaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      featuredTrack.title,
                      style: MelodicaTypography.titleLarge.copyWith(
                        color: colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: MelodicaSpacing.xxs),
                    Text(
                      '${featuredTrack.artist} - ${featuredTrack.album}',
                      style: MelodicaTypography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: MelodicaSpacing.xs),
                    Text(
                      '$elapsedFormatted / ${featuredTrack.formattedDuration}',
                      style: MelodicaTypography.timestamp.copyWith(
                        color: colors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: MelodicaSpacing.sm),
        TranslucentSurface(
          padding: const EdgeInsets.all(MelodicaSpacing.md),
          child: Row(
            children: <Widget>[
              const ArtworkFrame(size: 52),
              const SizedBox(width: MelodicaSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      missingArtTrack.title,
                      style: MelodicaTypography.titleMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      '${missingArtTrack.artist} - Missing Artwork',
                      style: MelodicaTypography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                missingArtTrack.formattedDuration,
                style: MelodicaTypography.timestamp.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Full-width action pill that opens the custom bottom sheet preview.
class _BottomSheetPreviewButton extends StatelessWidget {
  /// Creates a button to trigger the custom bottom sheet preview.
  const _BottomSheetPreviewButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return PressableScale(
      onTap: onTap,
      semanticLabel: 'Preview custom bottom sheet',
      child: TranslucentSurface(
        tintColor: colors.accent,
        borderColor: colors.accent.withValues(alpha: 0.45),
        padding: const EdgeInsets.symmetric(
          vertical: MelodicaSpacing.md,
        ),
        child: Center(
          child: Text(
            'Open Custom Bottom Sheet',
            style: MelodicaTypography.labelMedium.copyWith(
              color: colors.accent,
            ),
          ),
        ),
      ),
    );
  }
}
