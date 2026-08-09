import 'package:flutter/material.dart';
import 'building.dart';
import 'route_painter.dart';
import 'map_grid_painter.dart';

class TrackingMapPlaceholder extends StatelessWidget {
  const TrackingMapPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: isDark ? const Color(0xFF1A1D23) : const Color(0xFFE8ECF1),
      child: Stack(
        children: [
          CustomPaint(
            size: Size.infinite,
            painter: MapGridPainter(isDark: isDark),
          ),
          ..._buildRoads(isDark),
          ..._buildBuildings(isDark),
          Positioned(
            left: 20,
            top: 180,
            child: Container(
              width: 50,
              height: 35,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(15),
                color: isDark
                    ? Colors.green.withValues(alpha: 0.1)
                    : Colors.green.withValues(alpha: 0.2),
                border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
              ),
            ),
          ),
          CustomPaint(
            size: Size.infinite,
            painter: RoutePainter(isDark: isDark),
          ),
          Positioned(
            top: 100,
            left: 90,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.green,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: Colors.green.withValues(alpha: 0.5),
                    blurRadius: 6,
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 200,
            left: 220,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(14),
                  topRight: Radius.circular(14),
                  bottomRight: Radius.circular(14),
                ),
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.5),
                    blurRadius: 15,
                  ),
                ],
              ),
              child: const Center(
                child: Icon(Icons.circle, size: 12, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildRoads(bool isDark) {
    return [
      Positioned(
        top: 80,
        left: 0,
        right: 0,
        child: Container(
          height: 4,
          color: isDark ? const Color(0xFF5A5D64) : const Color(0xFF94A3B8),
        ),
      ),
      Positioned(
        top: 180,
        left: 0,
        right: 0,
        child: Transform.rotate(
          angle: 0.03,
          child: Container(
            height: 4,
            color: isDark ? const Color(0xFF5A5D64) : const Color(0xFF94A3B8),
          ),
        ),
      ),
      Positioned(
        top: 270,
        left: 0,
        right: 0,
        child: Container(
          height: 4,
          color: isDark ? const Color(0xFF5A5D64) : const Color(0xFF94A3B8),
        ),
      ),
      Positioned(
        top: 0,
        left: 130,
        bottom: 0,
        child: Container(
          width: 4,
          color: isDark ? const Color(0xFF5A5D64) : const Color(0xFF94A3B8),
        ),
      ),
      Positioned(
        top: 0,
        left: 230,
        bottom: 0,
        child: Container(
          width: 4,
          color: isDark ? const Color(0xFF5A5D64) : const Color(0xFF94A3B8),
        ),
      ),
    ];
  }

  List<Widget> _buildBuildings(bool isDark) {
    return [
      Positioned(
        left: 20,
        top: 30,
        child: Building(isDark: isDark, width: 30, height: 24),
      ),
      Positioned(
        left: 170,
        top: 50,
        child: Building(isDark: isDark, width: 35, height: 28),
      ),
      Positioned(
        left: 280,
        top: 210,
        child: Building(isDark: isDark, width: 40, height: 30),
      ),
      Positioned(
        left: 310,
        top: 200,
        child: Building(isDark: isDark, width: 22, height: 26),
      ),
      Positioned(
        left: 90,
        top: 140,
        child: Building(isDark: isDark, width: 28, height: 22),
      ),
    ];
  }
}
