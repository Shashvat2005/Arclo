import 'package:flutter/material.dart';
import '../tokens/blur.dart' show AppBlur, MaterialWeight;
import '../tokens/radii.dart';
import '../tokens/shadows.dart';
import '../tokens/motion.dart';

/// Snap point for the sheet.
enum SpringSheetSnapPoint {
  /// Collapsed/peek position.
  collapsed,

  /// Half-expanded position.
  half,

  /// Fully expanded position.
  expanded,
}

/// Configuration for a snap point.
class SpringSheetSnapConfig {
  const SpringSheetSnapConfig({
    required this.snapPoint,
    required this.fraction,
    this.enabled = true,
  });

  /// The snap point identifier.
  final SpringSheetSnapPoint snapPoint;

  /// Fraction of available height (0.0 to 1.0).
  final double fraction;

  /// Whether this snap point is enabled.
  final bool enabled;

  /// Default snap configurations.
  static const List<SpringSheetSnapConfig> defaults = [
    SpringSheetSnapConfig(
      snapPoint: SpringSheetSnapPoint.collapsed,
      fraction: 0.15,
    ),
    SpringSheetSnapConfig(snapPoint: SpringSheetSnapPoint.half, fraction: 0.5),
    SpringSheetSnapConfig(
      snapPoint: SpringSheetSnapPoint.expanded,
      fraction: 0.9,
    ),
  ];
}

/// Controller for programmatically controlling the sheet.
class SpringSheetController extends ChangeNotifier {
  SpringSheetController({this.initialSnap = SpringSheetSnapPoint.collapsed})
    : _currentSnap = initialSnap;

  final SpringSheetSnapPoint initialSnap;
  SpringSheetSnapPoint _currentSnap;
  double _position = 0.0;
  double _velocity = 0.0;
  bool _isDragging = false;
  bool _isAnimating = false;
  List<SpringSheetSnapConfig> _snapConfigs = SpringSheetSnapConfig.defaults;
  double _availableHeight = 0.0;
  AnimationController? _animationController;
  TickerProvider? _vsync;
  bool _reduceMotion = false;
  bool _disposed = false;
  int _animationGeneration = 0;

  @override
  void dispose() {
    _disposed = true;
    _disposeAnimationController();
    super.dispose();
  }

  void _updateSnapConfigs(List<SpringSheetSnapConfig> configs) {
    _snapConfigs = configs.where((c) => c.enabled).toList();
    _snapConfigs.sort((a, b) => a.fraction.compareTo(b.fraction));
  }

  void _attach({required TickerProvider vsync, required bool reduceMotion}) {
    _vsync = vsync;
    _reduceMotion = reduceMotion;
  }

  void _detach(TickerProvider vsync) {
    if (identical(_vsync, vsync)) {
      _vsync = null;
    }
    _disposeAnimationController();
    _isDragging = false;
    _isAnimating = false;
  }

  void _setAvailableHeight(double height) {
    if (!height.isFinite || height <= 0) {
      _availableHeight = 0.0;
      _position = 0.0;
      return;
    }

    final previousHeight = _availableHeight;
    if ((previousHeight - height).abs() < 0.5) {
      return;
    }

    _availableHeight = height;
    if (previousHeight > 0) {
      final ratio = previousHeight == 0 ? 0.0 : (_position / previousHeight);
      _position = (ratio * _availableHeight).clamp(0.0, _availableHeight);
      return;
    }

    _updatePositionFromSnap(_currentSnap, notify: false);
  }

  void _updatePositionFromSnap(
    SpringSheetSnapPoint snap, {
    bool notify = true,
  }) {
    final config = _snapConfigs.firstWhere(
      (c) => c.snapPoint == snap,
      orElse: () => _snapConfigs.first,
    );
    _position = config.fraction * _availableHeight;
    _currentSnap = snap;
    if (notify && !_disposed) {
      notifyListeners();
    }
  }

  /// Current snap point.
  SpringSheetSnapPoint get currentSnap => _currentSnap;

  /// Current position as fraction (0.0 to 1.0).
  double get positionFraction => _availableHeight > 0
      ? (_position / _availableHeight).clamp(0.0, 1.0)
      : 0.0;

  /// Current position in pixels.
  double get positionPixels => _position;

