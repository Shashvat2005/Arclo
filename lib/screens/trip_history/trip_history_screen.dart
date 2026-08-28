// lib/screens/trip_history/trip_history_screen.dart

import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/repository/vehicle_repository.dart';
import 'package:car_tracker/database/dao/vehicle_dao.dart';
import 'package:car_tracker/screens/trip_history/trip_grouping.dart';
import 'package:car_tracker/screens/trip_history/widgets/month_header.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/screens/trip_history/widgets/collections_view.dart';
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

  /// Which slice of the library the list is showing.
  TripScope _scope = TripScope.all;

  List<Collection> _collections = const [];

  /// Travel modes per trip, for the multi-mode indicator on the cards.
  ///
  /// Fetched in one query alongside the trips rather than per card: the list
  /// can be hundreds of rows long, and a query per row is how it stops
  /// scrolling smoothly.
  Map<int, List<TravelMode>> _travelModes = const {};

  final FocusNode _searchFocusNode = FocusNode();
  final TextEditingController _searchController = TextEditingController();

  /// Bottom padding so the last card clears the floating nav bar.
  static const double _listBottomInset =
      AppSpacing.navBarBottomInset + AppSpacing.navBarHeight + AppSpacing.lg;

  bool get _hasActiveFilters =>
      _selectedVehicleId != null ||
      _startDate != null ||
      _endDate != null ||
      _sortOption != TripSortOption.dateDesc;

  Future<void> _loadData() async {
    final trips = await TripService.instance.getTrips();
    final repo = VehicleRepository(VehicleDao());
    final vehicles = await repo.getAllVehicles();
    final collections = await TripManagementService.instance.getCollections();
    final travelModes = await TripService.instance.travelModesForTrips(
      trips.map((trip) => trip.id).whereType<int>(),
    );

    if (!mounted) return;

    setState(() {
      _allTrips = trips;
      _vehicles = vehicles;
      _vehicleNames = {
        for (final vehicle in vehicles)
          if (vehicle.id != null) vehicle.id!: vehicle.name.toLowerCase(),
      };
      _collections = collections;
      _travelModes = travelModes;
      _applyFilters();
      _loading = false;
    });
  }

  /// Vehicle names by id, so a search can match them without a join or a
  /// per-card lookup. Rebuilt only when the vehicle list is reloaded.
  Map<int, String> _vehicleNames = const {};

  /// The filtered, sorted trips flattened into rows, with month headings
  /// inserted. Recomputed when the result set changes, never during build.
  List<HistoryRow> _rows = const [];

  /// Month headings only make sense over a chronological list. Sorting by
  /// distance and then heading the result with month names would claim an
  /// order the list does not have.
  bool get _isChronological =>
      _sortOption == TripSortOption.dateDesc ||
      _sortOption == TripSortOption.dateAsc;

  bool _matchesSearch(Trip trip, String query) {
    if (trip.name.toLowerCase().contains(query)) return true;

    final vehicle = _vehicleNames[trip.vehicleId];
    return vehicle != null && vehicle.contains(query);
  }

  void _applyFilters() {
    var filtered = List<Trip>.from(_allTrips);

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      filtered = filtered.where((t) => _matchesSearch(t, query)).toList();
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

    if (_scope == TripScope.favorites) {
      filtered = filtered.where((t) => t.isFavorite).toList();
    }

    filtered.sort((a, b) {
      switch (_sortOption) {
        // tripDate, not startTime: grouping files trips under the same date
        // the sort uses, or a trip lands under a heading it does not belong to.
        case TripSortOption.dateDesc:
          return tripDate(b).compareTo(tripDate(a));
        case TripSortOption.dateAsc:
          return tripDate(a).compareTo(tripDate(b));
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
      // Rows are built here, once per result-set change, rather than in build:
      // grouping a few hundred trips on every frame of a scroll is exactly the
      // kind of work a list should not be doing.
      _rows = buildHistoryRows(filtered, grouped: _isChronological);
    });
  }

  void _clearFilters() {
    setState(() {
      _selectedVehicleId = null;
      _startDate = null;
      _endDate = null;
      _sortOption = TripSortOption.dateDesc;
      _applyFilters();
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _applyFilters();
    });
  }

  /// The one action that gets the user back to a full list, whichever
  /// combination of controls narrowed it.
  void _clearSearchAndFilters() {
    _searchController.clear();
    _searchQuery = '';
    _clearFilters();
  }

  /// Why the list is empty, so the screen can say something useful.
  ///
  /// Ordered by what the user most recently did: a search that matches nothing
  /// is the likeliest cause, then filters, and an empty Favorites tab is not a
  /// problem to be fixed at all.
  EmptyStateKind get _emptyStateKind {
    if (_searchQuery.isNotEmpty) return EmptyStateKind.noSearchResults;
    if (_hasActiveFilters) return EmptyStateKind.noFilterResults;
    if (_scope == TripScope.favorites) return EmptyStateKind.noFavorites;
    return EmptyStateKind.noTrips;
  }

  /// The trip list, built lazily.
  ///
  /// [ListView.builder] over pre-computed rows: the previous flat `ListView`
  /// constructed every card, month heading and divider up front, so opening
  /// the tab with a few hundred trips built a few hundred cards before the
  /// first frame.
  Widget _buildTripList(AppColorsData colors) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        _listBottomInset,
      ),
      itemCount: _rows.length,
      itemBuilder: (context, index) {
        final row = _rows[index];

        return switch (row) {
          SummaryRow() => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: TripSummaryCard(trips: _filteredTrips),
          ),
          MonthRow(:final label) => Padding(
            padding: EdgeInsets.only(
              // The first heading sits directly under the summary card, which
              // already carries its own spacing.
              top: index <= 1 ? 0 : AppSpacing.md,
              bottom: AppSpacing.buttonCardGap,
            ),
            child: MonthHeader(month: label),
          ),
          TripRow(:final trip) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.buttonCardGap),
            child: Dismissible(
              key: ValueKey(trip.id),
              direction: DismissDirection.endToStart,
              background: _DeleteBackground(colors: colors),
              confirmDismiss: (direction) => _deleteTrip(trip),
              child: TripCard(
                trip: trip,
                onReturn: _loadData,
                travelModes: _travelModes[trip.id] ?? const [],
              ),
            ),
          ),
        };
      },
    );
  }

  Future<bool> _deleteTrip(Trip trip) async {
    final colors = AppColors.of(context);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.dialogBR),
        title: Text('Delete Trip', style: AppTypography.headlineSmall),
        content: Text(
          'Delete "${trip.name.isNotEmpty ? trip.name : 'Unnamed trip'}"? This cannot be undone.',
          style: AppTypography.bodyMedium.copyWith(
            color: colors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: AppTypography.labelLarge),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.textOnBrand,
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadii.buttonBR,
              ),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete', style: AppTypography.labelLarge),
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

      scaffoldMessenger.showSnackBar(_snackBar('Trip deleted'));
      return true;
    } catch (e) {
      if (!mounted) return false;
      scaffoldMessenger.showSnackBar(_snackBar('Failed to delete: $e'));
      return false;
    }
  }

  SnackBar _snackBar(String message) {
    return SnackBar(
      content: Text(message, style: AppTypography.bodyMedium),
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(borderRadius: AppRadii.buttonBR),
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        _listBottomInset,
      ),
    );
  }

  void _showFilterSheet() {
    if (_vehicles.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(_snackBar('No vehicles available for filtering'));
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // The sheet paints its own translucent surface.
      barrierColor: Colors.black.withValues(alpha: 0.35),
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
        onClear: _clearFilters,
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
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: GestureDetector(
          onTap: _dismissKeyboard,
          behavior: HitTestBehavior.opaque,
          child: _buildBody(colors),
        ),
      ),
    );
  }

  Widget _buildBody(AppColorsData colors) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    // A search query or filter that matches nothing is a different situation
    // from having no trips at all, and needs a different recovery action.
    if (_allTrips.isEmpty) {
      return const EmptyState();
    }

    return Column(
      children: [
        _Header(
          count: _filteredTrips.length,
          hasActiveFilters: _hasActiveFilters,
          onFilter: _showFilterSheet,
          onClearFilters: _clearFilters,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: _SearchField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            onChanged: (value) {
              _searchQuery = value;
              _applyFilters();
            },
            onClear: () {
              _searchController.clear();
              setState(() {
                _searchQuery = '';
                _applyFilters();
              });
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.buttonCardGap,
          ),
          child: TripScopeSelector(
            scope: _scope,
            onChanged: (value) => setState(() {
              _scope = value;
              _applyFilters();
            }),
          ),
        ),
        if (_scope == TripScope.collections)
          Expanded(
            child: CollectionsList(
              collections: _collections,
              bottomInset: _listBottomInset,
              onChanged: _loadData,
            ),
          )
        else
        Expanded(
          child: _filteredTrips.isEmpty
              ? EmptyState(
                  kind: _emptyStateKind,
                  query: _searchQuery,
                  onClearSearch: _clearSearch,
                  onClearFilters: _clearSearchAndFilters,
                )
              : _buildTripList(colors),
        ),
      ],
    );
  }
}

