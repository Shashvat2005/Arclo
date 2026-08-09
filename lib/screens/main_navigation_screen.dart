import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/providers/theme_provider.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/main_navigation/widgets/animated_nav_bar.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  NavigationPage _currentPage = NavigationPage.home;

  late final PageController _pageController;

  static const List<NavigationPage> _pageOrder = [
    NavigationPage.home,
    NavigationPage.trips,
    NavigationPage.settings,
  ];

  static final List<Widget> _screens = [
    const HomeScreen(),
    const TripHistoryScreen(),
    const SettingsScreen(),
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

  void _navigateTo(NavigationPage page) {
    final index = _pageOrder.indexOf(page);
    if (index >= 0 && index != _pageOrder.indexOf(_currentPage)) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = context.watch<ThemeProvider>();
    final isDark = themeProvider.isDarkMode;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          PageView(
            controller: _pageController,
            onPageChanged: _onPageChanged,
            physics: const NeverScrollableScrollPhysics(),
            children: _screens,
          ),
          Positioned(
            bottom: 0,
            left: 12,
            right: 12,
            child: AnimatedNavBar(
              currentPage: _currentPage,
              isDark: isDark,
              onTap: _navigateTo,
            ),
          ),
        ],
      ),
    );
  }
}
