import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class AnimatedNavigation extends StatefulWidget {
  const AnimatedNavigation({
    super.key,
    required this.currentPage,
    this.onPageChanged,
  });

  final NavigationPage currentPage;
  final ValueChanged<NavigationPage>? onPageChanged;

  @override
  State<AnimatedNavigation> createState() => _AnimatedNavigationState();
}

class _AnimatedNavigationState extends State<AnimatedNavigation>
    with SingleTickerProviderStateMixin {
  late PageController _pageController;
  late int _currentIndex;

  static const List<NavigationPage> _pages = [
    NavigationPage.settings,
    NavigationPage.trips,
    NavigationPage.home,
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = _pages.indexOf(widget.currentPage);
    _pageController = PageController(
      initialPage: _currentIndex,
      viewportFraction: 1.0,
    );
  }

  @override
  void didUpdateWidget(AnimatedNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentPage != widget.currentPage) {
      final newIndex = _pages.indexOf(widget.currentPage);
      if (newIndex != _currentIndex) {
        _currentIndex = newIndex;
        _pageController.animateToPage(
          _currentIndex,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    if (index != _currentIndex) {
      _currentIndex = index;
      widget.onPageChanged?.call(_pages[index]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final isDark = themeProvider.isDarkMode;

    return SizedBox(
      height: 80,
      child: PageView.builder(
        controller: _pageController,
        onPageChanged: _onPageChanged,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: _pages.length,
        itemBuilder: (context, index) {
          final page = _pages[index];
          final isSelected = index == _currentIndex;
          return _NavigationPageItem(
            page: page,
            isSelected: isSelected,
            isDark: isDark,
            onTap: () {
              _pageController.animateToPage(
                index,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeInOutCubic,
              );
            },
          );
        },
      ),
    );
  }
}

class _NavigationPageItem extends StatelessWidget {
  const _NavigationPageItem({
    required this.page,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  final NavigationPage page;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = isSelected
        ? const Color(0xFF2563EB)
        : isDark
        ? Colors.grey[500]
        : const Color(0xFF94A3B8);

    final (icon, label) = switch (page) {
      NavigationPage.home => (Icons.home_filled, 'Home'),
      NavigationPage.trips => (Icons.map_outlined, 'Trips'),
      NavigationPage.settings => (Icons.settings_outlined, 'Settings'),
    };

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark
                    ? const Color(0xFF2563EB).withValues(alpha: 0.15)
                    : const Color(0xFF2563EB).withValues(alpha: 0.08))
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              height: 3,
              width: isSelected ? 24 : 0,
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 5),
            Icon(icon, size: 22, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AnimatedNavigationWrapper extends StatefulWidget {
  const AnimatedNavigationWrapper({super.key});

  @override
  State<AnimatedNavigationWrapper> createState() =>
      _AnimatedNavigationWrapperState();
}

class _AnimatedNavigationWrapperState extends State<AnimatedNavigationWrapper> {
  NavigationPage _currentPage = NavigationPage.home;

  late final PageController _pageController;

  static const List<NavigationPage> _pageOrder = [
    NavigationPage.settings,
    NavigationPage.trips,
    NavigationPage.home,
  ];

  static final List<Widget> _screens = [
    const SettingsScreen(),
    const TripHistoryScreen(),
    const HomeScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _currentPage = NavigationPage.home;
    _pageController = PageController(
      initialPage: _pageOrder.indexOf(_currentPage),
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    if (index >= 0 && index < _pageOrder.length) {
      setState(() {
        _currentPage = _pageOrder[index];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageView(
      controller: _pageController,
      onPageChanged: _onPageChanged,
      physics: const NeverScrollableScrollPhysics(),
      children: _screens,
    );
  }
}
