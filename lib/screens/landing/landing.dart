import 'package:car_tracker/database/database_helper.dart';
import 'package:car_tracker/design/brand/arclo_brand.dart';
import 'package:car_tracker/design/brand/trace_mark.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/main_navigation_screen.dart';
import 'package:car_tracker/services/location_service.dart';
import 'package:car_tracker/services/permission_service.dart';
import 'package:flutter/material.dart';

/// What the app is actually doing while the splash is up.
///
/// Only stages that are real. By the time this screen builds, `main()` has
/// already opened the database and loaded map, routing and travel-mode
/// settings, so a line claiming to initialise the database would be theatre.
/// What genuinely remains is the location permission and the first fix, which
/// on a cold start really can take a moment.
enum _Stage {
  starting,
  location,
  ready;

  String get message => switch (this) {
    _Stage.starting => 'Starting ${Arclo.name}',
    _Stage.location => 'Preparing location',
    _Stage.ready => 'Ready',
  };
}

/// The first thing the user sees.
///
/// One arc, the name, and a line about what the app is for. The brand moment
/// is held for as long as its own animation takes and no longer — the screen
/// leaves as soon as both the animation and the real work are done, so it is
/// never padding out a wait that has already finished.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, this.onReady});

  /// Overridable so a test can watch the sequence without pushing the shell.
  final VoidCallback? onReady;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  /// The whole entrance. Short: this is a splash, not a title sequence.
  static const Duration _entrance = Duration(milliseconds: 1100);

  late final AnimationController _controller = AnimationController(
    duration: _entrance,
    vsync: this,
  );

  /// The mark draws first, then the name, then the line under it — each
  /// overlapping the one before so it reads as one movement.
  late final Animation<double> _markReveal = _interval(0.09, 0.55);
  late final Animation<double> _markFade = _interval(0.09, 0.30);
  late final Animation<double> _wordmark = _interval(0.27, 0.64);
  late final Animation<double> _tagline = _interval(0.45, 0.90);
  late final Animation<double> _footer = _interval(0.62, 1.0);

  _Stage _stage = _Stage.starting;
  bool _reduceMotion = false;
  bool _started = false;

  Animation<double> _interval(double begin, double end) => CurvedAnimation(
    parent: _controller,
    curve: Interval(begin, end, curve: Curves.easeOutCubic),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.of(context).disableAnimations;

    // Reduced motion gets the finished composition rather than a faster
    // version of the same movement: nothing traces, nothing scales in.
    if (_reduceMotion && _controller.value != 1.0) _controller.value = 1.0;

    // Started here rather than in initState because that runs before there is
    // a MediaQuery to ask, and the answer decides whether to animate at all.
    if (!_started) {
      _started = true;
      _start();
    }
  }

  Future<void> _start() async {
    // Kicked off, not awaited: the real work below runs alongside it, and the
    // screen leaves when the slower of the two is done.
    //
    // `orCancel` rejects if the ticker is cancelled — disposal, mostly — which
    // is not a failure worth propagating out of a splash screen.
    final entrance = _reduceMotion
        ? Future<void>.value()
        : _controller.forward().orCancel.catchError((Object _) {});

    // Already open — main() awaited it before the first frame. Kept as the
    // guarantee that nothing downstream races the database, not as a stage.
    await DatabaseHelper.instance.database;

    if (!mounted) return;
    setState(() => _stage = _Stage.location);

    // The one genuinely slow thing left. A refusal is not a failure: the app
    // works without location, it simply cannot record until it has some, and
    // Home says so rather than this screen blocking on it.
    try {
      if (await PermissionService().prepareForTracking()) {
        await LocationService().getCurrentLocation();
      }
    } catch (_) {
      // Home falls back to its map location.
    }

    if (!mounted) return;
    setState(() => _stage = _Stage.ready);

    // Leave once the entrance has actually played. If the work took longer
    // than the animation this returns immediately.
    //
    // Awaiting the ticker rather than subtracting elapsed time from a
    // constant: `lastElapsedDuration` is null until the first tick, so on a
    // device where the work finished before a single frame had been produced
    // the arithmetic threw and took the splash screen down with it.
    await entrance;

    if (!mounted) return;

    final onReady = widget.onReady;
    if (onReady != null) {
      onReady();
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        // A cold start is the one place the first-launch map offer belongs.
        builder: (_) => const MainNavigationScreen(showProviderIntro: true),
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The mark gives up height before the type does. At 2x text on a
            // short screen the words are what the user needs; the arc is
            // decoration and can afford to be smaller.
            final markSize = (constraints.maxHeight * 0.17).clamp(56.0, 104.0);

            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screen,
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(
                        // Never scrolls in practice; it is here so a very
                        // large text scale on a short screen shrinks the gaps
                        // instead of overflowing the column.
                        physics: const NeverScrollableScrollPhysics(),
                        child: _Brand(
                          markSize: markSize,
                          markReveal: _markReveal,
                          markFade: _markFade,
                          wordmark: _wordmark,
                          tagline: _tagline,
                        ),
                      ),
                    ),
                  ),
                  FadeTransition(
                    opacity: _footer,
                    child: _Footer(stage: _stage, reduceMotion: _reduceMotion),
                  ),
                  SizedBox(
                    height: (constraints.maxHeight * 0.08).clamp(
                      AppSpacing.lg,
                      64.0,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The mark, the name, and the line under it.
class _Brand extends StatelessWidget {
  const _Brand({
    required this.markSize,
    required this.markReveal,
    required this.markFade,
    required this.wordmark,
    required this.tagline,
  });

  final double markSize;
  final Animation<double> markReveal;
  final Animation<double> markFade;
  final Animation<double> wordmark;
  final Animation<double> tagline;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      // One label for the whole lockup. A screen reader should hear the
      // product's name, not "arc, Arclo, every drive drawn".
      label: '${Arclo.name}. ${Arclo.tagline}',
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FadeTransition(
            opacity: markFade,
            child: AnimatedBuilder(
              animation: markReveal,
              builder: (context, _) =>
                  TraceMark(size: markSize, reveal: markReveal.value),
            ),
          ),
          SizedBox(height: markSize * 0.28),
          _Rise(
            animation: wordmark,
            child: Text(
              Arclo.name,
              textAlign: TextAlign.center,
              style: AppTypography.displayMedium.copyWith(
                color: colors.textPrimary,
                // Tightened a touch further than the display scale: five
                // letters set large read as a wordmark rather than a heading.
                letterSpacing: -1.0,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.tight),
          _Rise(
            animation: tagline,
            child: Text(
              Arclo.tagline,
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fades in while moving up a few points. The whole of the splash's motion
/// vocabulary, applied three times.
class _Rise extends StatelessWidget {
  const _Rise({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Opacity(
        opacity: animation.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, (1 - animation.value) * AppSpacing.tight),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// The progress line and what the app is doing.
class _Footer extends StatelessWidget {
  const _Footer({required this.stage, required this.reduceMotion});

  final _Stage stage;
  final bool reduceMotion;

  static const double _trackWidth = 132;
  static const double _trackHeight = 2;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final done = stage == _Stage.ready;

    return Semantics(
      liveRegion: true,
      label: stage.message,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: _trackWidth,
            height: _trackHeight,
            child: ClipRRect(
              borderRadius: AppRadii.pillBR,
              child: ColoredBox(
                color: colors.border,
                child: done || reduceMotion
                    // Settled: the line simply completes. No spinner keeps
                    // turning after the work it described has finished.
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: done ? 1.0 : 0.35,
                          child: ColoredBox(color: colors.brand),
                        ),
                      )
                    : _Sweep(color: colors.brand),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.buttonCardGap),
          // Reserved height, so the line does not shift when the wording
          // changes from "Preparing location" to "Ready".
          SizedBox(
            height: AppTypography.labelSmall.fontSize! * 2.2,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text(
                  stage.message,
                  key: ValueKey(stage),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelSmall.copyWith(
                    color: done ? colors.textSecondary : colors.textTertiary,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A segment travelling along the track.
///
/// Indeterminate on purpose. The remaining work is a permission prompt and a
/// GPS fix, neither of which reports progress, and a bar that filled to a
/// confident 60% would be inventing it.
class _Sweep extends StatefulWidget {
  const _Sweep({required this.color});

  final Color color;

  @override
  State<_Sweep> createState() => _SweepState();
}

class _SweepState extends State<_Sweep> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    duration: const Duration(milliseconds: 1400),
    vsync: this,
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_controller.value);
        return FractionallySizedBox(
          widthFactor: 0.4,
          alignment: Alignment(t * 2 - 1, 0),
          child: ColoredBox(color: widget.color),
        );
      },
    );
  }
}
