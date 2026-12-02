import 'package:car_tracker/models/trip_leg.dart';
import 'package:flutter/material.dart';

IconData travelModeIcon(TravelMode mode) => switch (mode) {
  TravelMode.car => Icons.directions_car_outlined,
  TravelMode.train => Icons.train_outlined,
  TravelMode.walk => Icons.directions_walk_rounded,
};

Future<TravelMode?> showTravelModePicker(
  BuildContext context, {
  required TravelMode current,
  bool changing = false,
}) => showModalBottomSheet<TravelMode>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (sheetContext) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              changing ? 'Change travel mode' : 'Choose travel mode',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final mode in TravelMode.values)
            ListTile(
              leading: Icon(travelModeIcon(mode)),
              title: Text(mode.label),
              selected: mode == current,
              trailing: mode == current
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(sheetContext, mode),
            ),
        ],
      ),
    ),
  ),
);