/// Screen title, visible trip count, and the filter controls.
class _Header extends StatelessWidget {
  const _Header({
    required this.count,
    required this.hasActiveFilters,
    required this.onFilter,
    required this.onClearFilters,
  });

  final int count;
  final bool hasActiveFilters;
  final VoidCallback onFilter;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.md,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Trips',
                  style: AppTypography.displaySmall.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  hasActiveFilters
                      ? '$count shown · filtered'
                      : '$count recorded',
                  style: AppTypography.bodySmall.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          SpringIconButton(
            icon: const Icon(Icons.tune_rounded),
            onPressed: onFilter,
            selected: hasActiveFilters,
            tooltip: 'Filter and sort',
            semanticLabel: 'Filter and sort trips',
            hapticType: HapticType.lightImpact,
          ),
          if (hasActiveFilters) ...[
            const SizedBox(width: AppSpacing.tight),
            SpringIconButton(
              icon: const Icon(Icons.clear_all_rounded),
              onPressed: onClearFilters,
              tooltip: 'Clear filters',
              semanticLabel: 'Clear all filters',
              hapticType: HapticType.lightImpact,
            ),
          ],
        ],
      ),
    );
  }
}

/// Grouped, rounded search field on an elevated surface.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TextField(
      controller: controller,
      focusNode: focusNode,
      style: AppTypography.bodyMedium.copyWith(color: colors.textPrimary),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search trips',
        hintStyle: AppTypography.bodyMedium.copyWith(
          color: colors.textTertiary,
        ),
        prefixIcon: Icon(
          Icons.search_rounded,
          color: colors.textTertiary,
          size: AppSpacing.iconMd,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            if (value.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              icon: const Icon(Icons.cancel_rounded),
              iconSize: AppSpacing.iconSm,
              color: colors.textTertiary,
              tooltip: 'Clear search',
              onPressed: onClear,
            );
          },
        ),
        border: const OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.inputBR,
          borderSide: BorderSide(color: colors.brand, width: 1.5),
        ),
        filled: true,
        fillColor: colors.surfaceBase,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.buttonCardGap,
        ),
      ),
      onChanged: onChanged,
    );
  }
}

