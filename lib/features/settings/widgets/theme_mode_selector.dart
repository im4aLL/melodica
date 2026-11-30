import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/pressable_scale.dart';

/// Custom 3-way appearance selector for Dark, Light, and System [ThemeMode].
class ThemeModeSelector extends StatelessWidget {
  /// Creates a [ThemeModeSelector].
  const ThemeModeSelector({
    required this.activeMode,
    required this.onSelectMode,
    super.key,
  });

  /// Currently active [ThemeMode].
  final ThemeMode activeMode;

  /// Callback invoked when the user chooses a new [ThemeMode].
  final ValueChanged<ThemeMode> onSelectMode;

  /// Display options in canonical order (Dark default first).
  static const List<({ThemeMode mode, String label, IconData icon})> _options =
      <({ThemeMode mode, String label, IconData icon})>[
    (mode: ThemeMode.dark, label: 'Dark', icon: Ionicons.moonOutline),
    (mode: ThemeMode.light, label: 'Light', icon: Ionicons.sunnyOutline),
    (
      mode: ThemeMode.system,
      label: 'System',
      icon: Ionicons.phonePortraitOutline,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: MelodicaRadii.card,
        border: Border.all(
          color: colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: Row(
        children: _options.map((
          ({ThemeMode mode, String label, IconData icon}) option,
        ) {
          final bool isSelected = option.mode == activeMode;

          return Expanded(
            child: Semantics(
              selected: isSelected,
              button: true,
              label: '${option.label} theme',
              child: PressableScale(
                key: ValueKey<String>('theme_mode_${option.mode.name}'),
                onTap: () => onSelectMode(option.mode),
                child: AnimatedContainer(
                  duration: MelodicaMotion.fast,
                  curve: MelodicaMotion.standard,
                  padding: const EdgeInsets.symmetric(
                    horizontal: MelodicaSpacing.xs,
                    vertical: MelodicaSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? colors.accent : Colors.transparent,
                    borderRadius: MelodicaRadii.artwork,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        option.icon,
                        size: 16,
                        color: isSelected
                            ? colors.onAccent
                            : colors.textSecondary,
                      ),
                      const SizedBox(width: MelodicaSpacing.xs),
                      Flexible(
                        child: Text(
                          option.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MelodicaTypography.labelMedium.copyWith(
                            color: isSelected
                                ? colors.onAccent
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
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
