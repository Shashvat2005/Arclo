import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip_analysis.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_route_map.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_stats_card.dart';
import 'package:flutter/material.dart';

/// Full-screen presentation of a trip's route.
///
/// Renders the same [TripRouteMap] as the embedded card with its height
/// released, so route drawing, markers, framing and interaction all come from
/// one implementation. Nothing is recomputed: the caller passes the points,
/// the layer, and the already-built [TripAnalysis].
class TripMapScreen extends StatelessWidget {
  const TripMapScreen({
    super.key,
    required this.rawPoints,
    required this.filteredPoints,
    required this.layer,
    this.analysis,
    this.title,
  });

  final List<LocationPoint> rawPoints;
  final List<LocationPoint> filteredPoints;

  /// The layer the embedded map was showing, carried over unchanged.
  final RouteLayer layer;

  /// Statistics for this trip. Null hides the stats card.
  final TripAnalysis? analysis;

  final String? title;

  /// Roughly the collapsed stats card. Used only to keep the framed route clear
  /// of it; the card itself sizes to its content.
  static const double _collapsedCardExtent = 92;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final safeArea = MediaQuery.paddingOf(context);
    final name = title?.trim();
    final tripAnalysis = analysis;

    // Frame the route inside the region the overlays leave visible, so the
    // start and end pins are never tucked under the control or the card.
    final fitPadding = EdgeInsets.only(
      left: AppSpacing.lg,
      right: AppSpacing.lg,
      top: safeArea.top + AppSpacing.xxl,
      bottom:
          safeArea.bottom +
          (tripAnalysis != null ? _collapsedCardExtent : AppSpacing.lg),
    );

    return Scaffold(
      backgroundColor: colors.background,
      // StackFit.expand plus positioned-only children guarantees the stack
      // takes the full body. An unpositioned overlay child would shrink the
      // stack to the height of the controls and the map with it.
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Edge to edge and under the status bar; only the overlays are inset.
          Positioned.fill(
            child: TripRouteMap(
              rawPoints: rawPoints,
              filteredPoints: filteredPoints,
              layer: layer,
              stops: analysis?.stops.stops ?? const [],
              height: null,
              fitPadding: fitPadding,
              // Clears the status bar and notch.
              controlPadding: EdgeInsets.only(
                top: safeArea.top + AppSpacing.tight,
                right: AppSpacing.tight,
                left: AppSpacing.tight,
              ),
              // The map's single control returns to Trip Details, replacing a
              // separate back button.
              cornerAction: MapCornerAction(
                icon: Icons.close_fullscreen_rounded,
                tooltip: 'Exit full screen',
                semanticLabel: 'Close full-screen map',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          if (name != null && name.isNotEmpty)
            Positioned(
              top: 0,
              left: 0,
              // Stop short of the corner control.
              right: AppSpacing.xxl + AppSpacing.md,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.buttonCardGap),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _MapTitle(text: name),
                  ),
                ),
              ),
            ),
          if (tripAnalysis != null)
            Positioned(
              left: AppSpacing.buttonCardGap,
              right: AppSpacing.buttonCardGap,
              bottom: safeArea.bottom + AppSpacing.buttonCardGap,
              // Bottom-anchored and content-sized, so expanding grows the card
              // upward over the map without moving or resizing the map.
              child: TripStatsCard(analysis: tripAnalysis, isDark: isDark),
            ),
        ],
      ),
    );
  }
}

/// Trip name over the map, on a translucent chip so it stays legible against
/// both light and dark tiles.
class _MapTitle extends StatelessWidget {
  const _MapTitle({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TranslucentSurface(
      material: TranslucentMaterial.regular,
      borderRadius: AppRadii.chipBR,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.buttonCardGap,
        vertical: AppSpacing.tight,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.labelMedium.copyWith(color: colors.textPrimary),
      ),
    );
  }
}
