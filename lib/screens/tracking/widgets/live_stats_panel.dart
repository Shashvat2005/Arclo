import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:flutter/material.dart';

/// Grid of live trip statistics shown beneath the map.
///
/// Values are supplied by the caller; the panel does no formatting or
/// calculation of its own.
class LiveStatsPanel extends StatelessWidget {
  const LiveStatsPanel({
    super.key,
    required this.currentSpeed,
    required this.averageSpeed,
    required this.maxSpeed,
    required this.distance,
    required this.movingTime,
    required this.stoppedTime,
    required this.elevation,
    required this.gpsAccuracy,
  });

  final String currentSpeed;
  final String averageSpeed;
  final String maxSpeed;
  final String distance;
  final String movingTime;
  final String stoppedTime;
  final String elevation;
  final String gpsAccuracy;

  @override
  Widget build(BuildContext context) {
    final stats = <Widget>[
      LiveStat(
        value: currentSpeed,
        unit: 'km/h',
        label: 'Current',
        variant: LiveStatVariant.compact,
        isHighlight: true,
      ),
      LiveStat(
        value: averageSpeed,
        unit: 'km/h',
        label: 'Avg',
        variant: LiveStatVariant.compact,
      ),
      LiveStat(
        value: maxSpeed,
        unit: 'km/h',
        label: 'Max',
        variant: LiveStatVariant.compact,
      ),
      LiveStat(
        value: distance,
        unit: 'km',
        label: 'Distance',
        variant: LiveStatVariant.compact,
      ),
      LiveStat(
        value: movingTime,
        label: 'Moving Time',
        variant: LiveStatVariant.compact,
      ),
      LiveStat(
        value: stoppedTime,
        label: 'Stopped',
        variant: LiveStatVariant.compact,
      ),
      LiveStat(
        value: elevation,
        unit: 'm',
        label: 'Elevation',
        variant: LiveStatVariant.compact,
      ),
      LiveStat(
        value: gpsAccuracy,
        unit: 'm',
        label: 'GPS Acc',
        variant: LiveStatVariant.compact,
      ),
    ];

    return TranslucentSurface(
      material: TranslucentMaterial.regular,
      borderRadius: AppRadii.cardBR,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.buttonCardGap,
      ),
      // A fixed-aspect grid clips its cells once text scales up, so the stats
      // are laid out as wrapping rows that grow with their content instead.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _StatRow(children: stats.sublist(0, 4)),
          const SizedBox(height: AppSpacing.buttonCardGap),
          _StatRow(children: stats.sublist(4)),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.tight),
          Expanded(child: children[i]),
        ],
      ],
    );
  }
}