  /// Current velocity in pixels/second.
  double get velocity => _velocity;

  /// Whether the user is currently dragging.
  bool get isDragging => _isDragging;

  /// Whether the sheet is currently animating.
  bool get isAnimating => _isAnimating;

  /// Available height for the sheet.
  double get availableHeight => _availableHeight;

  /// Snap to a specific point.
  void snapTo(SpringSheetSnapPoint snap) {
    if (_isDragging) return;
    _currentSnap = snap;
    if (_vsync == null) {
      if (!_disposed) {
        notifyListeners();
      }
      return;
    }
    _animateToSnap(snap, vsync: _vsync, reduceMotion: _reduceMotion);
  }

  /// Expand to full.
  void expand() => snapTo(SpringSheetSnapPoint.expanded);

  /// Collapse to peek.
  void collapse() => snapTo(SpringSheetSnapPoint.collapsed);

  /// Go to half position.
  void half() => snapTo(SpringSheetSnapPoint.half);

  void _animateToSnap(
    SpringSheetSnapPoint snap, {
    TickerProvider? vsync,
    bool reduceMotion = false,
  }) {
    final config = _snapConfigs.firstWhere(
      (c) => c.snapPoint == snap,
      orElse: () => _snapConfigs.first,
    );
    final target = config.fraction * _availableHeight;
    _animateTo(target, vsync: vsync, reduceMotion: reduceMotion);
  }

  void _animateTo(
    double target, {
    TickerProvider? vsync,
    bool reduceMotion = false,
  }) {
    if (reduceMotion) {
      _position = target;
      _currentSnap = _nearestSnap(target);
      _isDragging = false;
      _isAnimating = false;
      _velocity = 0.0;
      if (!_disposed) {
        notifyListeners();
      }
      return;
    }

    if (vsync == null) {
      _updatePositionFromSnap(_nearestSnap(target));
      return;
    }

    _isAnimating = true;
    _velocity = 0.0;
    if (!_disposed) {
      notifyListeners();
    }

    final springSpec = AppMotion.sheet.resolveReduced(reduceMotion);
    final simulation = springSpec.simulation(
      from: _position,
      to: target,
      velocity: _velocity,
    );

    _disposeAnimationController();
    final generation = _animationGeneration;
    final animationController = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 1),
    );
    _animationController = animationController;

    animationController
        .animateWith(simulation)
        .then((_) {
          if (!_disposed && generation == _animationGeneration) {
            _position = target;
            _currentSnap = _nearestSnap(target);
            _isAnimating = false;
            _velocity = 0.0;
            notifyListeners();
          }
        })
        .catchError((Object error) {
          if (error is! TickerCanceled) {
            throw error;
          }
        })
        .whenComplete(() {
          if (generation == _animationGeneration &&
              identical(_animationController, animationController)) {
            _animationController = null;
            animationController.dispose();
          }
        });
  }

  SpringSheetSnapPoint _nearestSnap(double position) {
    if (_snapConfigs.isEmpty) return SpringSheetSnapPoint.collapsed;

    final fraction = _availableHeight > 0
        ? (position / _availableHeight).clamp(0.0, 1.0)
        : 0.0;

    SpringSheetSnapConfig nearest = _snapConfigs.first;
    double minDist = (nearest.fraction - fraction).abs();

    for (final config in _snapConfigs.skip(1)) {
      final dist = (config.fraction - fraction).abs();
      if (dist < minDist) {
        minDist = dist;
        nearest = config;
      }
    }

    return nearest.snapPoint;
  }

  /// Called by the state during drag.
  void _onDragUpdate(double delta) {
    _position = (_position + delta).clamp(0.0, _availableHeight);
    _isDragging = true;
    _isAnimating = false;
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Called by the state when drag ends.
  void _onDragEnd(double velocity, bool reduceMotion, TickerProvider vsync) {
    _velocity = velocity;
    _isDragging = false;

    // Project momentum to find landing point
    final projected = _projectPosition(_position, velocity);
    final targetSnap = _nearestSnap(projected);
    _animateToSnap(targetSnap, vsync: vsync, reduceMotion: reduceMotion);
  }

  void _disposeAnimationController() {
    _animationGeneration++;
    final controller = _animationController;
    _animationController = null;
    if (controller == null) return;
    controller.stop(canceled: true);
    controller.dispose();
  }

  double _projectPosition(double current, double velocity) {
    // Apple's projection formula: v/1000 * d / (1-d) where d ≈ 0.998
    const decelerationRate = 0.998;
    final projection =
        (velocity / 1000) * decelerationRate / (1 - decelerationRate);
    return (current + projection).clamp(0.0, _availableHeight);
  }
}

