import 'package:car_tracker/core/map/map_provider.dart';
import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/design/tokens/blur.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets/liquid_glass_surface.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

typedef _TabForeground = ({Color label, Color icon, Color selectedIcon});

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
    final theme = Theme.of(context);
    final isIOS = theme.platform == TargetPlatform.iOS;
    final map =
        theme.brightness == Brightness.dark &&
            currentPage == NavigationPage.home &&
            !AppBlur.reduceTransparencyOf(context)
        ? MapControlPalette.maybeOf(context)
        : null;
    final foreground = switch (map) {
      MapControlPalette(
        surface: MapSurface.dark,
        foreground: final label,
        foregroundMuted: final icon,
      ) =>
        (label: label, icon: icon, selectedIcon: colors.brand),
      // The existing dark tint still darkens pale tiles and bright imagery.
      // Use full-strength white over the glass and a lighter blue on the pill.
      MapControlPalette(surface: MapSurface.light || MapSurface.imagery) => (
        label: colors.textPrimary,
        icon: colors.textPrimary,
        selectedIcon: colors.brandPressed,
      ),
      null => (
        label: colors.textPrimary,
        icon: colors.textPrimary,
        selectedIcon: colors.brand,
      ),
    };
    final selected = _destinations.indexWhere(
      (entry) => entry.$1 == currentPage,
    );
    void select(int index) => onTap(_destinations[index].$1);

    final padding = MediaQuery.paddingOf(context);
    return Positioned(
      bottom: padding.bottom + AppSpacing.navBarBottomInset,
      left: padding.left + AppSpacing.navBarHorizontalInset,
      right: padding.right + AppSpacing.navBarHorizontalInset,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: LiquidGlassSurface(
            borderRadius: AppRadii.xxxlBR,
            weight: GlassWeight.navigation,
            childProvidesBlur: isIOS,
            child: MediaQuery.removeViewPadding(
              context: context,
              removeLeft: true,
              removeTop: true,
              removeRight: true,
              removeBottom: true,
              child: isIOS
                  ? _cupertinoBar(context, colors, foreground, selected, select)
                  : _materialBar(context, colors, foreground, selected, select),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cupertinoBar(
    BuildContext context,
    AppColorsData colors,
    _TabForeground foreground,
    int selected,
    ValueChanged<int> select,
  ) {
    final theme = CupertinoTheme.of(context);
    return CupertinoTheme(
      data: theme.copyWith(
        textTheme: theme.textTheme.copyWith(
          tabLabelTextStyle: AppTypography.labelSmall,
        ),
      ),
      child: CupertinoTabBar(
        height: AppSpacing.navBarHeight,
        currentIndex: selected,
        onTap: select,
        backgroundColor: AppBlur.reduceTransparencyOf(context)
            ? colors.surfaceBase
            : Colors.transparent,
        activeColor: foreground.label,
        inactiveColor: foreground.label,
        border: const Border(),
        items: [
          for (final (_, label, _, _, icon) in _destinations)
            BottomNavigationBarItem(
              icon: Icon(icon, color: foreground.icon),
              activeIcon: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.brandSoft,
                  borderRadius: AppRadii.pillBR,
                ),
                child: SizedBox(
                  width: 48,
                  height: 34,
                  child: Icon(icon, color: foreground.selectedIcon),
                ),
              ),
              label: label,
            ),
        ],
      ),
    );
  }

  Widget _materialBar(
    BuildContext context,
    AppColorsData colors,
    _TabForeground foreground,
    int selected,
    ValueChanged<int> select,
  ) {
    return NavigationBarTheme(
      data: NavigationBarTheme.of(context).copyWith(
        labelTextStyle: WidgetStatePropertyAll(
          AppTypography.labelSmall.copyWith(color: foreground.label),
        ),
      ),
      child: NavigationBar(
        height: AppSpacing.navBarHeight,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : null,
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.brandSoft,
        selectedIndex: selected,
        onDestinationSelected: select,
        destinations: [
          for (final (_, label, icon, activeIcon, _) in _destinations)
            NavigationDestination(
              icon: Icon(icon, color: foreground.icon),
              selectedIcon: Icon(activeIcon, color: foreground.selectedIcon),
              label: label,
            ),
        ],
      ),
    );
  }
}
