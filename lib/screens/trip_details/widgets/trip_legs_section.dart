import 'package:car_tracker/design/widgets/value_wheel.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/screens/home/widgets/travel_mode_picker.dart';
import 'package:car_tracker/screens/home/widgets/vehicle/vehicle_select_dialog.dart';
import 'package:car_tracker/screens/trip_details/widgets/detail_section.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_detail_format.dart';
import 'package:car_tracker/services/trip/trip_leg_statistics.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter/material.dart';

enum _LegAction { editMode, moveStart, split, merge }

class TripLegsSection extends StatefulWidget {
  const TripLegsSection({
    super.key,
    required this.trip,
    required this.legs,
    required this.onSaved,
  });

  final Trip trip;
  final List<TripLegStatistics> legs;
  final Future<void> Function() onSaved;

  @override
  State<TripLegsSection> createState() => _TripLegsSectionState();
}

class _TripLegsSectionState extends State<TripLegsSection> {
  late final _vehicles = VehicleService.instance.getVehicles();
  bool _editing = false;

  Future<void> _edit(int index, _LegAction action) async {
    if (_editing) return;
    setState(() => _editing = true);
    try {
      final legs = widget.legs.map((stat) => stat.leg).toList();
      final leg = legs[index];
      switch (action) {
        case _LegAction.editMode:
          final choice = await _chooseMode(leg);
          if (choice == null) return;
          legs[index] = TripLeg(
            mode: choice.mode,
            start: leg.start,
            end: leg.end,
            vehicleId: choice.vehicleId,
          );
        case _LegAction.moveStart:
          final previous = legs[index - 1];
          final chosen = await _chooseBoundary(
            previous.start,
            leg.end!,
            leg.start,
          );
          if (chosen == null) return;
          legs[index - 1] = TripLeg(
            mode: previous.mode,
            start: previous.start,
            end: chosen,
            vehicleId: previous.vehicleId,
          );
          legs[index] = TripLeg(
            mode: leg.mode,
            start: chosen,
            end: leg.end,
            vehicleId: leg.vehicleId,
          );
        case _LegAction.split:
          final end = leg.end!;
          final middle = leg.start.add(
            Duration(
              milliseconds: end.difference(leg.start).inMilliseconds ~/ 2,
            ),
          );
          final chosen = await _chooseBoundary(leg.start, end, middle);
          if (chosen == null || !mounted) return;
          final choice = await _chooseMode(leg);
          if (choice == null) return;
          legs[index] = TripLeg(
            mode: leg.mode,
            start: leg.start,
            end: chosen,
            vehicleId: leg.vehicleId,
          );
          legs.insert(
            index + 1,
            TripLeg(
              mode: choice.mode,
              start: chosen,
              end: end,
              vehicleId: choice.vehicleId,
            ),
          );
        case _LegAction.merge:
          final previous = legs[index - 1];
          legs[index - 1] = TripLeg(
            mode: previous.mode,
            start: previous.start,
            end: leg.end,
            vehicleId: previous.vehicleId,
          );
          legs.removeAt(index);
      }
      if (!mounted) return;
      await TripService.instance.replaceLegs(widget.trip, legs);
      if (mounted) await widget.onSaved();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the travel legs. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<({TravelMode mode, int? vehicleId})?> _chooseMode(TripLeg leg) async {
    final mode = await showTravelModePicker(
      context,
      current: leg.mode,
      changing: true,
    );
    if (mode == null || !mounted) return null;
    if (mode != TravelMode.car) return (mode: mode, vehicleId: null);
    final vehicles = await _vehicles;
    if (!mounted) return null;
    final vehicle = await showVehicleSelector(
      context,
      vehicles: vehicles,
      initialSelection:
          vehicles
              .where((vehicle) => vehicle.id == leg.vehicleId)
              .firstOrNull ??
          vehicles.where((vehicle) => vehicle.isDefault).firstOrNull,
    );
    return vehicle?.id == null ? null : (mode: mode, vehicleId: vehicle!.id);
  }

  Future<DateTime?> _chooseBoundary(
    DateTime first,
    DateTime last,
    DateTime initial,
  ) {
    final length = last.difference(first).inMilliseconds;
    if (length < 3) return Future.value();
    var offset = initial
        .difference(first)
        .inMilliseconds
        .clamp(1, length - 1)
        .toDouble();
    DateTime time(double value) =>
        first.add(Duration(milliseconds: value.round()));
    return showDialog<DateTime>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, update) => AlertDialog(
          title: const Text('Choose leg boundary'),
          scrollable: true,
          content: SizedBox(
            width: 320,
            child: ValueWheel(
              value: offset,
              min: 1,
              max: (length - 1).toDouble(),
              divisions: (length / 1000).round().clamp(1, 36000),
              label: 'Boundary time',
              formatValue: (value) =>
                  TripDetailFormat.time(time(value), showSeconds: true),
              onChanged: (value) => update(() => offset = value),
              onChangeEnd: null,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, time(offset)),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Vehicle>>(
      future: _vehicles,
      builder: (context, snapshot) {
        final names = {
          for (final car in snapshot.data ?? <Vehicle>[]) car.id: car.name,
        };
        return DetailSection(
          title: 'Travel legs',
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                for (var i = 0; i < widget.legs.length; i++) ...[
                  if (i > 0) const DetailDivider(),
                  _row(i, widget.legs[i], names[widget.legs[i].leg.vehicleId]),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _row(int index, TripLegStatistics stat, String? vehicle) {
    final leg = stat.leg;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(travelModeIcon(leg.mode)),
      title: Text(
        vehicle == null ? leg.mode.label : '${leg.mode.label} · $vehicle',
      ),
      subtitle: Text(
        '${TripDetailFormat.time(leg.start)} · '
        '${TripDetailFormat.duration(stat.elapsed)} · '
        '${TripDetailFormat.distanceValue(stat.distance)} km',
      ),
      trailing: PopupMenuButton<_LegAction>(
        tooltip: 'Edit ${leg.mode.label.toLowerCase()} leg ${index + 1}',
        enabled: !_editing,
        onSelected: (action) => _edit(index, action),
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: _LegAction.editMode,
            child: Text('Edit mode or vehicle'),
          ),
          if (index > 0)
            const PopupMenuItem(
              value: _LegAction.moveStart,
              child: Text('Move start boundary'),
            ),
          if (stat.elapsed.inMilliseconds >= 3)
            const PopupMenuItem(
              value: _LegAction.split,
              child: Text('Split leg'),
            ),
          if (index > 0)
            const PopupMenuItem(
              value: _LegAction.merge,
              child: Text('Merge into previous leg'),
            ),
        ],
      ),
    );
  }
}
