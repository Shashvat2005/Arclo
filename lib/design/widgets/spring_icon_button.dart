import 'package:flutter/material.dart';
import '../tokens/blur.dart' show AppBlur, MaterialWeight;
import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/radii.dart';
import '../tokens/motion.dart';

/// Spring-driven icon button with interruptible press animation.
class SpringIconButton extends StatefulWidget {
  const SpringIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.selected = false,
    this.tooltip,
    this.semanticLabel,
    this.enabled = true,
    this.hapticType,
    this.size,
    this.iconSize,
    this.backgroundColor,
    this.foregroundColor,
    this.selectedBackgroundColor,
    this.selectedForegroundColor,
    this.showBackground = true,
    this.materialWeight,
  });

  /// The icon to display.
  final Widget icon;

  /// Called when the button is pressed.
  final VoidCallback? onPressed;

  /// Whether the button is in a selected/active state.
  final bool selected;

  /// Optional tooltip text.
  final String? tooltip;

  /// Accessibility label (required for icon-only buttons).
  final String? semanticLabel;

  /// Whether the button is interactive.
  final bool enabled;

  /// Optional haptic feedback type on press.
  final HapticType? hapticType;

  /// Overall button size (touch target).
  final double? size;

  /// Icon size.
  final double? iconSize;

  /// Custom background color (overrides default).
  final Color? backgroundColor;

  /// Custom foreground color (overrides default).
  final Color? foregroundColor;

  /// Custom background color when selected.
  final Color? selectedBackgroundColor;

  /// Custom foreground color when selected.
  final Color? selectedForegroundColor;

  /// Whether to show the background surface.
  final bool showBackground;

  /// Material weight for background (thin, regular, thick).
  final MaterialWeight? materialWeight;

  @override
  State<SpringIconButton> createState() => _SpringIconButtonState();
}

class _SpringIconButtonState extends State<SpringIconButton>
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
    if (!widget.enabled) return;
    _animateToPressed();
  }

  void _activate() {
    widget.onPressed?.call();
    _triggerHaptic();
  }

  void _handleTapCancel() {
    if (!widget.enabled) return;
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

    final buttonSize = widget.size ?? AppSpacing.floatButtonSize;
    final iconSize = widget.iconSize ?? AppSpacing.iconMd;

    final bgColor = _resolveBackgroundColor(colors, isDark);
    final fgColor = _resolveForegroundColor(colors, isDark);
    final shadowColor = _resolveShadowColor(colors);

    final child = AnimatedBuilder(
      animation: _reduceMotion ? _dummyListenable : _controller,
      builder: (context, child) {
        final scale = _reduceMotion ? 1.0 : _scaleAnimation.value;
        return Transform.scale(scale: scale, child: child);
      },
      child: _IconButtonContent(
        icon: widget.icon,
        iconSize: iconSize,
        fgColor: fgColor,
        isSelected: widget.selected,
      ),
    );

    final VoidCallback? activate = widget.enabled ? _activate : null;
    Widget button = Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      onTap: activate,
      excludeSemantics: true,
      selected: widget.selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          excludeFromSemantics: true,
          onTap: activate,
          onFocusChange: (focused) => setState(() => _focused = focused),
          borderRadius: AppRadii.buttonBR,
          onTapDown: widget.enabled ? _handleTapDown : null,
          onTapUp: activate == null ? null : (_) => _animateToReleased(),
          onTapCancel: widget.enabled ? _handleTapCancel : null,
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
            width: buttonSize,
            height: buttonSize,
            decoration: widget.showBackground
                ? BoxDecoration(
                    color: widget.enabled
                        ? bgColor
                        : bgColor.withValues(alpha: AppMotion.disabledOpacity),
                    borderRadius: AppRadii.floatButtonBR,
                    boxShadow: widget.enabled && shadowColor != null
                        ? [
                            BoxShadow(
                              color: shadowColor.withValues(alpha: 0.3),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                            BoxShadow(
                              color: shadowColor.withValues(alpha: 0.15),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                  )
                : null,
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }

    return button;
  }

  Color _resolveBackgroundColor(AppColorsData colors, bool isDark) {
    if (widget.backgroundColor != null) return widget.backgroundColor!;
    if (widget.selected && widget.selectedBackgroundColor != null) {
      return widget.selectedBackgroundColor!;
    }
    if (widget.materialWeight != null) {
      final resolved = AppBlur.resolve(context, widget.materialWeight!);
      return isDark
          ? Colors.white.withValues(alpha: resolved.surfaceAlpha)
          : Colors.black.withValues(alpha: resolved.surfaceAlpha);
    }
    if (widget.selected) {
      return colors.brandSoft;
    }
    return isDark ? colors.materialThin : colors.materialThin;
  }

  Color _resolveForegroundColor(AppColorsData colors, bool isDark) {
    if (widget.foregroundColor != null) return widget.foregroundColor!;
    if (widget.selected && widget.selectedForegroundColor != null) {
      return widget.selectedForegroundColor!;
    }
    if (widget.selected) {
      return colors.brand;
    }
    return colors.textPrimary;
  }

  Color? _resolveShadowColor(AppColorsData colors) {
    if (!widget.showBackground) return null;
    if (widget.selected) {
      return colors.brand.withValues(alpha: 0.3);
    }
    return null;
  }
}

class _IconButtonContent extends StatelessWidget {
  const _IconButtonContent({
    required this.icon,
    required this.iconSize,
    required this.fgColor,
    required this.isSelected,
  });

  final Widget icon;
  final double iconSize;
  final Color fgColor;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    return IconTheme(
      data: IconThemeData(color: fgColor, size: iconSize),
      child: icon,
    );
  }
}

final _dummyListenable = _DummyListenable();

class _DummyListenable extends ChangeNotifier {
  _DummyListenable();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
