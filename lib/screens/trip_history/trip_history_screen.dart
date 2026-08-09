// lib/screens/trip_history/trip_history_screen.dart

import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:flutter/material.dart';
import 'widgets/trip_summary_card.dart';
import 'widgets/empty_state.dart';

class TripHistoryScreen extends StatefulWidget {
  const TripHistoryScreen({super.key});

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen> {
  List<Trip> _allTrips = [];
  List<Trip> _filteredTrips = [];
  bool _loading = true;
  String _searchQuery = '';
  DateTime? _startDate;
  DateTime? _endDate;
  int? _selectedVehicleId;
  TripSortOption _sortOption = TripSortOption.dateDesc;
  List<Vehicle> _vehicles = [];

  final FocusNode _searchFocusNode = FocusNode();

  Future<void> _loadData() async {
    final trips = await TripService.instance.getTrips();
    final repo = VehicleRepository(VehicleDao());
    final vehicles = await repo.getAllVehicles();

    if (!mounted) return;

    setState(() {
      _allTrips = trips;
      _vehicles = vehicles;
      _applyFilters();
      _loading = false;
    });
  }

  void _applyFilters() {
    var filtered = List<Trip>.from(_allTrips);

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      filtered = filtered
          .where(
            (t) =>
                t.name.toLowerCase().contains(query) ||
                (t.startTime?.toString().contains(query) ?? false),
          )
          .toList();
    }

    if (_startDate != null) {
      filtered = filtered
          .where(
            (t) =>
                t.startTime != null &&
                t.startTime!.isAfter(
                  _startDate!.subtract(const Duration(days: 1)),
                ),
          )
          .toList();
    }
    if (_endDate != null) {
      filtered = filtered
          .where(
            (t) =>
                t.startTime != null &&
                t.startTime!.isBefore(_endDate!.add(const Duration(days: 1))),
          )
          .toList();
    }

    if (_selectedVehicleId != null) {
      filtered = filtered
          .where((t) => t.vehicleId == _selectedVehicleId)
          .toList();
    }

    filtered.sort((a, b) {
      switch (_sortOption) {
        case TripSortOption.dateDesc:
          return (b.startTime ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(a.startTime ?? DateTime.fromMillisecondsSinceEpoch(0));
        case TripSortOption.dateAsc:
          return (a.startTime ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(b.startTime ?? DateTime.fromMillisecondsSinceEpoch(0));
        case TripSortOption.distanceDesc:
          return (b.totalDistance ?? 0).compareTo(a.totalDistance ?? 0);
        case TripSortOption.distanceAsc:
          return (a.totalDistance ?? 0).compareTo(b.totalDistance ?? 0);
        case TripSortOption.durationDesc:
          return (b.totalDuration ?? 0).compareTo(a.totalDuration ?? 0);
        case TripSortOption.durationAsc:
          return (a.totalDuration ?? 0).compareTo(b.totalDuration ?? 0);
      }
    });

    setState(() {
      _filteredTrips = filtered;
    });
  }

  Future<bool> _deleteTrip(Trip trip) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Trip'),
        content: Text(
          'Delete "${trip.name.isNotEmpty ? trip.name : 'Unnamed trip'}"? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return false;

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final tripId = trip.id;

    try {
      await TripService.instance.deleteTrip(tripId!);
      if (!mounted) return false;

      setState(() {
        _allTrips.removeWhere((t) => t.id == tripId);
        _applyFilters();
      });

      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Trip deleted')),
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text('Failed to delete: $e')),
      );
      return false;
    }
  }

  void _showFilterSheet() {
    if (_vehicles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No vehicles available for filtering')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _FilterSheet(
        vehicles: _vehicles,
        selectedVehicleId: _selectedVehicleId,
        startDate: _startDate,
        endDate: _endDate,
        sortOption: _sortOption,
        onApply: (vehicleId, startDate, endDate, sortOption) {
          setState(() {
            _selectedVehicleId = vehicleId;
            _startDate = startDate;
            _endDate = endDate;
            _sortOption = sortOption;
            _applyFilters();
          });
        },
      onClear: () {
          setState(() {
            _selectedVehicleId = null;
            _startDate = null;
            _endDate = null;
            _sortOption = TripSortOption.dateDesc;
            _applyFilters();
          });
        },
      ),
    );
  }

  void _dismissKeyboard() {
    _searchFocusNode.unfocus();
    FocusScope.of(context).unfocus();
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark
        ? const Color(0xFF121212)
        : const Color(0xFFF8FAFC);
    final textColor = isDark ? Colors.white : Colors.black;

    return Scaffold(
      backgroundColor: backgroundColor,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: GestureDetector(
          onTap: _dismissKeyboard,
          behavior: HitTestBehavior.opaque,
          child: _buildBody(isDark, textColor),
        ),
      ),
    );
  }

  Widget _buildBody(bool isDark, Color textColor) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_filteredTrips.isEmpty) {
      return const EmptyState();
    }

    return Column(
      children: [
        // --------------------------------------------------
        // Search
        // --------------------------------------------------
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            focusNode: _searchFocusNode,
            decoration: InputDecoration(
              hintText: 'Search trips...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        setState(() {
                          _searchQuery = '';
                          _applyFilters();
                        });
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
            ),
            onChanged: (value) {
              _searchQuery = value;
              _applyFilters();
            },
          ),
        ),

        // --------------------------------------------------
        // Header
        // --------------------------------------------------
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Trip History (${_filteredTrips.length})',
                style: TextStyle(
                  color: textColor,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),

              Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.filter_list, color: textColor),
                    onPressed: _showFilterSheet,
                    tooltip: 'Filter',
                  ),

                  if (_selectedVehicleId != null ||
                      _startDate != null ||
                      _endDate != null ||
                      _sortOption != TripSortOption.dateDesc)
                    IconButton(
                      icon: Icon(Icons.clear_all, color: textColor),
                      onPressed: () {
                        setState(() {
                          _selectedVehicleId = null;
                          _startDate = null;
                          _endDate = null;
                          _sortOption = TripSortOption.dateDesc;
                          _applyFilters();
                        });
                      },
                      tooltip: 'Clear filters',
                    ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // --------------------------------------------------
        // Summary
        // --------------------------------------------------
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TripSummaryCard(trips: _filteredTrips),
        ),

        const SizedBox(height: 16),

        // --------------------------------------------------
        // Trip List
        // --------------------------------------------------
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
            itemCount: _filteredTrips.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final trip = _filteredTrips[index];

              return Dismissible(
                key: ValueKey(trip.id),
                direction: DismissDirection.endToStart,

                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 20),
                  decoration: BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Icon(
                    Icons.delete_outline,
                    color: Colors.white,
                    size: 28,
                  ),
                ),

                confirmDismiss: (direction) => _deleteTrip(trip),

                child: TripCard(trip: trip),
              );
            },
          ),
        ),
      ],
    );
  }
}

