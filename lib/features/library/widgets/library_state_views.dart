import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/empty_error_state.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/translucent_surface.dart';

/// Empty `Music/Melodica/` folder state with folder instructions and a
/// "Download from URL" call-to-action.
class LibraryEmptyFolderView extends StatelessWidget {
  /// Creates a [LibraryEmptyFolderView].
  const LibraryEmptyFolderView({
    required this.onDownloadFromUrl,
    required this.onRescan,
    this.bottomInset = 0,
    super.key,
  });

  /// Callback invoked when "Download from URL" is tapped.
  final VoidCallback onDownloadFromUrl;

  /// Callback invoked when "Rescan Folder" is tapped.
  final VoidCallback onRescan;

  /// Bottom scroll padding so content clears the floating mini-player.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        0,
        MelodicaSpacing.md,
        0,
        bottomInset + MelodicaSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          EmptyErrorState(
            icon: Icons.library_music_outlined,
            title: 'No Local Tracks',
            message:
                'Add .mp3, .m4a, .flac, .ogg, .wav, or .opus files to Music/Melodica/ on your device, then tap Rescan.',
            actionLabel: 'Download from URL',
            onAction: onDownloadFromUrl,
          ),
          const SizedBox(height: MelodicaSpacing.xs),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: MelodicaSpacing.xl,
            ),
            child: TranslucentSurface(
              padding: const EdgeInsets.all(MelodicaSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Folder path',
                    style: MelodicaTypography.labelSmall.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                  const SizedBox(height: MelodicaSpacing.xxs),
                  Text(
                    'Internal Storage / Music / Melodica',
                    style: MelodicaTypography.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: MelodicaSpacing.sm),
                  PressableScale(
                    semanticLabel: 'Rescan Folder',
                    onTap: onRescan,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: MelodicaSpacing.md,
                        vertical: MelodicaSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: MelodicaRadii.pillRadius,
                        border: Border.all(
                          color: colors.borderHairline,
                          width: MelodicaSpacing.hairline,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.refresh_rounded,
                            size: 16,
                            color: colors.textPrimary,
                          ),
                          const SizedBox(width: MelodicaSpacing.xs),
                          Text(
                            'Rescan Folder',
                            style: MelodicaTypography.labelMedium.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Permission Needed and Permanently Denied explanation screen UI.
class LibraryPermissionView extends StatelessWidget {
  /// Creates a [LibraryPermissionView].
  const LibraryPermissionView({
    required this.isPermanentlyDenied,
    required this.onPrimaryAction,
    this.bottomInset = 0,
    super.key,
  });

  /// Whether Android audio/storage permission was permanently denied.
  final bool isPermanentlyDenied;

  /// Callback invoked when the primary permission or settings CTA is tapped.
  final VoidCallback onPrimaryAction;

  /// Bottom scroll padding so content clears the floating mini-player.
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        0,
        MelodicaSpacing.md,
        0,
        bottomInset + MelodicaSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          EmptyErrorState(
            icon: isPermanentlyDenied
                ? Icons.block_rounded
                : Icons.folder_shared_outlined,
            title: isPermanentlyDenied
                ? 'Permission Permanently Denied'
                : 'Audio Access Needed',
            message: isPermanentlyDenied
                ? 'Melodica cannot scan Music/Melodica/ without audio permission. Enable it in Android App Settings to browse your local tracks.'
                : 'Melodica needs read access to your device audio library so it can discover and play files in Music/Melodica/.',
            actionLabel: isPermanentlyDenied
                ? 'Open App Settings'
                : 'Grant Audio Access',
            onAction: onPrimaryAction,
            isError: isPermanentlyDenied,
          ),
          if (isPermanentlyDenied)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.xl,
              ),
              child: TranslucentSurface(
                padding: const EdgeInsets.all(MelodicaSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'How to enable access',
                      style: MelodicaTypography.labelMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: MelodicaSpacing.xs),
                    Text(
                      '1. Tap Open App Settings above.\n'
                      '2. Select Permissions -> Music and audio.\n'
                      '3. Choose Allow, then return to Melodica.',
                      style: MelodicaTypography.bodySmall.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
