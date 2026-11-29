import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A horizontal, snapping picker for evenly spaced values.
///
/// Dragging previews each detent. The settled value is committed once, so a
/// flick through the range does not write each intermediate value to disk.
class ValueWheel extends StatefulWidget {
  const ValueWheel({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.formatValue,
    required this.onChanged,
    required this.onChangeEnd,
  }) : assert(min < max),
       assert(divisions > 0);

  final double value;
  final double min;
  final double max;
  final int divisions;
  final String label;
  final String Function(double) formatValue;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  State<ValueWheel> createState() => _ValueWheelState();
}

class _ValueWheelState extends State<ValueWheel> {
  late int _selected = _indexFor(widget.value);
  late final _controller = FixedExtentScrollController(
    initialItem: _selected,
    keepScrollOffset: false,
  );
  bool _pendingCommit = false;
  bool _syncing = false;
  bool _focused = false;

  bool get _enabled => widget.onChanged != null;

  int _indexFor(double value) =>
      ((value - widget.min) / (widget.max - widget.min) * widget.divisions)
          .round()
          .clamp(0, widget.divisions);

  double _valueAt(int index) =>
      widget.min + (widget.max - widget.min) * (index / widget.divisions);

  @override
  void didUpdateWidget(ValueWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = _indexFor(widget.value);
    if (index == _selected) return;
    _selected = index;
    _pendingCommit = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients || index != _selected) return;
      _syncing = true;
      _controller.jumpToItem(index);
      _syncing = false;
    });
  }

  void _select(int index) {
    if (!_enabled || _syncing || index == _selected) return;
    setState(() {
      _selected = index;
      _pendingCommit = true;
    });
    triggerHaptic(HapticType.selectionClick);
    SystemSound.play(SystemSoundType.click);
    widget.onChanged?.call(_valueAt(index));
  }

  void _commit() {
    if (!_pendingCommit || _syncing) return;
    _pendingCommit = false;
    widget.onChangeEnd?.call(_valueAt(_selected));
  }

  void _moveTo(int index) {
    if (!_enabled || !_controller.hasClients || index == _selected) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToItem(index);
      return;
    }
    _controller.animateToItem(
      index,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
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
    final canDecrease = _enabled && _selected > 0;
    final canIncrease = _enabled && _selected < widget.divisions;
    final extent = MediaQuery.textScalerOf(
      context,
    ).scale(84).clamp(84.0, 132.0);
    final selection = widget.formatValue(_valueAt(_selected));
    final wellShade = Color.alphaBlend(
      colors.textPrimary.withValues(alpha: 0.12),
      colors.surfaceHover,
    );
    final shoulderShade = colors.background.withValues(alpha: 0.93);

    return Semantics(
      label: widget.label,
      value: selection,
      slider: true,
      enabled: _enabled,
      onDecrease: canDecrease ? () => _moveTo(_selected - 1) : null,
      decreasedValue: canDecrease
          ? widget.formatValue(_valueAt(_selected - 1))
          : null,
      onIncrease: canIncrease ? () => _moveTo(_selected + 1) : null,
      increasedValue: canIncrease
          ? widget.formatValue(_valueAt(_selected + 1))
          : null,
      child: CallbackShortcuts(
        bindings: {
          if (canDecrease)
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _moveTo(_selected - 1),
          if (canIncrease)
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _moveTo(_selected + 1),
        },
        child: Focus(
          canRequestFocus: _enabled,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: ExcludeSemantics(
            child: MouseRegion(
              cursor: _enabled ? SystemMouseCursors.grab : MouseCursor.defer,
              child: Container(
                width: double.infinity,
                height: 76,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      wellShade,
                      colors.surfaceHover,
                      colors.surfaceBase,
                      wellShade,
                    ],
                    stops: const [0, 0.20, 0.62, 1],
                  ),
                  borderRadius: AppRadii.mdBR,
                  border: Border.all(
                    color: _focused ? colors.brand : colors.borderStrong,
                    width: _focused ? 2 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      top: 0,
                      bottom: 0,
                      width: extent,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.brandSoft.withValues(alpha: 0.25),
                            border: Border.symmetric(
                              vertical: BorderSide(color: colors.borderStrong),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: RotatedBox(
                        quarterTurns: -1,
                        child: NotificationListener<ScrollEndNotification>(
                          onNotification: (notification) {
                            if (notification.depth == 0) _commit();
                            return false;
                          },
                          child: ListWheelScrollView.useDelegate(
                            controller: _controller,
                            dragStartBehavior: DragStartBehavior.down,
                            scrollBehavior: ScrollConfiguration.of(context)
                                .copyWith(
                                  scrollbars: false,
                                  dragDevices: {
                                    ...ScrollConfiguration.of(
                                      context,
                                    ).dragDevices,
                                    PointerDeviceKind.mouse,
                                  },
                                ),
                            physics: _enabled
                                ? const FixedExtentScrollPhysics()
                                : const NeverScrollableScrollPhysics(),
                            itemExtent: extent,
                            diameterRatio: 1.65,
                            perspective: 0.003,
                            overAndUnderCenterOpacity: 0.82,
                            onSelectedItemChanged: _select,
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: widget.divisions + 1,
                              builder: (context, index) {
                                final selected = index == _selected;
                                return RotatedBox(
                                  quarterTurns: 1,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: _enabled
                                        ? () => _moveTo(index)
                                        : null,
                                    child: _WheelDetent(
                                      label: widget.formatValue(
                                        _valueAt(index),
                                      ),
                                      selected: selected,
                                      enabled: _enabled,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                shoulderShade,
                                shoulderShade.withValues(alpha: 0),
                                shoulderShade.withValues(alpha: 0),
                                shoulderShade,
                              ],
                              stops: const [0, 0.12, 0.88, 1],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 1,
                      child: IgnorePointer(
                        child: Icon(
                          Icons.arrow_drop_down_rounded,
                          color: _enabled ? colors.brand : colors.textTertiary,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WheelDetent extends StatelessWidget {
  const _WheelDetent({
    required this.label,
    required this.selected,
    required this.enabled,
  });

  final String label;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.tight),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: AppTypography.labelLarge.copyWith(
                    color: enabled ? colors.textPrimary : colors.textSecondary,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: double.infinity,
          height: 11,
          child: CustomPaint(
            painter: _WheelTicks(
              color: colors.textTertiary.withValues(alpha: 0.45),
              centerColor: enabled && selected
                  ? colors.brand
                  : colors.textTertiary,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.tight),
      ],
    );
  }
}

class _WheelTicks extends CustomPainter {
  const _WheelTicks({required this.color, required this.centerColor});

  final Color color;
  final Color centerColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var index = 0; index < 5; index++) {
      final center = index == 2;
      final x = size.width * (index + 0.5) / 5;
      paint.color = center ? centerColor : color;
      paint.strokeWidth = center ? 2 : 1;
      canvas.drawLine(Offset(x, size.height), Offset(x, center ? 1 : 6), paint);
    }
  }

  @override
  bool shouldRepaint(_WheelTicks oldDelegate) =>
      oldDelegate.color != color || oldDelegate.centerColor != centerColor;
}
