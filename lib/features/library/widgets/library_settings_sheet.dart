import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/melodica_bottom_sheet.dart';
import '../../../core/widgets/pressable_scale.dart';
import '../library_models.dart';

/// Opens the Library Settings & Phase 1 Dev State Preview bottom sheet.
Future<void> showLibrarySettingsSheet({
  required BuildContext context,
  required LibraryViewState currentViewState,
  required ValueChanged<LibraryViewState> onSelectViewState,
  required VoidCallback onToggleTheme,
}) {
  final NavigatorState rootNavigator =
      Navigator.of(context, rootNavigator: true);

  return showMelodicaBottomSheet<void>(
    context: rootNavigator.context,
    title: 'Library Settings',
    subtitle: 'Music/Melodica/ - Phase 1 preview controls',
    builder: (BuildContext sheetContext) {
      final MelodicaColors colors = sheetContext.melodicaColors;
      final bool isDarkMode =
          Theme.of(sheetContext).brightness == Brightness.dark;

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Dev State Preview',
            style: MelodicaTypography.labelMedium.copyWith(
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: MelodicaSpacing.xs),
          Wrap(
            spacing: MelodicaSpacing.xs,
            runSpacing: MelodicaSpacing.xs,
            children: LibraryViewState.values.map((LibraryViewState state) {
              final bool isSelected = state == currentViewState;
              return PressableScale(
                semanticLabel: 'Preview ${state.label} state',
                onTap: () {
                  onSelectViewState(state);
                  Navigator.of(sheetContext).pop();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MelodicaSpacing.sm,
                    vertical: MelodicaSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? colors.accent : colors.surface,
                    borderRadius: MelodicaRadii.pillRadius,
                  ),
                  child: Text(
                    state.label,
                    style: MelodicaTypography.labelMedium.copyWith(
                      color: isSelected ? colors.onAccent : colors.textPrimary,
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: MelodicaSpacing.lg),
          PressableScale(
            semanticLabel: 'Toggle appearance theme',
            onTap: () {
              onToggleTheme();
              Navigator.of(sheetContext).pop();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.md,
                vertical: MelodicaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: MelodicaRadii.card,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    isDarkMode
                        ? Ionicons.sunny
                        : Ionicons.moon,
                    size: 20,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: MelodicaSpacing.sm),
                  Expanded(
                    child: Text(
                      isDarkMode ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                      style: MelodicaTypography.titleMedium.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
