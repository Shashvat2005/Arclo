import 'package:flutter/material.dart';
import '../tokens/typography.dart';
import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/radii.dart';

/// Visual variant for the live stat.
enum LiveStatVariant {
  /// Primary stat (large, prominent).
  primary,

  /// Secondary stat (smaller, less prominent).
  secondary,

  /// Compact stat (minimal, for tight grids).
  compact,
}

/// A live statistic display with optional animated value changes.
class LiveStat extends StatelessWidget {
  const LiveStat({
    super.key,
    required this.value,
    this.unit,
    required this.label,
    this.variant = LiveStatVariant.primary,
    this.isHighlight = false,
    this.trend,
    this.semanticLabel,
    this.valueStyle,
    this.labelStyle,
    this.unitStyle,
  });

  /// The numeric value to display.
  final String value;

  /// Optional unit (e.g., "km/h", "km", "m").
  final String? unit;

  /// Descriptive label.
  final String label;

  /// Visual variant.
  final LiveStatVariant variant;

  /// Whether to highlight this stat (e.g., current speed).
  final bool isHighlight;

  /// Optional trend indicator.
  final LiveStatTrend? trend;

  /// Accessibility label.
  final String? semanticLabel;

  /// Custom value text style.
  final TextStyle? valueStyle;

  /// Custom label text style.
  final TextStyle? labelStyle;

  /// Custom unit text style.
  final TextStyle? unitStyle;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final (valueTextStyle, labelTextStyle, unitTextStyle, containerPadding, spacing) =
        _resolveStyles(context, colors, isDark);

    final valueWidget = _AnimatedValue(
      value: value,
      style: valueStyle ?? valueTextStyle,
      reduceMotion: reduceMotion,
    );

    final children = <Widget>[
      if (trend != null) _TrendIndicator(trend: trend!, color: colors),
      valueWidget,
      if (unit != null) ...[
        SizedBox(width: spacing),
        Text(
          unit!,
          style: unitStyle ?? unitTextStyle,
        ),
      ],
    ];

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: children,
        ),
        SizedBox(height: variant == LiveStatVariant.compact ? 2 : 4),
        Text(
          label,
          style: labelStyle ?? labelTextStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );

    Widget result = Semantics(
      label: semanticLabel ?? '$label: $value${unit != null ? ' $unit' : ''}',
      child: content,
    );

    if (isHighlight && variant == LiveStatVariant.primary) {
      result = Container(
        padding: containerPadding,
        decoration: BoxDecoration(
          color: colors.brandSoft,
          borderRadius: AppRadii.statChipBR,
          border: Border.all(color: colors.brand.withValues(alpha: 0.3), width: 1),
        ),
        child: content,
      );
    }

    return result;
  }

  (TextStyle, TextStyle, TextStyle, EdgeInsetsGeometry, double) _resolveStyles(
    BuildContext context,
    AppColorsData colors,
    bool isDark,
  ) {
    switch (variant) {
      case LiveStatVariant.primary:
        return (
          AppTypography.monoLarge.copyWith(
            color: isHighlight ? colors.brand : colors.textPrimary,
            fontWeight: FontWeight.w800,
          ),
          AppTypography.labelSmall.copyWith(
            color: isDark ? colors.textTertiary : colors.textSecondary,
          ),
          AppTypography.labelSmall.copyWith(
            color: isDark ? colors.textTertiary : colors.textSecondary,
          ),
          EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          AppSpacing.sm,
        );
      case LiveStatVariant.secondary:
        return (
          AppTypography.monoMedium.copyWith(
            color: isHighlight ? colors.brand : colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
          AppTypography.labelSmall.copyWith(
            color: isDark ? colors.textTertiary : colors.textSecondary,
          ),
          AppTypography.labelSmall.copyWith(
            color: isDark ? colors.textTertiary : colors.textSecondary,
          ),
          EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          AppSpacing.xs,
        );
      case LiveStatVariant.compact:
        return (
          AppTypography.monoSmall.copyWith(
            color: isHighlight ? colors.brand : colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
          AppTypography.labelSmall.copyWith(
            color: isDark ? colors.textTertiary : colors.textSecondary,
            fontSize: 10,
          ),
          AppTypography.labelSmall.copyWith(
            color: isDark ? colors.textTertiary : colors.textSecondary,
            fontSize: 10,
          ),
          EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xs,
          ),
          2.0,
        );
    }
  }
}

/// Trend direction for live stats.
enum LiveStatTrend {
  /// Value is increasing.
  up,

  /// Value is decreasing.
  down,

  /// Value is stable.
  neutral,
}

class _TrendIndicator extends StatelessWidget {
  const _TrendIndicator({required this.trend, required this.color});

  final LiveStatTrend trend;
  final AppColorsData color;

  @override
  Widget build(BuildContext context) {
    final (icon, trendColor) = switch (trend) {
      LiveStatTrend.up => (Icons.trending_up_rounded, color.success),
      LiveStatTrend.down => (Icons.trending_down_rounded, color.error),
      LiveStatTrend.neutral => (Icons.trending_flat_rounded, color.textTertiary),
    };

    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Icon(
        icon,
        size: 12,
        color: trendColor,
      ),
    );
  }
}

/// Animated value text that smoothly transitions between values.
class _AnimatedValue extends StatefulWidget {
  const _AnimatedValue({
    required this.value,
    required this.style,
    required this.reduceMotion,
  });

  final String value;
  final TextStyle style;
  final bool reduceMotion;

  @override
  State<_AnimatedValue> createState() => _AnimatedValueState();
}

class _AnimatedValueState extends State<_AnimatedValue> with SingleTickerProviderStateMixin {
  late String _displayValue;
  late AnimationController _controller;
  late CurvedAnimation _opacityAnimation;

  @override
  void initState() {
    super.initState();
    _displayValue = widget.value;
    // Rests fully opaque. The value is the whole point of the widget, so a
    // controller sitting at zero would leave it invisible until it happened
    // to change — and invisible again the moment it settled.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      value: 1.0,
    );
    _opacityAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
    );
  }

  @override
  void didUpdateWidget(_AnimatedValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Compared against what is on screen, not against the previous widget:
    // a rebuild part-way through a swap must not restart the fade.
    if (widget.value == _displayValue) return;

    if (widget.reduceMotion) {
      setState(() => _displayValue = widget.value);
      return;
    }

    // Fade the old value out, swap it, fade the new one back in. Whichever
    // callback wins an interrupted swap shows the latest value and ends the
    // animation opaque.
    _controller.reverse().then((_) {
      if (!mounted) return;
      setState(() => _displayValue = widget.value);
      _controller.forward();
    });
  }

  @override
  void dispose() {
    _opacityAnimation.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(_displayValue, style: widget.style);

    return widget.reduceMotion
        ? text
        : FadeTransition(opacity: _opacityAnimation, child: text);
  }
}