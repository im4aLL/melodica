import 'package:flutter/material.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../library_models.dart';

/// Flat underline tab switcher for Artists, Albums, and Songs.
class LibrarySegmentSwitcher extends StatelessWidget {
  /// Creates a [LibrarySegmentSwitcher].
  const LibrarySegmentSwitcher({
    required this.activeSegment,
    required this.onSelectSegment,
    super.key,
  });

  /// Currently selected Library segment.
  final LibrarySegment activeSegment;

  /// Callback invoked when a segment tab is tapped.
  final ValueChanged<LibrarySegment> onSelectSegment;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
      ),
      child: Row(
        children: LibrarySegment.values.map((LibrarySegment segment) {
          final bool isSelected = segment == activeSegment;
          return Expanded(
            child: PressableScale(
              semanticLabel: 'View ${segment.label}',
              onTap: () => onSelectSegment(segment),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: MelodicaSpacing.sm,
                    ),
                    child: Text(
                      segment.label,
                      style: MelodicaTypography.labelMedium.copyWith(
                        color:
                            isSelected ? colors.textPrimary : colors.textMuted,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: MelodicaMotion.fast,
                    curve: MelodicaMotion.standard,
                    height: 2,
                    color: isSelected ? colors.accent : Colors.transparent,
                  ),
                ],
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}
