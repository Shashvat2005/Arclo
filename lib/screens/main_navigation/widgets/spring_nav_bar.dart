import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/main_navigation/widgets/spring_nav_item.dart';
import 'package:flutter/material.dart';

/// A navigation bar that floats above content with proper clearance for home indicator and content.
class SpringNavBar extends StatelessWidget {
  const SpringNavBar({
    super.key,
    required this.currentPage,
    required this.onTap,
  });

  final NavigationPage currentPage;
  final ValueChanged<NavigationPage> onTap;

  static const List<NavigationPage> _pageOrder = [
    NavigationPage.home,
    NavigationPage.compass,
    NavigationPage.trips,
    NavigationPage.settings,
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final systemBottomInset = MediaQuery.of(context).padding.bottom;

    // Nav bar floats above the system bottom inset with a small gap.
    // The nav bar's visual surface is positioned at: systemBottomInset + navBarBottomInset
    // The system inset is applied as POSITIONING (bottom margin), NOT as internal padding.
    // This keeps the nav bar's visual surface at a fixed 72px height.
    return Positioned(
      bottom: systemBottomInset + AppSpacing.navBarBottomInset,
      left: AppSpacing.navBarHorizontalInset,
      right: AppSpacing.navBarHorizontalInset,
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        height: AppSpacing.navBarHeight,
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.navBarInternalHorizontalPadding,
          vertical: AppSpacing.navBarInternalVerticalPadding,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
                ? [
                    Colors.white.withValues(alpha: 0.12),
                    const Color(0xFF101827).withValues(alpha: 0.45),
                  ]
                : [
                    Colors.white.withValues(alpha: 0.7),
                    const Color(0xFFBFD8F4).withValues(alpha: 0.12),
                  ],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.15 : 0.5),
          ),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(AppRadii.navBarTop),
            topRight: Radius.circular(AppRadii.navBarTop),
            bottomLeft: Radius.circular(AppRadii.navBarBottom),
            bottomRight: Radius.circular(AppRadii.navBarBottom),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1E3A5F).withValues(alpha: 0.2),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        // Equal shares rather than intrinsic widths: with four destinations
        // the labels no longer fit a narrow phone at their natural size, and
        // an even split keeps the bar symmetrical as items are added.
        child: Row(
          children: _pageOrder.map((page) {
            final isSelected = page == currentPage;
            return Expanded(
              child: SpringNavItem(
                page: page,
                isSelected: isSelected,
                onTap: () => onTap(page),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}