import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/fixtures/mock_fixtures.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/translucent_surface.dart';
import '../library_models.dart';

/// Quick-access horizontal strip for Recently Added and Recently Played.
class QuickAccessStrip extends StatelessWidget {
  /// Creates a [QuickAccessStrip].
  const QuickAccessStrip({
    required this.activeFilter,
    required this.tracks,
    required this.activeTrackId,
    required this.onSelectFilter,
    required this.onTapTrack,
    super.key,
  });

  /// Currently selected quick-access filter.
  final QuickAccessFilter activeFilter;

  /// Tracks to display in the horizontal strip.
  final List<Track> tracks;

  /// Active track identifier for highlight styling.
  final String? activeTrackId;

  /// Callback invoked when the user switches between filters.
  final ValueChanged<QuickAccessFilter> onSelectFilter;

  /// Callback invoked when a track card is tapped.
  final ValueChanged<Track> onTapTrack;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: MelodicaSpacing.screenHorizontal,
          ),
          child: Row(
            children: QuickAccessFilter.values.map((QuickAccessFilter filter) {
              final bool isSelected = filter == activeFilter;
              return Padding(
                padding: const EdgeInsets.only(right: MelodicaSpacing.xs),
                child: PressableScale(
                  semanticLabel: 'Show ${filter.label}',
                  onTap: () => onSelectFilter(filter),
                  child: AnimatedContainer(
                    duration: MelodicaMotion.fast,
                    curve: MelodicaMotion.standard,
                    padding: const EdgeInsets.symmetric(
                      horizontal: MelodicaSpacing.sm,
                      vertical: MelodicaSpacing.xxs + 2,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? colors.accentSoft : colors.surface,
                      borderRadius: MelodicaRadii.pillRadius,
                      border: Border.all(
                        color:
                            isSelected ? colors.accent : colors.borderHairline,
                        width: MelodicaSpacing.hairline,
                      ),
                    ),
                    child: Text(
                      filter.label,
                      style: MelodicaTypography.labelMedium.copyWith(
                        color:
                            isSelected ? colors.accent : colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ),
        const SizedBox(height: MelodicaSpacing.sm),
        if (tracks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MelodicaSpacing.screenHorizontal,
            ),
            child: TranslucentSurface(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.md,
                vertical: MelodicaSpacing.sm,
              ),
              child: Text(
                activeFilter == QuickAccessFilter.recentlyPlayed
                    ? 'No recently played tracks yet. Tap any song to start listening.'
                    : 'No recently added tracks found.',
                style: MelodicaTypography.bodySmall.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ),
          )
        else
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.screenHorizontal,
              ),
              itemCount: tracks.length,
              separatorBuilder: (BuildContext context, int index) {
                return const SizedBox(width: MelodicaSpacing.sm);
              },
              itemBuilder: (BuildContext context, int index) {
                final Track track = tracks[index];
                final AlbumPalette palette =
                    MockFixtures.paletteById(track.paletteId);
                final bool isCurrent = track.id == activeTrackId;

                return SizedBox(
                  width: 210,
                  child: PressableScale(
                    semanticLabel: 'Quick play ${track.title}',
                    onTap: () => onTapTrack(track),
                    child: TranslucentSurface(
                      tintColor: isCurrent ? palette.primaryAccent : null,
                      borderColor:
                          isCurrent ? colors.accent : colors.borderHairline,
                      padding: const EdgeInsets.all(MelodicaSpacing.xs),
                      child: Row(
                        children: <Widget>[
                          ArtworkFrame(
                            size: 56,
                            placeholderTint: palette.primaryAccent,
                          ),
                          const SizedBox(width: MelodicaSpacing.sm),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      MelodicaTypography.titleMedium.copyWith(
                                    color: isCurrent
                                        ? colors.accent
                                        : colors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: MelodicaTypography.bodySmall.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
