import 'dart:math';

import 'package:car_tracker/design/map_contrast.dart';
import 'package:car_tracker/enums/navigation_page.dart';
import 'package:car_tracker/screens/compass/compass_screen.dart';
import 'package:car_tracker/screens/home/home_screen.dart';
import 'package:car_tracker/screens/main_navigation/widgets/spring_nav_bar.dart';
import 'package:car_tracker/screens/settings/widgets/map_provider_intro.dart';
import 'package:car_tracker/screens/settings/settings_screen.dart';
import 'package:car_tracker/screens/trip_history/trip_history_screen.dart';
import 'package:car_tracker/services/map_settings_service.dart';
import 'package:flutter/material.dart';

/// Custom curve that approximates a critically damped spring (damping=1.0)
/// with the specified response time. Matches AppMotion.pagePush spec.
class _SpringCurve extends Curve {
  const _SpringCurve({this.response = 0.4});

  final double response;

  @override
  double transform(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;

    // Critically damped spring (damping = 1.0):
    // x(t) = 1 - e^(-ωt) * (1 + ωt)
    // where ω = 2π / response
    //
    // The curve parameter t ∈ [0,1] represents animation progress.
    // We assume the animation duration covers ~3 * response (settling time).
    // So at curve progress t, the spring has run for time = t * 3 * response.
    // Spring's ω = 2π / response.
    // ω * time = (2π / response) * (t * 3 * response) = 6π * t.

    const omega = 6 * 3.141592653589793; // 6π
    final expTerm = exp(-omega * t);
    return 1.0 - expTerm * (1.0 + omega * t);
  }
}

/// Exposes tab switching to the screens inside the shell.
///
/// Without this, a child screen wanting to send the user to another tab has to
/// push a new route (e.g. `pushReplacement(HomeScreen())`), which replaces the
/// shell itself and destroys the nav bar and page state.
class MainNavigationScope extends InheritedWidget {
  const MainNavigationScope({
    super.key,
    required this.goTo,
    required super.child,
  });

  /// Switches the shell to [page], animating the PageView.
  final void Function(NavigationPage page) goTo;

  /// Returns null when used outside the shell (e.g. a screen shown standalone).
  static MainNavigationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MainNavigationScope>();

  @override
  bool updateShouldNotify(MainNavigationScope oldWidget) => false;
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({
    super.key,
    this.showProviderIntro = false,
    this.mapSettings,
  });

  /// Whether to make the one-time map-provider offer once the shell is up.
  ///
  /// Set only on the cold-start route out of the splash screen. The shell is
  /// built in other places — tests, and any future embedding — and none of
  /// them are a first launch, so the default is to stay quiet. The offer
  /// itself is still shown at most once; this only decides where it may be
  /// triggered from.
  final bool showProviderIntro;

  /// Overridable for tests; production uses the singleton.
  final MapSettingsService? mapSettings;

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  NavigationPage _currentPage = NavigationPage.home;

  late final PageController _pageController;

  static const List<NavigationPage> _pageOrder = [
    NavigationPage.home,
    NavigationPage.compass,
    NavigationPage.trips,
    NavigationPage.settings,
  ];

  static final List<Widget> _screens = [
    const HomeScreen(),
    const CompassScreen(),
    const TripHistoryScreen(),
    const SettingsScreen(),
  ];

  static const Duration _pageTransitionDuration = Duration(milliseconds: 500);
  static const Curve _pageTransitionCurve = _SpringCurve(response: 0.4);

  @override
  void initState() {
    super.initState();
    _currentPage = NavigationPage.home;
    _pageController = PageController(
      initialPage: _pageOrder.indexOf(_currentPage),
    );

    if (widget.showProviderIntro) {
      // After the first frame, so the offer arrives over a map the user can
      // already see working rather than over an empty screen.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showMapProviderIntro(context, settings: widget.mapSettings);
      });
    }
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
    if (index < 0 || index == _pageOrder.indexOf(_currentPage)) return;

    final reduceMotion = MediaQuery.of(context).disableAnimations;

    if (reduceMotion) {
      _pageController.jumpToPage(index);
      return;
    }

    // Use PageController.animateToPage with spring-like curve.
    // Flutter automatically cancels any in-flight animation when a new one starts,
    // providing interruptibility.
    _pageController.animateToPage(
      index,
      duration: _pageTransitionDuration,
      curve: _pageTransitionCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: MainNavigationScope(
        goTo: _navigateTo,
        child: Stack(
          children: [
            PageView(
              controller: _pageController,
              onPageChanged: _onPageChanged,
              physics: const ClampingScrollPhysics(),
              children: _screens,
            ),
            MapContrastScope(
              child: SpringNavBar(
                currentPage: _currentPage,
                onTap: _navigateTo,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