/// A gesture-driven bottom sheet with spring physics.
class SpringSheet extends StatefulWidget {
  const SpringSheet({
    super.key,
    required this.child,
    this.controller,
    this.snapConfigs = SpringSheetSnapConfig.defaults,
    this.handle,
    this.handleHeight = 24,
    this.handleColor,
    this.backgroundColor,
    this.materialWeight,
    this.showDragHandle = true,
    this.onSnapChanged,
    this.safeAreaTop = true,
    this.safeAreaBottom = true,
    this.bottomInset = 0.0,
    this.minExtent,
    this.maxExtent,
  });

  /// Content of the sheet.
  final Widget child;

  /// Optional controller for programmatic control.
  final SpringSheetController? controller;

  /// Snap point configurations.
  final List<SpringSheetSnapConfig> snapConfigs;

  /// Custom drag handle widget.
  final Widget? handle;

  /// Height of the drag handle area.
  final double handleHeight;

  /// Color of the default drag handle.
  final Color? handleColor;

  /// Custom background color.
  final Color? backgroundColor;

  /// Material weight for the sheet background.
  final MaterialWeight? materialWeight;

  /// Whether to show the drag handle.
  final bool showDragHandle;

  /// Called when the snap point changes.
  final ValueChanged<SpringSheetSnapPoint>? onSnapChanged;

  /// Whether to apply safe area top padding.
  final bool safeAreaTop;

  /// Whether to apply safe area bottom padding.
  final bool safeAreaBottom;

  /// Fixed bottom inset used to clear external overlays such as nav bars.
  final double bottomInset;

  /// Minimum extent override.
  final double? minExtent;

  /// Maximum extent override.
  final double? maxExtent;

  @override
  State<SpringSheet> createState() => _SpringSheetState();
}

