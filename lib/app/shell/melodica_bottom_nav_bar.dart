import 'package:flutter/material.dart';

import '../../core/widgets/pressable_scale.dart';
import '../../core/widgets/translucent_surface.dart';
import '../theme/melodica_colors.dart';
import '../theme/melodica_motion.dart';
import '../theme/melodica_radii.dart';
import '../theme/melodica_spacing.dart';
import '../theme/melodica_typography.dart';
import 'melodica_tab.dart';
import 'melodica_tab_icon.dart';

/// Custom 4-tab bottom navigation bar with bespoke vector icons, active pill
/// styling, and tactile press feedback.
///
/// Replaces stock Material `NavigationBar` to preserve Melodica's flat,
/// translucent, hairline-bordered aesthetic.
class MelodicaBottomNavBar extends StatelessWidget {
  /// Creates a [MelodicaBottomNavBar].
  const MelodicaBottomNavBar({
    required this.activeTab,
    required this.onSelectTab,
    super.key,
  });

  /// Currently selected top-level tab.
  final MelodicaTab activeTab;

  /// Callback invoked when a tab item is tapped.
  final ValueChanged<MelodicaTab> onSelectTab;

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;

    return TranslucentSurface(
      enableBlur: true,
      borderRadius: MelodicaRadii.card,
      padding: const EdgeInsets.symmetric(
        horizontal: MelodicaSpacing.xs,
        vertical: MelodicaSpacing.xs,
      ),
      child: Row(
        children: MelodicaTab.values.map((MelodicaTab tab) {
          final bool isActive = tab == activeTab;

          return Expanded(
            child: _NavBarItem(
              tab: tab,
              isActive: isActive,
              colors: colors,
              onTap: () => onSelectTab(tab),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }
}

/// Individual tab destination button inside [MelodicaBottomNavBar].
class _NavBarItem extends StatelessWidget {
  /// Creates a [_NavBarItem].
  const _NavBarItem({
    required this.tab,
    required this.isActive,
    required this.colors,
    required this.onTap,
  });

  final MelodicaTab tab;
  final bool isActive;
  final MelodicaColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color foreground = isActive ? colors.accent : colors.textMuted;

    return PressableScale(
      semanticLabel: '${tab.label} tab',
      onTap: onTap,
      child: AnimatedContainer(
        duration: MelodicaMotion.fast,
        curve: MelodicaMotion.standard,
        padding: const EdgeInsets.symmetric(
          horizontal: MelodicaSpacing.xs,
          vertical: MelodicaSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: isActive ? colors.accentSoft : Colors.transparent,
          borderRadius: MelodicaRadii.artwork,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MelodicaTabIcon(
              tab: tab,
              color: foreground,
              isActive: isActive,
            ),
            const SizedBox(height: MelodicaSpacing.xxs),
            AnimatedDefaultTextStyle(
              duration: MelodicaMotion.fast,
              curve: MelodicaMotion.standard,
              style: MelodicaTypography.labelSmall.copyWith(
                color: foreground,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              ),
              child: Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
