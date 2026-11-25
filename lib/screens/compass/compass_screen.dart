import 'dart:async';

import 'package:car_tracker/core/orientation/map_orientation.dart';
import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/screens/home/widgets/compass_widget.dart';
import 'package:car_tracker/services/compass_service.dart';
import 'package:flutter/material.dart';

/// A full-screen compass.
///
/// Its own destination rather than a control on the map: a compass is useful
/// while walking to the car or working out which way a street runs, none of
/// which involves a trip. Home's map lost its compass button in the same
/// change — that button now means recentre, and one glyph could not honestly
/// mean both.
///
/// Reads the same [CompassService] stream Home uses and creates no location
/// stream of its own; heading comes from the magnetometer, which needs no GPS.
class CompassScreen extends StatefulWidget {
  const CompassScreen({super.key, this.headingStream});

  /// Overridable so the screen can be driven without a magnetometer. Null in
  /// production, where it reads the same service Home does.
  final Stream<double>? headingStream;

  @override
  State<CompassScreen> createState() => CompassScreenState();
}

class CompassScreenState extends State<CompassScreen> {
  StreamSubscription<double>? _subscription;

  /// Smoothed the same way the map smooths it, so the dial here and the map
  /// on Home never disagree about which way the phone is pointing.
  double? _heading;

  @override
  void initState() {
    super.initState();
    final source =
        widget.headingStream ?? CompassService.instance.headingStream;

    _subscription = source.listen((heading) {
      if (!mounted || !heading.isFinite) return;

      final normalized = MapOrientationController.normalizeDegrees(heading);
      setState(() {
        _heading = _heading == null
            ? normalized
            : MapOrientationController.blendDegrees(
                _heading!,
                normalized,
                MapOrientationController.compassSmoothing,
              );
      });
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  /// The nearest cardinal or intercardinal direction, for the readout.
  static String cardinalFor(double heading) {
    const names = [
      'North',
      'Northeast',
      'East',
      'Southeast',
      'South',
      'Southwest',
      'West',
      'Northwest',
    ];

    final normalized = MapOrientationController.normalizeDegrees(heading);
    return names[(((normalized + 22.5) % 360) ~/ 45)];
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final heading = _heading;

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The dial takes the width it can have, within bounds that keep it
            // a comfortable size on both a small phone and a large one.
            final dialSize = constraints.maxWidth.clamp(240.0, 380.0) * 0.82;

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.navBarBottomInset +
                    AppSpacing.navBarHeight +
                    AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Compass',
                    style: AppTypography.displayMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    heading == null
                        ? 'Waiting for the compass'
                        : 'Magnetic heading',
                    style: AppTypography.bodySmall.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.section),
                  Center(
                    child: heading == null
                        ? _Unavailable(size: dialSize)
                        : Semantics(
                            label:
                                'Compass, ${heading.round()} degrees, '
                                '${cardinalFor(heading)}',
                            excludeSemantics: true,
                            child: CompassWidget(
                              heading: heading,
                              size: dialSize,
                              // The card below prints the degrees far larger.
                              showReadout: false,
                            ),
                          ),
                  ),
                  const SizedBox(height: AppSpacing.section),
                  if (heading != null) _Readout(heading: heading),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Degrees and direction, large enough to read at a glance.
class _Readout extends StatelessWidget {
  const _Readout({required this.heading});

  final double heading;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      width: double.infinity,
      padding: AppSpacing.card,
      decoration: BoxDecoration(
        color: colors.surfaceBase,
        borderRadius: AppRadii.mdBR,
        border: Border.all(color: colors.border),
      ),
      // Excluded from semantics: the dial above already announces both the
      // degrees and the direction, and repeating them makes VoiceOver read
      // the same heading twice.
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${heading.round()}°',
                  maxLines: 1,
                  style: AppTypography.displayLarge.copyWith(
                    color: colors.brand,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              child: Text(
                CompassScreenState.cardinalFor(heading),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: AppTypography.headlineSmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown until the first heading arrives, or on a device with no magnetometer.
class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    // A minimum rather than a fixed square: at an accessibility text size the
    // message is taller than the dial it stands in for, and a fixed height
    // would clip it.
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: size, minWidth: size),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.explore_off_outlined,
              size: AppSpacing.iconXxl,
              color: colors.textTertiary,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'No heading yet',
              style: AppTypography.headlineSmall.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: Text(
                'Move the phone in a figure of eight to calibrate, or check '
                'that this device has a magnetometer.',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
