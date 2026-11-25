import 'package:flutter/material.dart';
import '../tokens/colors.dart';
import '../tokens/typography.dart';
import '../tokens/spacing.dart';
import '../tokens/radii.dart';
import '../tokens/motion.dart';

/// Button visual variant.
enum SpringButtonVariant {
  /// Primary brand action.
  primary,

  /// Secondary action with outline.
  secondary,

  /// Destructive action (delete, etc.).
  destructive,

  /// Subtle/ghost action.
  subtle,
}

/// Spring-driven button with interruptible press animation and optional haptics.
class SpringButton extends StatefulWidget {
  const SpringButton({
    super.key,
    required this.onPressed,
    required this.label,
    this.variant = SpringButtonVariant.primary,
    this.leadingIcon,
    this.trailingIcon,
    this.isLoading = false,
    this.enabled = true,
    this.fullWidth = false,
    this.semanticLabel,
    this.hapticType,
    this.minWidth,
    this.height,
  });

  /// Called when the button is pressed (on tap up inside bounds).
  final VoidCallback? onPressed;

  /// Button text label.
  final String label;

  /// Visual variant.
  final SpringButtonVariant variant;

  /// Optional leading icon.
  final Widget? leadingIcon;

  /// Optional trailing icon.
  final Widget? trailingIcon;

  /// Shows loading spinner and disables interaction.
  final bool isLoading;

  /// Whether the button is interactive.
  final bool enabled;

  /// Whether the button should expand to fill available width.
  final bool fullWidth;

  /// Accessibility label (defaults to [label]).
  final String? semanticLabel;

  /// Optional haptic feedback type on press.
  final HapticType? hapticType;

  /// Minimum width override.
  final double? minWidth;

  /// Height override.
  final double? height;

  @override
  State<SpringButton> createState() => _SpringButtonState();
}