class _SpringSheetState extends State<SpringSheet>
    with TickerProviderStateMixin {
  late SpringSheetController _controller;
  late bool _ownsController;
  bool _reduceMotion = false;
  SpringSheetSnapPoint? _lastReportedSnap;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? SpringSheetController();
    _controller._updateSnapConfigs(widget.snapConfigs);
  }

  @override
  void didUpdateWidget(SpringSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _controller._detach(this);
      if (_ownsController) {
        _controller.dispose();
      }
      _ownsController = widget.controller == null;
      _controller = widget.controller ?? SpringSheetController();
    }
    _controller._updateSnapConfigs(widget.snapConfigs);
  }

  @override
  void dispose() {
    _controller._detach(this);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reduceMotion = MediaQuery.of(context).disableAnimations;
    _controller._attach(vsync: this, reduceMotion: _reduceMotion);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = _calculateAvailableHeight(constraints);
        _controller._setAvailableHeight(availableHeight);

        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return _buildSheet(context, availableHeight);
          },
        );
      },
    );
  }

  double _calculateAvailableHeight(BoxConstraints constraints) {
    final mediaQuery = MediaQuery.of(context);
    final safeTop = widget.safeAreaTop ? mediaQuery.padding.top : 0;
    final safeBottom = widget.safeAreaBottom ? mediaQuery.padding.bottom : 0;
    final maxHeight =
        constraints.maxHeight - safeTop - safeBottom - widget.bottomInset;

    if (widget.maxExtent != null) {
      return widget.maxExtent!.clamp(0.0, maxHeight);
    }
    return maxHeight * 0.9;
  }

  Widget _buildSheet(BuildContext context, double availableHeight) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final position = _controller.positionPixels.clamp(0.0, availableHeight);
    final fraction = availableHeight > 0 ? position / availableHeight : 0.0;

    // Report snap changes
    final currentSnap = _controller.currentSnap;
    if (currentSnap != _lastReportedSnap) {
      _lastReportedSnap = currentSnap;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onSnapChanged?.call(currentSnap);
      });
    }

    return Stack(
      children: [
        Positioned(
          bottom: widget.bottomInset,
          left: 0,
          right: 0,
          // The sheet's height is the controller position, so anchoring it to
          // the reserved bottom inset already places its top at that position.
          child: _SheetContent(
            position: position,
            availableHeight: availableHeight,
            fraction: fraction,
            isDark: isDark,
            showDragHandle: widget.showDragHandle,
            handle: widget.handle,
            handleHeight: widget.handleHeight,
            handleColor: widget.handleColor,
            backgroundColor: widget.backgroundColor,
            materialWeight: widget.materialWeight,
            safeAreaTop: widget.safeAreaTop,
            safeAreaBottom: widget.safeAreaBottom,
            onDragUpdate: (delta) => _controller._onDragUpdate(delta),
            onDragEnd: (velocity) =>
                _controller._onDragEnd(velocity, _reduceMotion, this),
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

class _SheetContent extends StatelessWidget {
  const _SheetContent({
    required this.child,
    required this.position,
    required this.availableHeight,
    required this.fraction,
    required this.isDark,
    required this.showDragHandle,
    required this.handle,
    required this.handleHeight,
    required this.handleColor,
    required this.backgroundColor,
    required this.materialWeight,
    required this.safeAreaTop,
    required this.safeAreaBottom,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final Widget child;
  final double position;
  final double availableHeight;
  final double fraction;
  final bool isDark;
  final bool showDragHandle;
  final Widget? handle;
  final double handleHeight;
  final Color? handleColor;
  final Color? backgroundColor;
  final MaterialWeight? materialWeight;
  final bool safeAreaTop;
  final bool safeAreaBottom;
  final ValueChanged<double> onDragUpdate;
  final ValueChanged<double> onDragEnd;

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final double safeTop = safeAreaTop ? mediaQuery.padding.top : 0.0;
    final double safeBottom = safeAreaBottom ? mediaQuery.padding.bottom : 0.0;

    final sheetHeight = position + safeBottom;
    final contentHeight = (sheetHeight - handleHeight - safeTop).clamp(
      0.0,
      double.infinity,
    );

    return Container(
      height: sheetHeight + safeTop,
      decoration: BoxDecoration(
        color: _resolveBackgroundColor(context, isDark),
        borderRadius: AppRadii.sheetBR,
        boxShadow: AppShadows.level3,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (safeTop > 0) SizedBox(height: safeTop),
          if (showDragHandle)
            _DragHandle(
              handle: handle,
              height: handleHeight,
              color: handleColor,
              fraction: fraction,
              isDark: isDark,
              onDragUpdate: onDragUpdate,
              onDragEnd: onDragEnd,
            ),
          Expanded(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.only(bottom: safeBottom),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: contentHeight),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _resolveBackgroundColor(BuildContext context, bool isDark) {
    if (backgroundColor != null) return backgroundColor!;

    if (materialWeight != null) {
      final resolved = AppBlur.resolve(context, materialWeight!);
      return isDark
          ? Colors.white.withValues(alpha: resolved.surfaceAlpha)
          : Colors.black.withValues(alpha: resolved.surfaceAlpha);
    }

    // Default: thick material
    final weight = AppBlur.thickWeight;
    final resolved = AppBlur.resolve(context, weight);
    return isDark
        ? Colors.white.withValues(alpha: resolved.surfaceAlpha)
        : Colors.black.withValues(alpha: resolved.surfaceAlpha);
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({
    required this.handle,
    required this.height,
    required this.color,
    required this.fraction,
    required this.isDark,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final Widget? handle;
  final double height;
  final Color? color;
  final double fraction;
  final bool isDark;
  final ValueChanged<double> onDragUpdate;
  final ValueChanged<double> onDragEnd;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (details) => onDragUpdate(-details.delta.dy),
      onVerticalDragEnd: (details) =>
          onDragEnd(-(details.primaryVelocity ?? 0.0)),
      onVerticalDragCancel: () => onDragEnd(0.0),
      child: SizedBox(
        height: height,
        child: Center(
          child:
              handle ??
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color:
                      color ??
                      (isDark
                          ? Colors.white.withValues(alpha: 0.3)
                          : Colors.black.withValues(alpha: 0.3)),
                  borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
                ),
              ),
        ),
      ),
    );
  }
}
