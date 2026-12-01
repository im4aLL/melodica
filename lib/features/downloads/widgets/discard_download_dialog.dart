import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/download_item.dart';
import '../../../core/widgets/pressable_scale.dart';

/// Displays a confirmation dialog before discarding a staged [item].
///
/// Returns `true` when the user confirms discarding the downloaded file, or
/// `false` if the dialog is cancelled or dismissed.
Future<bool> showDiscardDownloadDialog({
  required BuildContext context,
  required DownloadItem item,
}) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      final MelodicaColors colors = dialogContext.melodicaColors;

      return Dialog(
        backgroundColor: colors.surfaceElevated,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: MelodicaRadii.artworkLarge,
        ),
        child: Padding(
          padding: const EdgeInsets.all(MelodicaSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colors.error.withValues(alpha: 0.14),
                  borderRadius: MelodicaRadii.card,
                ),
                child: Icon(
                  Ionicons.trashOutline,
                  color: colors.error,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.md),
              Text(
                'Discard Download?',
                style: MelodicaTypography.headline.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.xs),
              Text(
                'This will permanently delete "${item.suggestedFileName}" without saving it to your library.',
                style: MelodicaTypography.bodyMedium.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: PressableScale(
                      semanticLabel: 'Cancel discard',
                      onTap: () => Navigator.of(dialogContext).pop(false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: MelodicaSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: MelodicaRadii.pillRadius,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Cancel',
                          style: MelodicaTypography.labelMedium.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: MelodicaSpacing.sm),
                  Expanded(
                    child: PressableScale(
                      semanticLabel: 'Confirm discard',
                      onTap: () => Navigator.of(dialogContext).pop(true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: MelodicaSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.error,
                          borderRadius: MelodicaRadii.pillRadius,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Discard',
                          style: MelodicaTypography.labelMedium.copyWith(
                            color: colors.onError,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  return confirmed ?? false;
}
