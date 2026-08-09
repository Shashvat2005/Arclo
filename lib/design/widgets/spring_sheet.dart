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
    SpringSheetSnapConfig(
      snapPoint: SpringSheetSnapPoint.half,
      fraction: 0.5,
    ),
    SpringSheetSnapConfig(
      snapPoint: SpringSheetSnapPoint.expanded,
      fraction: 0.9,
    ),
  ];
}

/// Controller for programmatically controlling the sheet.
class SpringSheetController extends ChangeNotifier {
  SpringSheetController({
    this.initialSnap = SpringSheetSnapPoint.collapsed,
  }) : _currentSnap = initialSnap;

  final SpringSheetSnapPoint initialSnap;
  SpringSheetSnapPoint _currentSnap;
  double _position = 0.0;
  double _velocity = 0.0;
  bool _isDragging = false;
  bool _isAnimating = false;
  List<SpringSheetSnapConfig> _snapConfigs = SpringSheetSnapConfig.defaults;
  double _availableHeight = 0.0;

  void _updateSnapConfigs(List<SpringSheetSnapConfig> configs) {
    _snapConfigs = configs.where((c) => c.enabled).toList();
    _snapConfigs.sort((a, b) => a.fraction.compareTo(b.fraction));
  }

  void _setAvailableHeight(double height) {
    _availableHeight = height;
    _updatePositionFromSnap(_currentSnap);
  }

  void _updatePositionFromSnap(SpringSheetSnapPoint snap) {
    final config = _snapConfigs.firstWhere(
      (c) => c.snapPoint == snap,
      orElse: () => _snapConfigs.first,
    );
    _position = config.fraction * _availableHeight;
    _currentSnap = snap;
    notifyListeners();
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
    _animateToSnap(snap);
  }

  /// Expand to full.
  void expand() => snapTo(SpringSheetSnapPoint.expanded);

  /// Collapse to peek.
  void collapse() => snapTo(SpringSheetSnapPoint.collapsed);

  /// Go to half position.
  void half() => snapTo(SpringSheetSnapPoint.half);

  void _animateToSnap(SpringSheetSnapPoint snap) {
    final config = _snapConfigs.firstWhere(
      (c) => c.snapPoint == snap,
      orElse: () => _snapConfigs.first,
    );
    final target = config.fraction * _availableHeight;
    _animateTo(target);
  }