enum TripSortOption {
  dateDesc,
  dateAsc,
  distanceDesc,
  distanceAsc,
  durationDesc,
  durationAsc,
}

class _FilterSheet extends StatefulWidget {
  final List<Vehicle> vehicles;
  final int? selectedVehicleId;
  final DateTime? startDate;
  final DateTime? endDate;
  final TripSortOption sortOption;
  final void Function(
    int? vehicleId,
    DateTime? startDate,
    DateTime? endDate,
    TripSortOption sortOption,
  )
  onApply;
  final VoidCallback onClear;

  const _FilterSheet({
    required this.vehicles,
    required this.selectedVehicleId,
    required this.startDate,
    required this.endDate,
    required this.sortOption,
    required this.onApply,
    required this.onClear,
  });

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late int? _vehicleId;
  late DateTime? _startDate;
  late DateTime? _endDate;
  late TripSortOption _sortOption;

  @override
  void initState() {
    super.initState();
    _vehicleId = widget.selectedVehicleId;
    _startDate = widget.startDate;
    _endDate = widget.endDate;
    _sortOption = widget.sortOption;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      height: MediaQuery.of(context).size.height * 0.75,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              color: Colors.grey,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Filters',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : Colors.black,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    widget.onClear();
                    Navigator.pop(context);
                  },
                  child: const Text('Clear All'),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Vehicle',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        label: const Text('All Vehicles'),
                        selected: _vehicleId == null,
                        onSelected: (selected) =>
                            setState(() => _vehicleId = null),
                      ),
                      ...widget.vehicles.map(
                        (v) => FilterChip(
                          label: Text(v.name, overflow: TextOverflow.ellipsis),
                          selected: _vehicleId == v.id,
                          onSelected: (selected) => setState(
                            () => _vehicleId = selected ? v.id : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Date Range',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: _startDate ?? DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now(),
                            );
                            if (date != null) setState(() => _startDate = date);
                          },
                          child: Text(
                            _startDate != null
                                ? '${_startDate!.day}/${_startDate!.month}/${_startDate!.year}'
                                : 'Start Date',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final date = await showDatePicker(
                              context: context,
                              initialDate: _endDate ?? DateTime.now(),
                              firstDate: DateTime(2020),
                              lastDate: DateTime.now(),
                            );
                            if (date != null) setState(() => _endDate = date);
                          },
                          child: Text(
                            _endDate != null
                                ? '${_endDate!.day}/${_endDate!.month}/${_endDate!.year}'
                                : 'End Date',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Sort By',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : Colors.black,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: TripSortOption.values
                        .map(
                          (option) => FilterChip(
                            label: Text(_sortOptionLabel(option)),
                            selected: _sortOption == option,
                            onSelected: (selected) =>
                                setState(() => _sortOption = option),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 32),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            widget.onClear();
                            Navigator.pop(context);
                          },
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          child: const Text('Clear All'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            widget.onApply(
                              _vehicleId,
                              _startDate,
                              _endDate,
                              _sortOption,
                            );
                            Navigator.pop(context);
                          },
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                          child: const Text('Apply'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _sortOptionLabel(TripSortOption option) {
    switch (option) {
      case TripSortOption.dateDesc:
        return 'Date (Newest)';
      case TripSortOption.dateAsc:
        return 'Date (Oldest)';
      case TripSortOption.distanceDesc:
        return 'Distance (Longest)';
      case TripSortOption.distanceAsc:
        return 'Distance (Shortest)';
      case TripSortOption.durationDesc:
        return 'Duration (Longest)';
      case TripSortOption.durationAsc:
        return 'Duration (Shortest)';
    }
  }
}