import 'package:flutter/material.dart';
import 'package:remah/core/l10n/app_strings.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

enum RemahTab { diary, foods, weight, plan, settings }

class RemahBottomBar extends StatelessWidget {
  const RemahBottomBar({
    super.key,
    required this.activeTab,
    required this.onSelect,
  });

  final RemahTab activeTab;
  final ValueChanged<RemahTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: RemahColors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 8, left: 4, right: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _NavItem(
                label: S.tabDiary,
                icon: Icons.menu_book_rounded,
                active: activeTab == RemahTab.diary,
                onTap: () => onSelect(RemahTab.diary),
              ),
              _NavItem(
                label: S.tabFoods,
                icon: Icons.restaurant_menu_rounded,
                active: activeTab == RemahTab.foods,
                onTap: () => onSelect(RemahTab.foods),
              ),
              _NavItem(
                label: S.tabWeight,
                icon: Icons.monitor_weight_outlined,
                active: activeTab == RemahTab.weight,
                onTap: () => onSelect(RemahTab.weight),
              ),
              _NavItem(
                label: S.tabPlan,
                icon: Icons.calendar_today_rounded,
                active: activeTab == RemahTab.plan,
                onTap: () => onSelect(RemahTab.plan),
              ),
              _NavItem(
                label: S.tabSettings,
                icon: Icons.tune_rounded,
                active: activeTab == RemahTab.settings,
                onTap: () => onSelect(RemahTab.settings),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: RemahTapScale(
        onTap: onTap,
        haptic: true,
        scale: 0.92,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedContainer(
              duration: RemahMotion.medium,
              curve: RemahMotion.easeOut,
              padding: EdgeInsets.symmetric(
                horizontal: active ? 18 : 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: active ? RemahColors.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                icon,
                size: 22,
                color: active ? RemahColors.onAccent : RemahColors.onSurface72,
              ),
            ),
            const SizedBox(height: 4),
            AnimatedDefaultTextStyle(
              duration: RemahMotion.fast,
              style: RemahTypography.label.copyWith(
                color: active ? RemahColors.onSurface : RemahColors.onSurface72,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}
