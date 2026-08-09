import 'package:flutter/material.dart';

class LiveStatItem extends StatelessWidget {
  const LiveStatItem({
    super.key,
    required this.value,
    this.unit,
    required this.label,
    this.isHighlight = false,
    required this.isDark,
  });

  final String value;
  final String? unit;
  final String label;
  final bool isHighlight;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: value,
                style: TextStyle(
                  fontSize: isHighlight ? 24 : 16,
                  fontWeight: FontWeight.w800,
                  color: isHighlight
                      ? const Color(0xFF2563EB)
                      : (isDark ? Colors.white : const Color(0xFF1E293B)),
                  fontFamily: isHighlight ? 'monospace' : null,
                ),
              ),
              if (unit != null)
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey[400] : const Color(0xFF94A3B8),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w500,
            color: isDark ? Colors.grey[400] : const Color(0xFF94A3B8),
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}
