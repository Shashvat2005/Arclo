import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:flutter/material.dart';

/// A navigation item using the design system with spring interactions.
class SpringNavItem extends StatefulWidget {
  const SpringNavItem({
    super.key,
    required this.page,
    required this.isSelected,
    required this.onTap,
  });

  final NavigationPage page;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<SpringNavItem> createState() => _SpringNavItemState();
}

class _SpringNavItemState extends State<SpringNavItem> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1),
    );

    _scaleAnimation = _controller.drive(
      Tween<double>(begin: 1.0, end: AppMotion.pressScale),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    _animateToPressed();
  }

  void _handleTapUp(TapUpDetails details) {
    _animateToReleased();
    widget.onTap();
  }

  void _handleTapCancel() {
    _animateToReleased();
  }

  void _animateToPressed() {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final pressSpec = AppMotion.press.resolveReduced(reduceMotion);

    if (reduceMotion) {
      _controller.value = 1.0 - (1.0 - AppMotion.pressScale);
      return;
    }

    final springSim = pressSpec.simulation(from: _controller.value, to: AppMotion.pressScale);
    _controller.animateWith(springSim);
  }

  void _animateToReleased() {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final pressSpec = AppMotion.press.resolveReduced(reduceMotion);

    if (reduceMotion) {
      _controller.value = 1.0;
      return;
    }

    final springSim = pressSpec.simulation(from: _controller.value, to: 1.0);
    _controller.animateWith(springSim);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final (icon, label) = _resolveIconAndLabel(widget.page);

    return Semantics(
      button: true,
      selected: widget.isSelected,
      label: label,
      child: GestureDetector(
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        behavior: HitTestBehavior.opaque,
        child: AnimatedBuilder(
          animation: reduceMotion ? _dummyListenable : _controller,
          builder: (context, child) {
            final scale = reduceMotion ? 1.0 : _scaleAnimation.value;
            return Transform.scale(
              scale: scale,
              child: child,
            );
          },
          child: _NavItemContent(
            icon: icon,
            label: label,
            isSelected: widget.isSelected,
            isDark: isDark,
            colors: colors,
          ),
        ),
      ),
    );
  }

  (IconData, String) _resolveIconAndLabel(NavigationPage page) {
    switch (page) {
      case NavigationPage.home:
        return (Icons.home_filled, 'Home');
      case NavigationPage.compass:
        return (Icons.explore_outlined, 'Compass');
      case NavigationPage.trips:
        return (Icons.map_outlined, 'Trips');
      case NavigationPage.settings:
        return (Icons.settings_outlined, 'Settings');
    }
  }
}

class _NavItemContent extends StatelessWidget {
  const _NavItemContent({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.isDark,
    required this.colors,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final bool isDark;
  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    final isSelectedColor = colors.brand;
    final unselectedColor = isDark ? colors.textTertiary : colors.textSecondary;
    final indicatorColor = colors.brand;
    final backgroundColor = isSelected
        ? isDark
            ? colors.brandSoft
            : colors.brandSoft
        : Colors.transparent;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.navBarItemPadding,
        vertical: AppSpacing.navBarInternalVerticalPadding,
      ),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            height: 3,
            width: isSelected ? 24 : 0,
            decoration: BoxDecoration(
              color: indicatorColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 4),
          Icon(
            icon,
            size: isSelected ? 22 : 20,
            color: isSelected ? isSelectedColor : unselectedColor,
          ),
          const SizedBox(height: 2),
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            style: AppTypography.labelSmall.copyWith(
              fontSize: 10,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? isSelectedColor : unselectedColor,
              letterSpacing: 0.2,
            ),
            // The slot is a quarter of the bar now, so a long label shrinks
            // rather than overflowing it.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1),
            ),
          ),
        ],
      ),
    );
  }
}

final _dummyListenable = _DummyListenable();

class _DummyListenable extends ChangeNotifier {
  _DummyListenable();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}