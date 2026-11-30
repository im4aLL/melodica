import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/album_palette.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/artwork_frame.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../mock_playback_controller.dart';

/// Opens the Phase 1 Now Playing placeholder modal sheet.
///
/// Full atmospheric Now Playing controls and queue interactions arrive in
/// Ticket 04; this modal verifies the tap and swipe-up transition from
/// [MiniPlayer].
Future<void> showNowPlayingPlaceholderSheet({
  required BuildContext context,
  required MockPlaybackController controller,
}) {
  return showMelodicaBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) {
      return NowPlayingPlaceholderSheet(controller: controller);
    },
  );
}

/// Placeholder modal body for the Now Playing sheet wired to [controller].
class NowPlayingPlaceholderSheet extends StatelessWidget {
  /// Creates a [NowPlayingPlaceholderSheet].
  const NowPlayingPlaceholderSheet({
    required this.controller,
    super.key,
  });

  /// Playback controller driving the displayed track and transport state.
  final MockPlaybackController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? child) {
        final MelodicaColors colors = context.melodicaColors;
        final Track? track = controller.currentTrack;
        final AlbumPalette palette = controller.currentPalette;
        final bool isPlaying = controller.state.isPlaying;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MelodicaSpacing.sm,
                    vertical: MelodicaSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: MelodicaRadii.pillRadius,
                    border: Border.all(
                      color: colors.borderHairline,
                      width: MelodicaSpacing.hairline,
                    ),
                  ),
                  child: Text(
                    'NOW PLAYING',
                    style: MelodicaTypography.labelSmall.copyWith(
                      color: colors.accent,
                    ),
                  ),
                ),
                const Spacer(),
                PressableScale(
                  semanticLabel: 'Close Now Playing',
                  onTap: () => Navigator.of(context).pop(),
                  child: Padding(
                    padding: const EdgeInsets.all(MelodicaSpacing.xs),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: colors.textSecondary,
                      size: 24,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: MelodicaSpacing.lg),
            Center(
              child: ArtworkFrame(
                size: 164,
                borderRadius: MelodicaRadii.artworkLarge,
                placeholderTint: palette.primaryAccent,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.lg),
            Text(
              track?.title ?? 'Nothing Playing',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MelodicaTypography.displayMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.xxs),
            Text(
              track == null
                  ? 'Select a track from your library'
                  : '${track.artist} - ${track.album}',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MelodicaTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.md),
            ClipRRect(
              borderRadius: MelodicaRadii.pillRadius,
              child: LinearProgressIndicator(
                value: controller.progress,
                minHeight: 3,
                backgroundColor: colors.borderHairline,
                valueColor: AlwaysStoppedAnimation<Color>(colors.accent),
              ),
            ),
            const SizedBox(height: MelodicaSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  Track.formatDuration(controller.state.position),
                  style: MelodicaTypography.timestamp.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                Text(
                  track?.formattedDuration ?? '0:00',
                  style: MelodicaTypography.timestamp.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: MelodicaSpacing.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                PressableScale(
                  semanticLabel: 'Previous track',
                  onTap: controller.previousTrack,
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.skip_previous_rounded,
                      size: 30,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: MelodicaSpacing.lg),
                PressableScale(
                  semanticLabel: isPlaying ? 'Pause' : 'Play',
                  onTap: controller.togglePlayPause,
                  child: Container(
                    width: 60,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 32,
                      color: colors.onAccent,
                    ),
                  ),
                ),
                const SizedBox(width: MelodicaSpacing.lg),
                PressableScale(
                  semanticLabel: 'Next track',
                  onTap: controller.nextTrack,
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.skip_next_rounded,
                      size: 30,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
