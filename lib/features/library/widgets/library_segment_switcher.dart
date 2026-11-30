import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../library_models.dart';

/// Custom pill segmented control switching between Artists, Albums, and Songs.
class LibrarySegmentSwitcher extends StatelessWidget {
  /// Creates a [LibrarySegmentSwitcher].
  const LibrarySegmentSwitcher({
    required this.activeSegment,
    required this.onSelectSegment,
    super.key,
  });

  /// Currently selected Library segment.
  final LibrarySegment activeSegment;

  /// Callback invoked when a segment pill is tapped.
  final ValueChanged<LibrarySegment> onSelectSegment;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Container(
      padding: const EdgeInsets.all(MelodicaSpacing.xxs),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: MelodicaRadii.pillRadius,
        border: Border.all(
          color: colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: Row(
        children: LibrarySegment.values.map((LibrarySegment segment) {
          final bool isSelected = segment == activeSegment;
          return Expanded(
            child: PressableScale(
              semanticLabel: 'View ${segment.label}',
              onTap: () => onSelectSegment(segment),
              child: AnimatedContainer(
                duration: MelodicaMotion.fast,
                curve: MelodicaMotion.standard,
                padding: const EdgeInsets.symmetric(
                  vertical: MelodicaSpacing.xs + 2,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? colors.accentSoft : Colors.transparent,
                  borderRadius: MelodicaRadii.pillRadius,
                  border: isSelected
                      ? Border.all(
                          color: colors.accent.withValues(alpha: 0.45),
                          width: MelodicaSpacing.hairline,
                        )
                      : null,
                ),
                alignment: Alignment.center,
                child: Text(
                  segment.label,
                  style: MelodicaTypography.labelMedium.copyWith(
                    color: isSelected ? colors.accent : colors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}
