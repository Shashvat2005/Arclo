import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Uses the native-style destination control for each platform while the shell
/// owns the existing swipe and tab transitions.
class SpringNavBar extends StatelessWidget {
  const SpringNavBar({
    super.key,
    required this.currentPage,
    required this.onTap,
  });

  final NavigationPage currentPage;
  final ValueChanged<NavigationPage> onTap;

  static const _destinations = [
    (
      NavigationPage.home,
      'Home',
      Icons.map_outlined,
      Icons.map,
      CupertinoIcons.map,
    ),
    (
      NavigationPage.compass,
      'Compass',
      Icons.explore_outlined,
      Icons.explore,
      CupertinoIcons.compass,
    ),
    (
      NavigationPage.trips,
      'Trips',
      Icons.route_outlined,
      Icons.route,
      CupertinoIcons.list_bullet,
    ),
    (
      NavigationPage.settings,
      'Settings',
      Icons.settings_outlined,
      Icons.settings,
      CupertinoIcons.settings,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isIOS = Theme.of(context).platform == TargetPlatform.iOS;
    final selected = _destinations.indexWhere(
      (entry) => entry.$1 == currentPage,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    void select(int index) => onTap(_destinations[index].$1);

    if (!isIOS) {
      return Positioned(
        bottom: 0,
        left: 0,
        right: 0,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.borderStrong)),
          ),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: NavigationBar(
              height: AppSpacing.navBarHeight,
              animationDuration: reduceMotion ? Duration.zero : null,
              backgroundColor: colors.surfaceBase,
              elevation: 0,
              surfaceTintColor: Colors.transparent,
              indicatorColor: colors.brandSoft,
              selectedIndex: selected,
              onDestinationSelected: select,
              destinations: [
                for (final (_, label, icon, activeIcon, _) in _destinations)
                  NavigationDestination(
                    icon: Icon(icon, color: colors.textSecondary),
                    selectedIcon: Icon(activeIcon, color: colors.brand),
                    label: label,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final padding = MediaQuery.paddingOf(context);
    return Positioned(
      bottom: padding.bottom + AppSpacing.navBarBottomInset,
      left: padding.left + AppSpacing.navBarHorizontalInset,
      right: padding.right + AppSpacing.navBarHorizontalInset,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: colors.borderStrong),
              borderRadius: AppRadii.lgBR,
            ),
            child: ClipRRect(
              borderRadius: AppRadii.lgBR,
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: CupertinoTabBar(
                  height: AppSpacing.navBarHeight,
                  currentIndex: selected,
                  onTap: select,
                  backgroundColor: colors.surfaceBase,
                  activeColor: colors.brand,
                  inactiveColor: colors.textSecondary,
                  border: const Border(),
                  items: [
                    for (final (_, label, _, _, icon) in _destinations)
                      BottomNavigationBarItem(icon: Icon(icon), label: label),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