class _SpringButtonState extends State<SpringButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  // The controller runs 0 (at rest) to 1 (fully pressed); [_scaleAnimation]
  // maps that onto 1.0 -> AppMotion.pressScale. It used to be driven in scale
  // space — released to 1.0, pressed to pressScale — which the tween then
  // mapped a second time, so a released button settled at pressScale and a
  // pressed one at 0.9436. Every button in the app shrank on its first tap
  // and stayed shrunk.
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1),
    );

    _scaleAnimation = _controller.drive(
      Tween<double>(begin: 1.0, end: AppMotion.pressScale),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.of(context).disableAnimations;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if (!widget.enabled || widget.isLoading) return;
    _animateToPressed();
  }

  void _activate() {
    widget.onPressed?.call();
    _triggerHaptic();
  }

  void _handleTapCancel() {
    if (!widget.enabled || widget.isLoading) return;
    _animateToReleased();
  }

  void _animateToPressed() {
    final pressSpec = AppMotion.press.resolveReduced(_reduceMotion);

    if (_reduceMotion) {
      _controller.value = 1.0;
      return;
    }

    final springSim = pressSpec.simulation(
      from: _controller.value,
      to: 1.0,
      velocity: _controller.velocity,
    );
    _controller.animateWith(springSim);
  }

  void _animateToReleased() {
    final pressSpec = AppMotion.press.resolveReduced(_reduceMotion);

    if (_reduceMotion) {
      _controller.value = 0.0;
      return;
    }

    final springSim = pressSpec.simulation(
      from: _controller.value,
      to: 0.0,
      velocity: _controller.velocity,
    );
    _controller.animateWith(springSim);
  }

  void _triggerHaptic() {
    if (widget.hapticType != null) {
      triggerHaptic(widget.hapticType!);
    }
  }

  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final (bgColor, fgColor, borderColor, shadowColor) = _resolveColors(
      colors,
      isDark,
    );

    final child = AnimatedBuilder(
      animation: _reduceMotion ? _dummyListenable : _controller,
      builder: (context, child) {
        final scale = _reduceMotion ? 1.0 : _scaleAnimation.value;
        return Transform.scale(scale: scale, child: child);
      },
      child: _ButtonContent(
        label: widget.label,
        leadingIcon: widget.leadingIcon,
        trailingIcon: widget.trailingIcon,
        isLoading: widget.isLoading,
        fgColor: fgColor,
        textStyle: _resolveTextStyle(),
      ),
    );

    final VoidCallback? activate = widget.enabled && !widget.isLoading
        ? _activate
        : null;
    final button = Semantics(
      button: true,
      enabled: widget.enabled && !widget.isLoading,
      label: widget.semanticLabel ?? widget.label,
      onTap: activate,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          excludeFromSemantics: true,
          onTap: activate,
          onFocusChange: (focused) => setState(() => _focused = focused),
          borderRadius: AppRadii.buttonBR,
          onTapDown: widget.enabled && !widget.isLoading
              ? _handleTapDown
              : null,
          onTapUp: activate == null ? null : (_) => _animateToReleased(),
          onTapCancel: widget.enabled && !widget.isLoading
              ? _handleTapCancel
              : null,
          child: AnimatedContainer(
            foregroundDecoration: _focused
                ? BoxDecoration(
                    border: Border.all(color: fgColor, width: 2),
                    borderRadius: AppRadii.buttonBR,
                  )
                : null,
            duration: _reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 100),
            curve: Curves.easeOut,
            constraints: BoxConstraints(
              minWidth:
                  widget.minWidth ?? (widget.fullWidth ? double.infinity : 0),
              minHeight: widget.height ?? AppSpacing.actionButtonHeight,
            ),
            decoration: BoxDecoration(
              color: widget.enabled
                  ? bgColor
                  : bgColor.withValues(alpha: AppMotion.disabledOpacity),
              borderRadius: AppRadii.buttonBR,
              border: borderColor != null
                  ? Border.all(color: borderColor, width: 1.5)
                  : null,
              boxShadow: widget.enabled && shadowColor != null
                  ? [
                      BoxShadow(
                        color: shadowColor,
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                      BoxShadow(
                        color: shadowColor.withValues(alpha: 0.3),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            padding: AppSpacing.button,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );

    if (widget.fullWidth) {
      return SizedBox(width: double.infinity, child: button);
    }
    return button;
  }

  TextStyle _resolveTextStyle() {
    return AppTypography.labelLarge.copyWith(
      fontSize: _reduceMotion ? AppTypography.labelLarge.fontSize : null,
    );
  }

  (Color, Color, Color?, Color?) _resolveColors(
    AppColorsData colors,
    bool isDark,
  ) {
    switch (widget.variant) {
      case SpringButtonVariant.primary:
        return (
          colors.brand,
          colors.textOnBrand,
          null,
          colors.brand.withValues(alpha: 0.35),
        );
      case SpringButtonVariant.secondary:
        return (
          isDark ? colors.surfaceBase : Colors.white,
          colors.textPrimary,
          colors.border,
          null,
        );
      case SpringButtonVariant.destructive:
        return (
          colors.error,
          colors.textOnBrand,
          null,
          colors.error.withValues(alpha: 0.35),
        );
      case SpringButtonVariant.subtle:
        return (Colors.transparent, colors.brand, null, null);
    }
  }
}

/// Dummy listenable for reduced motion mode.
class _DummyListenable extends ChangeNotifier {
  _DummyListenable();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

final _dummyListenable = _DummyListenable();

class _ButtonContent extends StatelessWidget {
  const _ButtonContent({
    required this.label,
    required this.leadingIcon,
    required this.trailingIcon,
    required this.isLoading,
    required this.fgColor,
    required this.textStyle,
  });

  final String label;
  final Widget? leadingIcon;
  final Widget? trailingIcon;
  final bool isLoading;
  final Color fgColor;
  final TextStyle textStyle;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(fgColor),
        ),
      );
    }

    final children = <Widget>[];
    if (leadingIcon != null) {
      children.add(leadingIcon!);
      children.add(SizedBox(width: AppSpacing.sm));
    }
    children.add(
      // Flexible for the ellipsis to mean anything: inside a Row that sizes to
      // its children, an unbounded Text takes its natural width and overflows
      // instead of truncating, which is what a long label at an accessibility
      // text size used to do.
      Flexible(
        child: Text(
          label,
          style: textStyle.copyWith(color: fgColor),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    if (trailingIcon != null) {
      children.add(SizedBox(width: AppSpacing.sm));
      children.add(trailingIcon!);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: children,
    );
  }
}
