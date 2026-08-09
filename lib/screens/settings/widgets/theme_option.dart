import 'package:flutter/material.dart';

class ThemeOption extends StatelessWidget {
  const ThemeOption({
    super.key,
    required this.mode,
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
    this.compact = false,
  });

  final ThemeMode mode;
  final String label;
  final IconData icon;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final selectedColor = const Color(0xFF2563EB);
    final unselectedBg = isDark
        ? const Color(0xFF2C2C2E)
        : const Color(0xFFF1F5F9);
    final unselectedFg = isDark ? Colors.white : const Color(0xFF111318);
    final borderColor = isDark
        ? const Color(0x14FFFFFF)
        : Colors.black.withValues(alpha: 0.1);

    final hPadding = compact ? 10.0 : 16.0;
    final vPadding = compact ? 8.0 : 12.0;
    final iconSize = compact ? 18.0 : 20.0;
    final fontSize = compact ? 11.0 : 12.5;
    final borderRadius = compact ? 10.0 : 14.0;
    final spacing = compact ? 4.0 : 6.0;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(borderRadius),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          padding: EdgeInsets.symmetric(
            horizontal: hPadding,
            vertical: vPadding,
          ),
          decoration: BoxDecoration(
            color: isSelected ? selectedColor : unselectedBg,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: isSelected ? Colors.transparent : borderColor,
              width: 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: selectedColor.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: iconSize,
                color: isSelected ? Colors.white : unselectedFg,
              ),
              SizedBox(height: spacing),
              Text(
                label,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : unselectedFg,
                  letterSpacing: 0.1,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
