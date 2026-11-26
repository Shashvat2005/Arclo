import 'package:flutter/material.dart';
import '../tokens/blur.dart' show AppBlur, MaterialWeight;
import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/radii.dart';
import '../tokens/motion.dart';
import '../map_contrast.dart';
import 'liquid_glass_surface.dart';

/// A map-specific floating button built on SpringIconButton principles.
class MapFloatButton extends StatefulWidget {
  const MapFloatButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.selected = false,
    this.tooltip,
    this.semanticLabel,
    this.enabled = true,
    this.hapticType,
    this.isActive = false,
    this.backgroundColor,
    this.foregroundColor,
    this.selectedBackgroundColor,
    this.selectedForegroundColor,
    this.size,
    this.iconSize,
    this.materialWeight,
    this.showShadow = true,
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

  /// Whether the button represents an active toggle state (e.g., follow mode).
  final bool isActive;

  /// Custom background color.
  final Color? backgroundColor;

  /// Custom foreground color.
  final Color? foregroundColor;

  /// Custom background color when selected/active.
  final Color? selectedBackgroundColor;

  /// Custom foreground color when selected/active.
  final Color? selectedForegroundColor;

  /// Overall button size (touch target).
  final double? size;

  /// Icon size.
  final double? iconSize;

  /// Material weight for the background surface.
  final MaterialWeight? materialWeight;

  /// Whether to show shadow.
  final bool showShadow;

  @override
  State<MapFloatButton> createState() => _MapFloatButtonState();
}

class _MapFloatButtonState extends State<MapFloatButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  // The controller runs 0 (at rest) to 1 (fully pressed); [_scaleAnimation]
  // maps that onto 1.0 -> AppMotion.pressScale. It used to be driven in scale
  // space — released to 1.0, pressed to pressScale — which the tween then
  // mapped a second time, so a released button settled at pressScale and a
  // pressed one at 0.9436. Every button in the app shrank on its first tap
  // and stayed shrunk.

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
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final pressSpec = AppMotion.press.resolveReduced(reduceMotion);

    if (reduceMotion) {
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
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final pressSpec = AppMotion.press.resolveReduced(reduceMotion);

    if (reduceMotion) {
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
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    // Present only when this button floats over a map. Away from one it stays
    // null and the button keeps its original theme-driven treatment.
    final palette = MapControlPalette.maybeOf(context);

    final buttonSize = widget.size ?? AppSpacing.floatButtonSize;
    final iconSize = widget.iconSize ?? AppSpacing.iconMd;

    final bgColor = _resolveBackgroundColor(colors, isDark, palette);
    final glass =
        palette != null &&
        widget.enabled &&
        widget.materialWeight == null &&
        widget.backgroundColor == null &&
        widget.selectedBackgroundColor == null;
    final fgColor = _resolveForegroundColor(colors, isDark, palette);
    final shadowColor = _resolveShadowColor(colors, palette);

    Widget pressFeedback(Widget child) {
      if (reduceMotion) return child;
      return AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnimation.value,
          transformHitTests: false,
          child: child,
        ),
        child: child,
      );
    }

    final content = _MapFloatButtonContent(
      icon: widget.icon,
      iconSize: iconSize,
      fgColor: fgColor,
      isSelected: widget.selected || widget.isActive,
    );

    final VoidCallback? activate = widget.enabled ? _activate : null;
    Widget button = Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel ?? widget.tooltip,
      onTap: activate,
      excludeSemantics: true,
      selected: widget.selected || widget.isActive,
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
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 100),
            curve: Curves.easeOut,
            width: buttonSize,
            height: buttonSize,
            decoration: glass
                ? null
                : BoxDecoration(
                    color: widget.enabled
                        ? bgColor
                        : bgColor.withValues(alpha: AppMotion.disabledOpacity),
                    borderRadius: AppRadii.floatButtonBR,
                    boxShadow:
                        widget.enabled &&
                            widget.showShadow &&
                            shadowColor != null
                        ? [
                            BoxShadow(
                              color: shadowColor.withValues(alpha: 0.3),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: shadowColor.withValues(alpha: 0.15),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : widget.showShadow
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.1),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : null,
                    border: Border.all(
                      color: _resolveBorderColor(colors, isDark, palette),
                      width: 1,
                    ),
                  ),
            alignment: Alignment.center,
            child: glass ? content : pressFeedback(content),
          ),
        ),
      ),
    );

    if (glass) {
      button = pressFeedback(
        LiquidGlassSurface(
          borderRadius: AppRadii.pillBR,
          tint: bgColor.a == 1 ? bgColor.withValues(alpha: 0.93) : bgColor,
          showShadow: widget.showShadow,
          child: button,
        ),
      );
    }

    if (widget.tooltip != null) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }

    return button;
  }

  Color _resolveBackgroundColor(
    AppColorsData colors,
    bool isDark,
    MapControlPalette? palette,
  ) {
    if (widget.backgroundColor != null) return widget.backgroundColor!;
    if ((widget.selected || widget.isActive) &&
        widget.selectedBackgroundColor != null) {
      return widget.selectedBackgroundColor!;
    }
    // Over a map, what is behind the button decides how it paints — a
    // translucent black wash is invisible against a night map and illegible
    // against satellite imagery.
    if (palette != null && widget.materialWeight == null) {
      return widget.selected || widget.isActive
          ? palette.selectedBackground
          : palette.background;
    }
    if (widget.materialWeight != null) {
      final resolved = AppBlur.resolve(context, widget.materialWeight!);
      return isDark
          ? Colors.white.withValues(alpha: resolved.surfaceAlpha)
          : Colors.black.withValues(alpha: resolved.surfaceAlpha);
    }
    if (widget.selected || widget.isActive) {
      return colors.brandSoft;
    }
    final weight = AppBlur.regularWeight;
    final resolved = AppBlur.resolve(context, weight);
    return isDark
        ? Colors.white.withValues(alpha: resolved.surfaceAlpha)
        : Colors.black.withValues(alpha: resolved.surfaceAlpha);
  }

  Color _resolveForegroundColor(
    AppColorsData colors,
    bool isDark,
    MapControlPalette? palette,
  ) {
    if (widget.foregroundColor != null) return widget.foregroundColor!;
    if ((widget.selected || widget.isActive) &&
        widget.selectedForegroundColor != null) {
      return widget.selectedForegroundColor!;
    }
    if (palette != null) {
      if (!widget.enabled) return palette.disabledForeground;
      return widget.selected || widget.isActive
          ? palette.selectedForeground
          : palette.foreground;
    }
    if (widget.selected || widget.isActive) {
      return colors.brand;
    }
    return colors.textPrimary;
  }

  Color? _resolveShadowColor(AppColorsData colors, MapControlPalette? palette) {
    if (palette != null) return palette.shadow;
    if (widget.selected || widget.isActive) {
      return colors.brand;
    }
    return null;
  }

  Color _resolveBorderColor(
    AppColorsData colors,
    bool isDark,
    MapControlPalette? palette,
  ) {
    if (palette != null) return palette.border;
    if (widget.selected || widget.isActive) {
      return colors.brand.withValues(alpha: 0.5);
    }
    return isDark
        ? Colors.white.withValues(alpha: 0.15)
        : Colors.black.withValues(alpha: 0.1);
  }
}

class _MapFloatButtonContent extends StatelessWidget {
  const _MapFloatButtonContent({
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