  void _animateTo(double target, {TickerProvider? vsync, bool reduceMotion = false}) {
    if (vsync == null) return;
    _isAnimating = true;
    _velocity = 0.0;
    notifyListeners();

    final springSpec = AppMotion.sheet.resolveReduced(reduceMotion);

    if (reduceMotion) {
      _position = target;
      _currentSnap = _nearestSnap(target);
      _isAnimating = false;
      notifyListeners();
      return;
    }

    final simulation = springSpec.simulation(
      from: _position,
      to: target,
      velocity: _velocity,
    );

    final controller = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 1),
    );

    controller.animateWith(simulation).then((_) {
      _position = target;
      _currentSnap = _nearestSnap(target);
      _isAnimating = false;
      _velocity = 0.0;
      notifyListeners();
      controller.dispose();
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
    notifyListeners();
  }

  /// Called by the state when drag ends.
  void _onDragEnd(double velocity, bool reduceMotion, TickerProvider vsync) {
    _velocity = velocity;
    _isDragging = false;

    if (reduceMotion) {
      final targetSnap = _nearestSnap(_position);
      _animateToSnap(targetSnap);
      return;
    }

    // Project momentum to find landing point
    final projected = _projectPosition(_position, velocity);
    _animateTo(projected, vsync: vsync, reduceMotion: reduceMotion);
  }

  double _projectPosition(double current, double velocity) {
    // Apple's projection formula: v/1000 * d / (1-d) where d ≈ 0.998
    const decelerationRate = 0.998;
    final projection = (velocity / 1000) * decelerationRate / (1 - decelerationRate);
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

  /// Minimum extent override.
  final double? minExtent;

  /// Maximum extent override.
  final double? maxExtent;

  @override
  State<SpringSheet> createState() => _SpringSheetState();
}

class _SpringSheetState extends State<SpringSheet> with SingleTickerProviderStateMixin {
  late SpringSheetController _controller;
  bool _reduceMotion = false;
  SpringSheetSnapPoint? _lastReportedSnap;
  Offset? _dragStart;
  double _dragStartPosition = 0.0;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? SpringSheetController();
    _controller._updateSnapConfigs(widget.snapConfigs);
  }

  @override
  void didUpdateWidget(SpringSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller._updateSnapConfigs(widget.snapConfigs);
    if (widget.controller != oldWidget.controller) {
      _controller = widget.controller ?? SpringSheetController();
      _controller._updateSnapConfigs(widget.snapConfigs);
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reduceMotion = MediaQuery.of(context).disableAnimations;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = _calculateAvailableHeight(constraints);
        _controller._setAvailableHeight(availableHeight);

        return Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          behavior: HitTestBehavior.translucent,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return _buildSheet(context, availableHeight);
            },
          ),
        );
      },
    );
  }

  double _calculateAvailableHeight(BoxConstraints constraints) {
    final mediaQuery = MediaQuery.of(context);
    final safeTop = widget.safeAreaTop ? mediaQuery.padding.top : 0;
    final safeBottom = widget.safeAreaBottom ? mediaQuery.padding.bottom : 0;
    final maxHeight = constraints.maxHeight - safeTop - safeBottom;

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
          bottom: 0,
          left: 0,
          right: 0,
          child: Transform.translate(
            offset: Offset(0, availableHeight - position),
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
              child: widget.child,
              safeAreaTop: widget.safeAreaTop,
              safeAreaBottom: widget.safeAreaBottom,
            ),
          ),
        ),
      ],
    );
  }

  // Drag gesture handling
  void _onPointerDown(PointerDownEvent event) {
    _dragStart = event.position;
    _dragStartPosition = _controller.positionPixels;
    _controller._onDragUpdate(0); // Sets isDragging = true
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_dragStart == null || !_controller.isDragging) return;

    final delta = _dragStart!.dy - event.position.dy; // Positive = drag up
    final newPosition = (_dragStartPosition + delta).clamp(0.0, _controller.availableHeight).toDouble();

    // Apply rubber-band resistance at boundaries
    double constrainedPosition;
    if (newPosition < 0) {
      constrainedPosition = _rubberBand((-newPosition).toDouble(), _controller.availableHeight);
      constrainedPosition = -constrainedPosition;
    } else if (newPosition > _controller.availableHeight) {
      final overshoot = (newPosition - _controller.availableHeight).toDouble();
      constrainedPosition = _controller.availableHeight + _rubberBand(overshoot, _controller.availableHeight);
    } else {
      constrainedPosition = newPosition;
    }

    _controller._position = constrainedPosition;
    _controller.notifyListeners();
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!_controller.isDragging) return;
    _dragStart = null;
    _controller._onDragEnd(0, _reduceMotion, this); // Velocity calculation would need pointer history
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _onPointerUp(PointerUpEvent(pointer: event.pointer, position: event.position));
  }

  double _rubberBand(double overshoot, double dimension) {
    // Apple's rubber-band formula
    const constant = 0.55;
    return (overshoot * dimension * constant) / (dimension + constant * overshoot);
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

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final double safeTop = safeAreaTop ? mediaQuery.padding.top : 0.0;
    final double safeBottom = safeAreaBottom ? mediaQuery.padding.bottom : 0.0;

    final sheetHeight = position + safeBottom;
    final contentHeight = sheetHeight - handleHeight - safeTop;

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
  });

  final Widget? handle;
  final double height;
  final Color? color;
  final double fraction;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Center(
        child: handle ??
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: color ??
                    (isDark
                        ? Colors.white.withValues(alpha: 0.3)
                        : Colors.black.withValues(alpha: 0.3)),
                borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
              ),
            ),
      ),
    );
  }
}