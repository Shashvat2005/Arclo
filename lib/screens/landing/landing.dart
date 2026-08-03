import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/onboarding/name_screen.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:car_tracker/services/user_profile_service.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _progressAnimation;

  String _currentMessage = 'Initializing Database...';
  bool _isReady = false;
  LatLng? _initialLocation;

  Future<void> _initializeApp() async {
    _controller.forward();

    // --------------------------------------------------------------------------
    // Database
    // --------------------------------------------------------------------------

    setState(() {
      _currentMessage = "Initializing Database...";
    });

    await DatabaseHelper.instance.database;
    final userName = await UserProfileService.instance.loadName();

    // --------------------------------------------------------------------------
    // Maps
    // --------------------------------------------------------------------------

    setState(() {
      _currentMessage = "Loading Maps...";
    });

    await Future.delayed(const Duration(milliseconds: 250));

    // --------------------------------------------------------------------------
    // GPS
    // --------------------------------------------------------------------------

    setState(() {
      _currentMessage = "Preparing GPS...";
    });

    final ready = await PermissionService().prepareForTracking();
    if (ready) {
      try {
        final location = await LocationService().getCurrentLocation();
        if (location != null) {
          _initialLocation = LatLng(location.latitude, location.longitude);
        }
      } catch (_) {
        // The home screen remains usable with the map fallback location.
      }
    }

    await Future.delayed(const Duration(milliseconds: 500));

    // --------------------------------------------------------------------------
    // Ready
    // --------------------------------------------------------------------------

    setState(() {
      _currentMessage = "Ready";
      _isReady = true;
    });

    await Future.delayed(const Duration(milliseconds: 500));

    if (!mounted) return;

    if (userName == null || userName.trim().isEmpty) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => NameScreen(initialLocation: _initialLocation),
        ),
      );
      return;
    }

    _openHome(userName);
  }

  void _openHome(String userName) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) =>
            HomeScreen(userName: userName, initialLocation: _initialLocation),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 3),
      vsync: this,
    );
    _progressAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _initializeApp();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF121212) : Colors.white,
        ),
        child: Stack(
          children: [
            // Subtle road pattern
            CustomPaint(
              size: Size.infinite,
              painter: _RoadPatternPainter(isDark: isDark),
            ),
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Logo
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.4),
                          blurRadius: 30,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.map_outlined,
                      size: 48,
                      color: Colors.white,
                    ),
                  ),

                  const SizedBox(height: 20),
                  // App name
                  Text(
                    'Log It - The Route Logger',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF1E293B),
                      letterSpacing: -0.5,
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(
                    'Record • Explore • Analyze',
                    style: TextStyle(
                      fontSize: 14,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w500,
                      color: isDark
                          ? Colors.grey[400]
                          : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            // Loading bar & message at the bottom
            Positioned(
              bottom: 80,
              left: 32,
              right: 32,
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: AnimatedBuilder(
                      animation: _progressAnimation,
                      builder: (context, child) {
                        return LinearProgressIndicator(
                          value: _progressAnimation.value,
                          backgroundColor: isDark
                              ? const Color(0xFF2A2A2A)
                              : const Color(0xFFE2E8F0),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFF2563EB),
                          ),
                          minHeight: 4,
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 10),

                  Text(
                    _currentMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: _isReady ? FontWeight.w700 : FontWeight.w500,
                      color: _isReady
                          ? Colors.green
                          : (isDark
                                ? Colors.grey[400]
                                : const Color(0xFF64748B)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Custom painter for the subtle road/topographic pattern
class _RoadPatternPainter extends CustomPainter {
  final bool isDark;
  _RoadPatternPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF2563EB)).withValues(
        alpha: 0.03,
      )
      ..strokeWidth = 1;

    // Draw some grid lines
    for (double i = 0; i < size.width; i += 40) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint);
    }
    for (double j = 0; j < size.height; j += 60) {
      canvas.drawLine(Offset(0, j), Offset(size.width, j), paint);
    }
    // Some random circular nodes
    final circlePaint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF2563EB)).withValues(
        alpha: 0.02,
      )
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(120, 200), 30, circlePaint);
    canvas.drawCircle(const Offset(300, 400), 20, circlePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
