import 'package:flutter/material.dart';

class LiveTrackingScreen extends StatefulWidget {
  const LiveTrackingScreen({super.key});

  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  bool isPaused = false;
  bool isFollowMode = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Column(
        children: [
          // Top bar
          Container(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 10),
            child: Row(
              children: [
                // Recording indicator
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.red.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.red,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.red.withValues(alpha: 0.6),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'RECORDING',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.red,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),

                const Spacer(),
                // Elapsed time
                const Text(
                  '00:37:12',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    fontFamily: 'monospace',
                    color: Colors.black,
                  ),
                ),
              ],
            ),
          ),
          // Map area
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  children: [
                    const _TrackingMapPlaceholder(),
                    // Floating controls
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Column(
                        children: [
                          _TrackingFloatButton(
                            icon: Icons.explore_outlined,
                            isDark: isDark,
                            onTap: () {},
                          ),
                          const SizedBox(height: 6),
                          _TrackingFloatButton(
                            icon: Icons.my_location,
                            isDark: isDark,
                            onTap: () {},
                          ),
                          const SizedBox(height: 6),
                          _TrackingFloatButton(
                            icon: Icons.navigation,
                            isDark: isDark,
                            isActive: isFollowMode,
                            onTap: () {
                              setState(() {
                                isFollowMode = !isFollowMode;
                              });
                            },
                          ),
                          const SizedBox(height: 6),
                          _TrackingFloatButton(
                            icon: Icons.layers_outlined,
                            isDark: isDark,
                            onTap: () {},
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Live stats panel
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _LiveStatsPanel(isDark: isDark),
          ),
          const SizedBox(height: 10),
          // Action buttons
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            child: Row(
              children: [
                Expanded(
                  child: _ActionButton(
                    label: isPaused ? 'Resume' : 'Pause',
                    icon: isPaused ? Icons.play_arrow : Icons.pause,
                    color: const Color(0xFF2563EB),
                    onTap: () {
                      setState(() {
                        isPaused = !isPaused;
                      });
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ActionButton(
                    label: 'Finish',
                    icon: Icons.stop,
                    color: Colors.red,
                    onTap: () {
                      // Finish recording logic
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

class _TrackingMapPlaceholder extends StatelessWidget {
  const _TrackingMapPlaceholder();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: isDark ? const Color(0xFF1A1D23) : const Color(0xFFE8ECF1),
      child: Stack(
        children: [
          // Grid
          CustomPaint(
            size: Size.infinite,
            painter: _MapGridPainter(isDark: isDark),
          ),
          // Roads
          ..._buildRoads(isDark),
          // Buildings
          ..._buildBuildings(isDark),
          // Parks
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
          // Route polyline (simulated)
          CustomPaint(
            size: Size.infinite,
            painter: _RoutePainter(isDark: isDark),
          ),
          // Start marker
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
          // Current location marker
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
        child: _Building(isDark: isDark, width: 30, height: 24),
      ),
      Positioned(
        left: 170,
        top: 50,
        child: _Building(isDark: isDark, width: 35, height: 28),
      ),
      Positioned(
        left: 280,
        top: 210,
        child: _Building(isDark: isDark, width: 40, height: 30),
      ),
      Positioned(
        left: 310,
        top: 200,
        child: _Building(isDark: isDark, width: 22, height: 26),
      ),
      Positioned(
        left: 90,
        top: 140,
        child: _Building(isDark: isDark, width: 28, height: 22),
      ),
    ];
  }
}

class _Building extends StatelessWidget {
  final bool isDark;
  final double width;
  final double height;
  const _Building({
    required this.isDark,
    required this.width,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF2A2D35) : const Color(0xFFD9DEE4),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(2),
          topRight: Radius.circular(2),
        ),
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  final bool isDark;
  _RoutePainter({required this.isDark});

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

    // Shadow effect
    final shadowPaint = Paint()
      ..color = const Color(0xFF2563EB).withValues(alpha: 0.2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas.drawPath(path, shadowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TrackingFloatButton extends StatelessWidget {
  final IconData icon;
  final bool isDark;
  final VoidCallback onTap;
  final bool isActive;

  const _TrackingFloatButton({
    required this.icon,
    required this.isDark,
    required this.onTap,
    this.isActive = false,
  });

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

class _LiveStatsPanel extends StatelessWidget {
  final bool isDark;
  const _LiveStatsPanel({required this.isDark});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF1C1C1E).withValues(alpha: 0.88)
              : Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.07),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.6,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          children: [
            _LiveStatItem(
              value: '98',
              unit: 'km/h',
              label: 'Current',
              isHighlight: true,
              isDark: isDark,
            ),
            _LiveStatItem(
              value: '91',
              unit: 'km/h',
              label: 'Avg',
              isDark: isDark,
            ),
            _LiveStatItem(
              value: '127',
              unit: 'km/h',
              label: 'Max',
              isDark: isDark,
            ),
            _LiveStatItem(
              value: '142.6',
              unit: 'km',
              label: 'Distance',
              isDark: isDark,
            ),
            _LiveStatItem(
              value: '1h 32m',
              label: 'Moving Time',
              isDark: isDark,
            ),
            _LiveStatItem(value: '6m', label: 'Stopped', isDark: isDark),
            _LiveStatItem(
              value: '18',
              unit: 'm',
              label: 'Elevation',
              isDark: isDark,
            ),
            _LiveStatItem(value: '3 m', label: 'GPS Acc', isDark: isDark),
          ],
        ),
      ),
    );
  }
}

class _LiveStatItem extends StatelessWidget {
  final String value;
  final String? unit;
  final String label;
  final bool isHighlight;
  final bool isDark;

  const _LiveStatItem({
    required this.value,
    this.unit,
    required this.label,
    this.isHighlight = false,
    required this.isDark,
  });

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

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.35),
              blurRadius: 15,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MapGridPainter extends CustomPainter {
  final bool isDark;
  _MapGridPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF2563EB)).withValues(
        alpha: 0.06,
      )
      ..strokeWidth = 1;
    for (double i = 0; i < size.width; i += 40) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint);
    }
    for (double j = 0; j < size.height; j += 40) {
      canvas.drawLine(Offset(0, j), Offset(size.width, j), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
