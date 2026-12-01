import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../app/theme/melodica_colors.dart';
import '../../../app/theme/melodica_motion.dart';
import '../../../app/theme/melodica_radii.dart';
import '../../../app/theme/melodica_spacing.dart';
import '../../../app/theme/melodica_typography.dart';
import '../../../core/widgets/pressable_scale.dart';

/// Custom direct-audio URL input bar with paste convenience button, inline
/// validation error feedback, and Download trigger button.
class DownloadUrlInput extends StatelessWidget {
  /// Creates a [DownloadUrlInput].
  const DownloadUrlInput({
    required this.controller,
    required this.focusNode,
    required this.isFocused,
    required this.hasText,
    required this.onChanged,
    required this.onPaste,
    required this.onClear,
    required this.onSubmit,
    super.key,
    this.errorText,
  });

  /// Text controller for the direct-audio URL field.
  final TextEditingController controller;

  /// Focus node tracking active input state.
  final FocusNode focusNode;

  /// Whether [focusNode] currently holds input focus.
  final bool isFocused;

  /// Whether the URL field currently contains non-empty text.
  final bool hasText;

  /// Inline validation error message, or `null` when valid.
  final String? errorText;

  /// Callback invoked as the URL text changes.
  final ValueChanged<String> onChanged;

  /// Callback invoked when the Paste convenience button is tapped.
  final VoidCallback onPaste;

  /// Callback invoked when the Clear button is tapped.
  final VoidCallback onClear;

  /// Callback invoked when Download is triggered or submitted from keyboard.
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final bool hasError = errorText != null;
    final Color borderColor = hasError
        ? colors.error
        : (isFocused ? colors.accent : colors.borderHairline);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AnimatedContainer(
          duration: MelodicaMotion.fast,
          curve: MelodicaMotion.standard,
          decoration: BoxDecoration(
            color: isFocused ? colors.surfaceElevated : colors.surface,
            borderRadius: MelodicaRadii.card,
            border: Border.all(
              color: borderColor,
              width: MelodicaSpacing.hairline,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(left: MelodicaSpacing.md),
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: Icon(
                      Ionicons.linkOutline,
                      size: 18,
                      color: hasError
                          ? colors.error
                          : (isFocused ? colors.accent : colors.textMuted),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  onChanged: onChanged,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  minLines: 1,
                  maxLines: 5,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: MelodicaTypography.bodyLarge.copyWith(
                    color: colors.textPrimary,
                  ),
                  cursorColor: colors.accent,
                  decoration: InputDecoration(
                    filled: false,
                    hintText: 'Paste audio URLs (one per line)',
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
              if (hasText)
                PressableScale(
                  semanticLabel: 'Clear URLs',
                  onTap: onClear,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 40,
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
                ),
              SizedBox(
                height: 44,
                child: Center(
                  child: PressableScale(
                    semanticLabel: 'Paste URLs',
                    onTap: onPaste,
                    child: Container(
                      margin: const EdgeInsets.only(right: MelodicaSpacing.xs),
                      padding: const EdgeInsets.symmetric(
                        horizontal: MelodicaSpacing.sm,
                        vertical: MelodicaSpacing.xs,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceElevated,
                        borderRadius: MelodicaRadii.artwork,
                        border: Border.all(
                          color: colors.borderHairline,
                          width: MelodicaSpacing.hairline,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Ionicons.clipboardOutline,
                            size: 14,
                            color: colors.textSecondary,
                          ),
                          const SizedBox(width: MelodicaSpacing.xxs),
                          Text(
                            'Paste',
                            style: MelodicaTypography.labelMedium.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (hasError) ...<Widget>[
          const SizedBox(height: MelodicaSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  Ionicons.alertCircleOutline,
                  size: 14,
                  color: colors.error,
                ),
              ),
              const SizedBox(width: MelodicaSpacing.xs),
              Expanded(
                child: Text(
                  errorText!,
                  style: MelodicaTypography.bodySmall.copyWith(
                    color: colors.error,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: MelodicaSpacing.sm),
        Align(
          alignment: Alignment.centerRight,
          child: PressableScale(
            semanticLabel: 'Download',
            onTap: onSubmit,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: MelodicaSpacing.md,
                vertical: MelodicaSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: colors.accent,
                borderRadius: MelodicaRadii.pillRadius,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    Ionicons.cloudDownloadOutline,
                    size: 16,
                    color: colors.onAccent,
                  ),
                  const SizedBox(width: MelodicaSpacing.xs),
                  Text(
                    'Download',
                    style: MelodicaTypography.labelMedium.copyWith(
                      color: colors.onAccent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
