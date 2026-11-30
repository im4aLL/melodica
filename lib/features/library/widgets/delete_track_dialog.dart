import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/pressable_scale.dart';

/// Displays the confirmation dialog before deleting [track] from the device.
Future<void> showDeleteTrackDialog({
  required BuildContext context,
  required Track track,
  required VoidCallback onConfirmDelete,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      final MelodicaColors colors = dialogContext.melodicaColors;

      return Dialog(
        backgroundColor: colors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: MelodicaRadii.artworkLarge,
          side: BorderSide(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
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
                  border: Border.all(
                    color: colors.error.withValues(alpha: 0.35),
                    width: MelodicaSpacing.hairline,
                  ),
                ),
                child: Icon(
                  Icons.delete_outline_rounded,
                  color: colors.error,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.md),
              Text(
                'Delete from Device?',
                style: MelodicaTypography.headline.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.xs),
              Text(
                'This will permanently remove "${track.fileName}" from Music/Melodica/ on your device.',
                style: MelodicaTypography.bodyMedium.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: MelodicaSpacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: PressableScale(
                      semanticLabel: 'Cancel delete',
                      onTap: () => Navigator.of(dialogContext).pop(),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          vertical: MelodicaSpacing.sm,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: MelodicaRadii.pillRadius,
                          border: Border.all(
                            color: colors.borderHairline,
                            width: MelodicaSpacing.hairline,
                          ),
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
                      semanticLabel: 'Confirm delete',
                      onTap: () {
                        Navigator.of(dialogContext).pop();
                        onConfirmDelete();
                      },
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
                          'Delete',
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
}
