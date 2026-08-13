
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:flutter/material.dart';

class VehicleSelectionDialog extends StatefulWidget {
  final List<Vehicle> vehicles;

  const VehicleSelectionDialog({required this.vehicles});

  @override
  State<VehicleSelectionDialog> createState() =>
      _VehicleSelectionDialogState();
}

class _VehicleSelectionDialogState extends State<VehicleSelectionDialog> {
  final _newVehicleController = TextEditingController();
  bool _showNewVehicle = false;

  @override
  void dispose() {
    _newVehicleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select Vehicle'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.vehicles.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No vehicles added yet. Add one below.'),
              )
            else
              ...widget.vehicles.map(
                (v) => ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.directions_car_rounded,
                      color: Color(0xFF2563EB),
                      size: 22,
                    ),
                  ),
                  title: Text(
                    v.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  onTap: () => Navigator.pop(context, v),
                ),
              ),
            const SizedBox(height: 8),
            Divider(),
            const SizedBox(height: 8),
            if (!_showNewVehicle)
              OutlinedButton.icon(
                onPressed: () => setState(() => _showNewVehicle = true),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add New Vehicle'),
              )
            else
              Column(
                children: [
                  TextField(
                    controller: _newVehicleController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Vehicle Name',
                      hintText: 'e.g., Toyota Camry',
                    ),
                    onSubmitted: (_) => _addVehicle(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              setState(() => _showNewVehicle = false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: _addVehicle,
                          child: const Text('Add'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        if (!_showNewVehicle && widget.vehicles.isEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
      ],
    );
  }

  void _addVehicle() {
    final name = _newVehicleController.text.trim();
    if (name.isNotEmpty) {
      final repo = VehicleRepository(VehicleDao());
      final newVehicle = Vehicle(name: name);
      repo.addVehicle(newVehicle).then((id) {
        if (mounted) {
          Navigator.pop(context, newVehicle.copyWith(id: id));
        }
      });
    }
  }
}