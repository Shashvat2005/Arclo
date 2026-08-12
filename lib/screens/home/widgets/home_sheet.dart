import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/blur.dart';
import 'package:flutter/material.dart';

/// A Home-specific bottom sheet with predefined snap points and styling.
/// Wraps [SpringSheet] with Home-specific configuration.
class HomeSheet extends StatelessWidget {
  const HomeSheet({
    super.key,
    required this.child,
    this.controller,
    this.snapConfigs,
    this.handle,
    this.handleHeight,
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
  final List<SpringSheetSnapConfig>? snapConfigs;

  /// Custom drag handle widget.
  final Widget? handle;

  /// Height of the drag handle area.
  final double? handleHeight;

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

  /// Fixed inset from the screen bottom, typically used to clear floating UI.
  final double bottomInset;

  /// Minimum extent override.
  final double? minExtent;

  /// Maximum extent override.
  final double? maxExtent;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final effectiveSnapConfigs =
        snapConfigs ??
        [
          SpringSheetSnapConfig(
            snapPoint: SpringSheetSnapPoint.collapsed,
            fraction: AppSpacing.homeSheetCollapsedFraction,
          ),
          SpringSheetSnapConfig(
            snapPoint: SpringSheetSnapPoint.half,
            fraction: AppSpacing.homeSheetHalfFraction,
          ),
          SpringSheetSnapConfig(
            snapPoint: SpringSheetSnapPoint.expanded,
            fraction: AppSpacing.homeSheetExpandedFraction,
          ),
        ];

    final effectiveMaterialWeight = materialWeight ?? AppBlur.regularWeight;

    final effectiveBackgroundColor =
        backgroundColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));

    return SpringSheet(
      controller: controller,
      snapConfigs: effectiveSnapConfigs,
      handle: handle,
      handleHeight: handleHeight ?? AppSpacing.homeSheetHandleHeight,
      handleColor: handleColor,
      backgroundColor: effectiveBackgroundColor,
      materialWeight: effectiveMaterialWeight,
      showDragHandle: showDragHandle,
      onSnapChanged: onSnapChanged,
      safeAreaTop: safeAreaTop,
      safeAreaBottom: safeAreaBottom,
      bottomInset: bottomInset,
      minExtent: minExtent,
      maxExtent: maxExtent,
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.homeSheetBorderRadius),
        ),
        child: child,
      ),
    );
  }
}

/// Pre-configured snap points for the Home sheet.
const homeSheetSnapConfigs = [
  SpringSheetSnapConfig(
    snapPoint: SpringSheetSnapPoint.collapsed,
    fraction: AppSpacing.homeSheetCollapsedFraction,
  ),
  SpringSheetSnapConfig(
    snapPoint: SpringSheetSnapPoint.half,
    fraction: AppSpacing.homeSheetHalfFraction,
  ),
  SpringSheetSnapConfig(
    snapPoint: SpringSheetSnapPoint.expanded,
    fraction: AppSpacing.homeSheetExpandedFraction,
  ),
];
