import 'dart:ui';

import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/main_navigation/widgets/navigation_item.dart';
import 'package:flutter/material.dart';

class AnimatedNavBar extends StatelessWidget {
  const AnimatedNavBar({
    super.key,
    required this.currentPage,
    required this.isDark,
    required this.onTap,
  });

  final NavigationPage currentPage;
  final bool isDark;
  final ValueChanged<NavigationPage> onTap;

  static const List<NavigationPage> _pageOrder = [
    NavigationPage.home,
    NavigationPage.trips,
    NavigationPage.settings,
  ];

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(28),
        topRight: Radius.circular(28),
        bottomLeft: Radius.circular(24),
        bottomRight: Radius.circular(24),
      ),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          height: 88,
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF172033).withValues(alpha: 0.7)
                : Colors.white.withValues(alpha: 0.95),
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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: _pageOrder.map((page) {
                final isSelected = page == currentPage;
                return NavigationItem(
                  page: page,
                  isSelected: isSelected,
                  isDark: isDark,
                  onTap: () => onTap(page),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    );
  }
}
