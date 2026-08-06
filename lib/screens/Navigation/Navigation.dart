import 'dart:ui';

import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:flutter/material.dart';

class Navigation extends StatelessWidget {
  const Navigation({
    super.key, 
    required this.isDark, 
    required this.currentPage
  });

  final bool isDark;
  final NavigationPage currentPage;
  

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(24),
        topRight: Radius.circular(24),
        bottomLeft: Radius.circular(20),
        bottomRight: Radius.circular(20),
      ),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          height: 80,
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF172033).withValues(alpha: 0.62)
                : Colors.white.withValues(alpha: 0.9),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      Colors.white.withValues(alpha: 0.14),
                      const Color(0xFF101827).withValues(alpha: 0.40),
                    ]
                  : [
                      Colors.white.withValues(alpha: 0.58),
                      const Color(0xFFBFD8F4).withValues(alpha: 0.16),
                    ],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: isDark ? 0.18 : 0.68),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF1E3A5F).withValues(alpha: 0.18),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _NavigationItem(
                icon: Icons.home_filled,
                label: 'Home',
                isSelected: currentPage == NavigationPage.home,
                isDark: isDark,
                builder: (_) => const HomeScreen(),
              ),
              _NavigationItem(
                icon: Icons.map_outlined,
                label: 'Trips',
                isSelected: currentPage == NavigationPage.trips,
                isDark: isDark,
                builder: (_) => const TripHistoryScreen(),
              ),
              _NavigationItem(
                icon: Icons.settings_outlined,
                label: 'Settings',
                isSelected: currentPage == NavigationPage.settings,
                isDark: isDark,
                builder: (_) => const Settings(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({
    required this.icon,
    required this.label,
    required this.isDark,
    required this.builder,
    this.isSelected = false,
  });

  final IconData icon;
  final String label;
  final bool isSelected;
  final bool isDark;
  final WidgetBuilder builder;

  void moveToPage(BuildContext context) {
    Navigator.pushReplacement(context, MaterialPageRoute(builder: builder));
  }

  @override
  Widget build(BuildContext context) {
    final color = isSelected
        ? const Color(0xFF2563EB)
        : isDark
        ? Colors.grey[500]
        : const Color(0xFF94A3B8);

    return GestureDetector(
      onTap: () => moveToPage(context),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (isSelected)
            Container(
              width: 24,
              height: 3,
              decoration: const BoxDecoration(
                color: Color(0xFF2563EB),
                borderRadius: BorderRadius.only(
                  bottomLeft: Radius.circular(3),
                  bottomRight: Radius.circular(3),
                ),
              ),
            )
          else
            const SizedBox(height: 3),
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
    );
  }
}