/// Swipe-to-delete affordance behind a trip card.
class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground({required this.colors});

  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: AppSpacing.lg),
      decoration: BoxDecoration(
        color: colors.error,
        borderRadius: AppRadii.cardBR,
      ),
      child: Icon(
        Icons.delete_outline_rounded,
        color: colors.textOnBrand,
        size: AppSpacing.iconXl,
      ),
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

  String _formatDate(DateTime date) =>
      '${date.day}/${date.month}/${date.year}';

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return TranslucentSurface(
      material: TranslucentMaterial.thick,
      borderRadius: AppRadii.sheetBR,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.75,
        color: colors.surfaceOverlay.withValues(alpha: 0.92),
        child: Column(
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: AppSpacing.buttonCardGap),
              decoration: BoxDecoration(
                color: colors.borderStrong,
                borderRadius: BorderRadius.circular(AppRadii.sheetHandle),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.tight,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Filters',
                    style: AppTypography.headlineLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  SpringIconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                    tooltip: 'Close',
                    semanticLabel: 'Close filters',
                    showBackground: false,
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FilterSectionLabel(label: 'Vehicle'),
                    const SizedBox(height: AppSpacing.buttonCardGap),
                    Wrap(
                      spacing: AppSpacing.tight,
                      runSpacing: AppSpacing.tight,
                      children: [
                        _FilterOptionChip(
                          label: 'All Vehicles',
                          selected: _vehicleId == null,
                          onSelected: () => setState(() => _vehicleId = null),
                        ),
                        ...widget.vehicles.map(
                          (v) => _FilterOptionChip(
                            label: v.name,
                            selected: _vehicleId == v.id,
                            onSelected: () => setState(
                              () => _vehicleId = _vehicleId == v.id ? null : v.id,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _FilterSectionLabel(label: 'Date Range'),
                    const SizedBox(height: AppSpacing.buttonCardGap),
                    Row(
                      children: [
                        Expanded(
                          child: _DateFieldButton(
                            label: _startDate != null
                                ? _formatDate(_startDate!)
                                : 'Start Date',
                            isSet: _startDate != null,
                            onPressed: () async {
                              final date = await showDatePicker(
                                context: context,
                                initialDate: _startDate ?? DateTime.now(),
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now(),
                              );
                              if (date != null) {
                                setState(() => _startDate = date);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.buttonCardGap),
                        Expanded(
                          child: _DateFieldButton(
                            label: _endDate != null
                                ? _formatDate(_endDate!)
                                : 'End Date',
                            isSet: _endDate != null,
                            onPressed: () async {
                              final date = await showDatePicker(
                                context: context,
                                initialDate: _endDate ?? DateTime.now(),
                                firstDate: DateTime(2020),
                                lastDate: DateTime.now(),
                              );
                              if (date != null) {
                                setState(() => _endDate = date);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _FilterSectionLabel(label: 'Sort By'),
                    const SizedBox(height: AppSpacing.buttonCardGap),
                    Wrap(
                      spacing: AppSpacing.tight,
                      runSpacing: AppSpacing.tight,
                      children: TripSortOption.values
                          .map(
                            (option) => _FilterOptionChip(
                              label: _sortOptionLabel(option),
                              selected: _sortOption == option,
                              onSelected: () =>
                                  setState(() => _sortOption = option),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: AppSpacing.section),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.tight,
                AppSpacing.lg,
                AppSpacing.md + MediaQuery.of(context).padding.bottom,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SpringButton(
                      onPressed: () {
                        widget.onClear();
                        Navigator.pop(context);
                      },
                      label: 'Clear All',
                      variant: SpringButtonVariant.secondary,
                      fullWidth: true,
                      hapticType: HapticType.lightImpact,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.buttonCardGap),
                  Expanded(
                    child: SpringButton(
                      onPressed: () {
                        widget.onApply(
                          _vehicleId,
                          _startDate,
                          _endDate,
                          _sortOption,
                        );
                        Navigator.pop(context);
                      },
                      label: 'Apply',
                      fullWidth: true,
                      hapticType: HapticType.mediumImpact,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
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

class _FilterSectionLabel extends StatelessWidget {
  const _FilterSectionLabel({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Text(
      label.toUpperCase(),
      style: AppTypography.overline.copyWith(color: colors.textTertiary),
    );
  }
}

/// Selectable chip using brand tokens rather than the Material default.
class _FilterOptionChip extends StatelessWidget {
  const _FilterOptionChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.brand : colors.surfaceBase,
        borderRadius: AppRadii.chipBR,
        child: InkWell(
          borderRadius: AppRadii.chipBR,
          onTap: onSelected,
          child: Container(
            padding: AppSpacing.buttonSmall,
            decoration: BoxDecoration(
              borderRadius: AppRadii.chipBR,
              border: Border.all(
                color: selected ? colors.brand : colors.borderStrong,
              ),
            ),
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelMedium.copyWith(
                color: selected ? colors.textOnBrand : colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Date range picker trigger, styled as a grouped field.
class _DateFieldButton extends StatelessWidget {
  const _DateFieldButton({
    required this.label,
    required this.isSet,
    required this.onPressed,
  });

  final String label;
  final bool isSet;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Material(
      color: colors.surfaceBase,
      borderRadius: AppRadii.buttonBR,
      child: InkWell(
        borderRadius: AppRadii.buttonBR,
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.buttonCardGap,
            vertical: AppSpacing.buttonCardGap,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadii.buttonBR,
            border: Border.all(
              color: isSet ? colors.brand : colors.borderStrong,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.calendar_today_rounded,
                size: AppSpacing.iconXs,
                color: isSet ? colors.brand : colors.textTertiary,
              ),
              const SizedBox(width: AppSpacing.tight),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelMedium.copyWith(
                    color: isSet ? colors.textPrimary : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
