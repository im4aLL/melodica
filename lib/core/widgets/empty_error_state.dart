import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';
import 'pressable_scale.dart';

/// Custom empty and error state view with a hairline-framed icon badge,
/// editorial message, and optional action button.
class EmptyErrorState extends StatelessWidget {
  /// Creates an empty or error state view.
  const EmptyErrorState({
    required this.icon,
    required this.title,
    required this.message,
    super.key,
    this.actionLabel,
    this.onAction,
    this.isError = false,
  });

  /// Icon representing the empty or error condition.
  final IconData icon;

  /// Concise headline describing the state.
  final String title;

  /// Explanatory message or recovery instruction.
  final String message;

  /// Optional label for a primary recovery or navigation action.
  final String? actionLabel;

  /// Callback invoked when the optional action button is tapped.
  final VoidCallback? onAction;

  /// Highlights the icon badge with [MelodicaColors.error] when true.
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final Color badgeColor = isError ? colors.error : colors.accent;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.xl,
          vertical: MelodicaSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.12),
                borderRadius: MelodicaRadii.artworkLarge,
                border: Border.all(
                  color: badgeColor.withValues(alpha: 0.35),
                  width: MelodicaSpacing.hairline,
                ),
              ),
              child: Icon(
                icon,
                size: 28,
                color: badgeColor,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: MelodicaTypography.titleLarge.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: MelodicaSpacing.xs),
            Text(
              message,
              textAlign: TextAlign.center,
              style: MelodicaTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: MelodicaSpacing.lg),
              PressableScale(
                onTap: onAction,
                semanticLabel: actionLabel,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: MelodicaSpacing.lg,
                    vertical: MelodicaSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: colors.accentSoft,
                    borderRadius: MelodicaRadii.pillRadius,
                    border: Border.all(
                      color: colors.accent.withValues(alpha: 0.45),
                      width: MelodicaSpacing.hairline,
                    ),
                  ),
                  child: Text(
                    actionLabel!,
                    style: MelodicaTypography.labelMedium.copyWith(
                      color: colors.accent,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
