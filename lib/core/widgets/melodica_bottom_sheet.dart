import 'package:flutter/material.dart';

import '../../app/theme/melodica_colors.dart';
import '../../app/theme/melodica_radii.dart';
import '../../app/theme/melodica_spacing.dart';
import '../../app/theme/melodica_typography.dart';

/// Displays a Melodica-styled modal bottom sheet wrapped in [MelodicaBottomSheet].
Future<T?> showMelodicaBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  String? subtitle,
  bool isScrollControlled = true,
  bool useSafeArea = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (BuildContext sheetContext) {
      return MelodicaBottomSheet(
        title: title,
        subtitle: subtitle,
        child: builder(sheetContext),
      );
    },
  );
}

/// Custom bottom sheet container with hairline borders, drag handle pill,
/// keyboard inset handling, and optional editorial title/subtitle header.
class MelodicaBottomSheet extends StatelessWidget {
  /// Creates a custom bottom sheet container.
  const MelodicaBottomSheet({
    required this.child,
    super.key,
    this.title,
    this.subtitle,
    this.padding,
  });

  /// Body content of the bottom sheet.
  final Widget child;

  /// Optional sheet title displayed below the drag handle.
  final String? title;

  /// Optional subtitle displayed beneath [title] or below the drag handle.
  final String? subtitle;

  /// Optional inner content padding.
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final EdgeInsetsGeometry resolvedPadding = padding ??
        const EdgeInsets.fromLTRB(
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.sm,
          MelodicaSpacing.screenHorizontal,
          MelodicaSpacing.lg,
        );

    final bool hasHeader = title != null || subtitle != null;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: MelodicaRadii.sheet,
          border: Border.all(
            color: colors.borderHairline,
            width: MelodicaSpacing.hairline,
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: resolvedPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.borderStrong,
                      borderRadius: MelodicaRadii.pillRadius,
                    ),
                  ),
                ),
                if (hasHeader) ...<Widget>[
                  const SizedBox(height: MelodicaSpacing.md),
                  if (title != null)
                    Text(
                      title!,
                      style: MelodicaTypography.headline.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  if (title != null && subtitle != null)
                    const SizedBox(height: MelodicaSpacing.xxs),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: MelodicaTypography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  const SizedBox(height: MelodicaSpacing.md),
                ] else
                  const SizedBox(height: MelodicaSpacing.md),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
