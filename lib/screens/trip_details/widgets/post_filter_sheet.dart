import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/services/tracking_settings_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:flutter/material.dart';

Future<bool?> showPostFilterSheet(
  BuildContext context,
  int tripId, {
  required bool originalAvailable,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      _PostFilterSheet(tripId: tripId, originalAvailable: originalAvailable),
);

class _PostFilterSheet extends StatefulWidget {
  const _PostFilterSheet({
    required this.tripId,
    required this.originalAvailable,
  });

  final int tripId;
  final bool originalAvailable;

  @override
  State<_PostFilterSheet> createState() => _PostFilterSheetState();
}

class _PostFilterSheetState extends State<_PostFilterSheet> {
  static const _controls = {
    TrackingParameter.maxAccuracy: 'GPS accuracy limit',
    TrackingParameter.minMovement: 'Minimum movement',
    TrackingParameter.maxSpeed: 'Maximum plausible speed',
    TrackingParameter.jumpTolerance: 'GPS jump tolerance',
  };
  late final _values = {
    for (final parameter in _controls.keys)
      parameter: TrackingSettingsService.instance.cachedTuning(parameter),
  };
  bool _saving = false;
  String? _error;

  Future<void> _save({required bool reset}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await TripService.instance.postFilter(
        widget.tripId,
        reset
            ? null
            : FilterSettings(
                maxAccuracy: _values[TrackingParameter.maxAccuracy]!,
                minMovementDistance: _values[TrackingParameter.minMovement]!,
                maxSpeed: _values[TrackingParameter.maxSpeed]!,
                impliedSpeedSlack: _values[TrackingParameter.jumpTolerance]!,
              ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is StateError
              ? error.message.toString()
              : 'Could not update the route.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Filter Saved Route',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              widget.originalAvailable
                  ? 'Apply custom GPS settings to the original route. Both views will be available for comparison.'
                  : 'Try new settings on this trip’s retained points. You can restore those points later.',
            ),
            for (final entry in _controls.entries) ...[
              const SizedBox(height: 12),
              Text(entry.value),
              const SizedBox(height: 4),
              ValueWheel(
                value: _values[entry.key]!,
                min: entry.key.minimum,
                max: entry.key.maximum,
                divisions:
                    ((entry.key.maximum - entry.key.minimum) / entry.key.step)
                        .round(),
                label: entry.value,
                formatValue: (value) => switch (entry.key) {
                  TrackingParameter.maxSpeed ||
                  TrackingParameter.jumpTolerance =>
                    '${(value * 3.6).toStringAsFixed(1)} km/h',
                  _ => '${value.round()} m',
                },
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _values[entry.key] = value),
                onChangeEnd: null,
              ),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : () => _save(reset: false),
              child: const Text('Apply Filter'),
            ),
            if (!widget.originalAvailable)
              TextButton(
                onPressed: _saving ? null : () => _save(reset: true),
                child: const Text('Restore Retained Points'),
              ),
          ],
        ),
      ),
    );
  }
}
