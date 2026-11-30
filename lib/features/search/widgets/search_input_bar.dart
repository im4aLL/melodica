import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/pressable_scale.dart';

/// Custom-styled search input bar with animated focus state and a clear button.
class SearchInputBar extends StatelessWidget {
  /// Creates a [SearchInputBar].
  const SearchInputBar({
    required this.controller,
    required this.focusNode,
    required this.isFocused,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
    super.key,
  });

  /// Text controller for the search query.
  final TextEditingController controller;

  /// Focus node tracking active input state.
  final FocusNode focusNode;

  /// Whether [focusNode] currently holds input focus.
  final bool isFocused;

  /// Whether the current search query is non-empty.
  final bool hasQuery;

  /// Callback invoked as the user types.
  final ValueChanged<String> onChanged;

  /// Callback invoked when the clear button is tapped.
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return AnimatedContainer(
      duration: MelodicaMotion.fast,
      curve: MelodicaMotion.standard,
      decoration: BoxDecoration(
        color: isFocused ? colors.surfaceElevated : colors.surface,
        borderRadius: MelodicaRadii.card,
        border: Border.all(
          color: isFocused ? colors.accent : colors.borderHairline,
          width: MelodicaSpacing.hairline,
        ),
      ),
      child: Row(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(left: MelodicaSpacing.md),
            child: Icon(
              Ionicons.search,
              size: 18,
              color: isFocused ? colors.accent : colors.textMuted,
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: MelodicaTypography.bodyLarge.copyWith(
                color: colors.textPrimary,
              ),
              cursorColor: colors.accent,
              decoration: InputDecoration(
                filled: false,
                hintText: 'Search songs, artists, albums, playlists',
                hintStyle: MelodicaTypography.bodyLarge.copyWith(
                  color: colors.textMuted,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: MelodicaSpacing.sm,
                  vertical: MelodicaSpacing.sm,
                ),
              ),
            ),
          ),
          if (hasQuery)
            PressableScale(
              semanticLabel: 'Clear search',
              onTap: onClear,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: 44,
                  minHeight: 44,
                ),
                child: Align(
                  alignment: Alignment.center,
                  child: Icon(
                    Ionicons.closeCircle,
                    size: 18,
                    color: colors.textMuted,
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: MelodicaSpacing.sm),
        ],
      ),
    );
  }
}
