import 'package:flutter/material.dart';

class RoutePainter extends CustomPainter {
  const RoutePainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF2563EB).withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    final path = Path();
    path.moveTo(100, 100);
    path.quadraticBezierTo(150, 80, 200, 130);
    path.quadraticBezierTo(230, 160, 220, 210);
    path.quadraticBezierTo(210, 250, 240, 280);

    canvas.drawPath(path, paint);

    final shadowPaint = Paint()
      ..color = const Color(0xFF2563EB).withValues(alpha: 0.2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawPath(path, shadowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
