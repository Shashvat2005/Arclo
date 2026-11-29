import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:flutter/material.dart';

Future<({String name, RouteView route})?> showSaveTripDialog(
  BuildContext context, {
  bool allowNaming = true,
}) {
  var name = '';
  var route = RouteView.both;

  return showDialog<({String name, RouteView route})>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Save Trip'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (allowNaming) ...[
              TextField(
                onChanged: (value) => name = value,
                decoration: const InputDecoration(
                  labelText: 'Trip name (optional)',
                ),
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Text(
              'Route to save',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            RadioGroup<RouteView>(
              groupValue: route,
              onChanged: (value) {
                if (value != null) setState(() => route = value);
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in RouteView.values)
                    RadioListTile<RouteView>(
                      value: option,
                      contentPadding: EdgeInsets.zero,
                      title: Text(option.label),
                      subtitle: Text(switch (option) {
                        RouteView.filtered =>
                          'GPS fixes accepted by the filter',
                        RouteView.original => 'All usable GPS fixes',
                        RouteView.both => 'Keep both versions for comparison',
                      }),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, (name: name.trim(), route: route)),
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}
