import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';

/// Custom editorial screen header that replaces stock Material [AppBar].
///
/// Renders a clean, generous typographic title with optional [subtitle],
/// [leading] navigation control, and [actions] aligned to the trailing edge.
class EditorialHeader extends StatelessWidget {
  /// Creates an editorial header for a Melodica screen.
  const EditorialHeader({
    required this.title,
    super.key,
    this.subtitle,
    this.leading,
    this.actions = const <Widget>[],
    this.compact = false,
    this.includeTopSafeArea = true,
    this.padding,
  });

  /// Primary screen or section title.
  final String title;

  /// Optional secondary metadata shown below [title].
  final String? subtitle;

  /// Optional leading widget (for example, a back button on detail screens).
  final Widget? leading;

  /// Optional trailing action widgets.
  final List<Widget> actions;

  /// Uses [MelodicaTypography.displayMedium] when true instead of
  /// [MelodicaTypography.displayLarge].
  final bool compact;

  /// Whether to pad for the top system status bar.
  final bool includeTopSafeArea;

  /// Optional custom outer padding.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final TextStyle titleStyle = (compact
            ? MelodicaTypography.displayMedium
            : MelodicaTypography.displayLarge)
        .copyWith(color: colors.textPrimary);

    final EdgeInsetsGeometry resolvedPadding = padding ??
        const EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.md,
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.md,
        );

    final Widget content = Padding(
      padding: resolvedPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (leading != null) ...<Widget>[
            leading!,
            const SizedBox(width: MelodicaSpacing.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: titleStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: MelodicaSpacing.xxs),
                  Text(
                    subtitle!,
                    style: MelodicaTypography.bodyMedium.copyWith(
                      color: colors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (actions.isNotEmpty) ...<Widget>[
            const SizedBox(width: MelodicaSpacing.sm),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: actions,
            ),
          ],
        ],
      ),
    );

    if (!includeTopSafeArea) {
      return content;
    }

    return SafeArea(
      bottom: false,
      child: content,
    );
  }
}
