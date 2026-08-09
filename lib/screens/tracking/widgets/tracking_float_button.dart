import 'package:flutter/material.dart';

class TrackingFloatButton extends StatelessWidget {
  const TrackingFloatButton({
    super.key,
    required this.icon,
    required this.isDark,
    required this.onTap,
    this.isActive = false,
  });

  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: isActive
              ? const Color(0xFF2563EB)
              : (isDark
                    ? const Color(0xFF1E1E1E).withValues(alpha: 0.9)
                    : Colors.white.withValues(alpha: 0.9)),
          borderRadius: BorderRadius.circular(19),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 6,
            ),
          ],
        ),
        child: Icon(
          icon,
          size: 18,
          color: isActive
              ? Colors.white
              : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
        ),
      ),
    );
  }
}
