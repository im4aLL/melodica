import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/empty_error_state.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../../../core/widgets/translucent_surface.dart';

/// Empty `Music/Melodica/` folder state with folder instructions, an
/// "Add songs from local" importer action, and a "Download from URL" CTA.
class LibraryEmptyFolderView extends StatelessWidget {
  /// Creates a [LibraryEmptyFolderView].
  const LibraryEmptyFolderView({
    required this.onDownloadFromUrl,
    required this.onRescan,
    this.onAddFromLocal,
    this.isImporting = false,
    this.bottomInset = 0,
    super.key,
  });

  /// Callback invoked when "Download from URL" is tapped.
  final VoidCallback onDownloadFromUrl;

  /// Callback invoked when "Rescan Folder" is tapped.
  final VoidCallback onRescan;

  /// Optional callback invoked when "Add songs from local" is tapped.
  final VoidCallback? onAddFromLocal;

  /// Whether a local audio import is currently copying files.
  final bool isImporting;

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
            icon: Ionicons.discOutline,
            title: 'No Local Tracks',
            message:
                'Import audio files from your device or add .mp3, .m4a, .flac, .ogg, .wav, or .opus files to Music/Melodica/.',
            actionLabel: onAddFromLocal != null
                ? (isImporting ? 'Importing...' : 'Add songs from local')
                : 'Download from URL',
            onAction: onAddFromLocal != null
                ? (isImporting ? null : onAddFromLocal)
                : onDownloadFromUrl,
          ),
          if (onAddFromLocal != null) ...<Widget>[
            PressableScale(
              semanticLabel: 'Download from URL',
              onTap: onDownloadFromUrl,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.lg,
                  vertical: MelodicaSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: MelodicaRadii.pillRadius,
                  border: Border.all(color: colors.borderHairline),
                ),
                child: Text(
                  'Download from URL',
                  style: MelodicaTypography.labelMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: MelodicaSpacing.md),
          ] else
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
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Ionicons.refresh,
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
                ? Ionicons.ban
                : Ionicons.folderOpenOutline,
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
