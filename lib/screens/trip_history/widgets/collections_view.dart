import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/design/tokens/motion.dart';
import 'package:car_tracker/design/tokens/radii.dart';
import 'package:car_tracker/design/tokens/shadows.dart';
import 'package:car_tracker/design/tokens/spacing.dart';
import 'package:car_tracker/design/tokens/typography.dart';
import 'package:car_tracker/design/widgets.dart';
import 'package:car_tracker/models/collection.dart';
import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/screens/trip_details/widgets/trip_action_sheets.dart';
import 'package:car_tracker/screens/trip_history/widgets/trip_card.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:flutter/material.dart';

/// Which slice of the trip library Trip History is showing.
enum TripScope { all, favorites, collections }

/// Segmented All / Favorites / Collections selector.
class TripScopeSelector extends StatelessWidget {
  const TripScopeSelector({
    super.key,
    required this.scope,
    required this.onChanged,
  });

  final TripScope scope;
  final ValueChanged<TripScope> onChanged;

  static const _labels = {
    TripScope.all: 'All',
    TripScope.favorites: 'Favorites',
    TripScope.collections: 'Collections',
  };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: colors.surfaceHover,
        borderRadius: AppRadii.smBR,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        children: [
          for (final value in TripScope.values)
            Expanded(
              child: _ScopeSegment(
                label: _labels[value]!,
                isSelected: value == scope,
                onTap: () {
                  triggerHaptic(HapticType.selectionClick);
                  onChanged(value);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ScopeSegment extends StatelessWidget {
  const _ScopeSegment({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Semantics(
      button: true,
      selected: isSelected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: AppRadii.xsBR,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 34),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.tight),
            decoration: BoxDecoration(
              color: isSelected ? colors.surfaceBase : Colors.transparent,
              borderRadius: AppRadii.xsBR,
              boxShadow: isSelected ? AppShadows.level1 : null,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelSmall.copyWith(
                color: isSelected ? colors.textPrimary : colors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Browsable list of collections.
class CollectionsList extends StatelessWidget {
  const CollectionsList({
    super.key,
    required this.collections,
    required this.bottomInset,
    required this.onChanged,
  });

  final List<Collection> collections;
  final double bottomInset;

  /// Called after any create/rename/delete so the host can reload.
  final VoidCallback onChanged;

  Future<void> _create(BuildContext context) async {
    final name = await showCollectionNameDialog(context);
    if (name == null) return;
    await TripManagementService.instance.createCollection(name);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (collections.isEmpty) {
      return _EmptyCollections(onCreate: () => _create(context));
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.md,
        0,
        AppSpacing.md,
        bottomInset,
      ),
      children: [
        for (final collection in collections) ...[
          _CollectionCard(collection: collection, onChanged: onChanged),
          const SizedBox(height: AppSpacing.buttonCardGap),
        ],
        const SizedBox(height: AppSpacing.tight),
        SpringButton(
          onPressed: () => _create(context),
          label: 'New Collection',
          variant: SpringButtonVariant.secondary,
          leadingIcon: const Icon(Icons.add_rounded),
          fullWidth: true,
          hapticType: HapticType.lightImpact,
        ),
      ],
    );
  }
}

class _CollectionCard extends StatelessWidget {
  const _CollectionCard({required this.collection, required this.onChanged});

  final Collection collection;
  final VoidCallback onChanged;

  Future<void> _rename(BuildContext context) async {
    final id = collection.id;
    if (id == null) return;

    final name = await showCollectionNameDialog(
      context,
      currentName: collection.name,
    );
    if (name == null) return;

    await TripManagementService.instance.renameCollection(id, name);
    onChanged();
  }

  Future<void> _delete(BuildContext context) async {
    final id = collection.id;
    if (id == null) return;

    final confirmed = await showDeleteConfirmation(
      context,
      title: 'Delete Collection',
      message:
          'Delete "${collection.name}"? The trips inside it are kept and stay '
          'in All Trips.',
    );
    if (!confirmed) return;

    await TripManagementService.instance.deleteCollection(id);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final count = collection.tripCount;

    return Semantics(
      button: true,
      label: '${collection.name}, ${count == 1 ? '1 trip' : '$count trips'}',
      excludeSemantics: true,
      child: Material(
        color: colors.surfaceBase,
        borderRadius: AppRadii.cardBR,
        child: InkWell(
          borderRadius: AppRadii.cardBR,
          onTap: () {
            triggerHaptic(HapticType.lightImpact);
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CollectionTripsScreen(collection: collection),
              ),
            );
          },
          child: Container(
            decoration: BoxDecoration(
              borderRadius: AppRadii.cardBR,
              border: Border.all(color: colors.border),
              boxShadow: AppShadows.level1,
            ),
            padding: AppSpacing.card,
            child: Row(
              children: [
                Container(
                  width: AppSpacing.avatarLg,
                  height: AppSpacing.avatarLg,
                  decoration: BoxDecoration(
                    color: colors.brandSoft,
                    borderRadius: AppRadii.mdBR,
                  ),
                  child: Icon(
                    Icons.folder_rounded,
                    color: colors.brand,
                    size: AppSpacing.iconLg,
                  ),
                ),
                const SizedBox(width: AppSpacing.buttonCardGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        collection.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelLarge.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        count == 1 ? '1 trip' : '$count trips',
                        style: AppTypography.bodySmall.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SpringIconButton(
                  icon: const Icon(Icons.edit_outlined),
                  iconSize: AppSpacing.iconSm,
                  tooltip: 'Rename collection',
                  semanticLabel: 'Rename ${collection.name}',
                  showBackground: false,
                  onPressed: () => _rename(context),
                ),
                SpringIconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  iconSize: AppSpacing.iconSm,
                  tooltip: 'Delete collection',
                  semanticLabel: 'Delete ${collection.name}',
                  showBackground: false,
                  foregroundColor: colors.error,
                  onPressed: () => _delete(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyCollections extends StatelessWidget {
  const _EmptyCollections({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.section),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: AppSpacing.avatarXl,
              height: AppSpacing.avatarXl,
              decoration: BoxDecoration(
                color: colors.brandSoft,
                borderRadius: AppRadii.cardBR,
              ),
              child: Icon(
                Icons.folder_outlined,
                size: AppSpacing.iconXxl,
                color: colors.brand,
              ),
            ),
            const SizedBox(height: AppSpacing.relaxed),
            Text(
              'No Collections',
              style: AppTypography.headlineLarge.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.tight),
            Text(
              'Group related drives together, like a road trip or your '
              'favourite weekend routes.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.section),
            SpringButton(
              onPressed: onCreate,
              label: 'New Collection',
              leadingIcon: const Icon(Icons.add_rounded),
              hapticType: HapticType.mediumImpact,
            ),
          ],
        ),
      ),
    );
  }
}

/// Trips inside a single collection.
class CollectionTripsScreen extends StatefulWidget {
  const CollectionTripsScreen({super.key, required this.collection});

  final Collection collection;

  @override
  State<CollectionTripsScreen> createState() => _CollectionTripsScreenState();
}

class _CollectionTripsScreenState extends State<CollectionTripsScreen> {
  List<Trip> _trips = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.collection.id;
    final trips = id == null
        ? <Trip>[]
        : await TripManagementService.instance.getTripsInCollection(id);

    if (!mounted) return;
    setState(() {
      _trips = trips;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.tight,
                AppSpacing.tight,
                AppSpacing.md,
                AppSpacing.buttonCardGap,
              ),
              child: Row(
                children: [
                  SpringIconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    iconSize: AppSpacing.iconSm,
                    tooltip: 'Back',
                    semanticLabel: 'Back to collections',
                    showBackground: false,
                    hapticType: HapticType.lightImpact,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            widget.collection.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.headlineLarge.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _trips.length == 1
                              ? '1 trip'
                              : '${_trips.length} trips',
                          style: AppTypography.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _trips.isEmpty
                  ? _EmptyCollectionTrips(colors: colors)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.md,
                        AppSpacing.xxl,
                      ),
                      children: [
                        for (final trip in _trips) ...[
                          TripCard(trip: trip, onReturn: _load),
                          const SizedBox(height: AppSpacing.buttonCardGap),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyCollectionTrips extends StatelessWidget {
  const _EmptyCollectionTrips({required this.colors});

  final AppColorsData colors;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.section),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.route_outlined,
              size: AppSpacing.iconXxl,
              color: colors.textTertiary,
            ),
            const SizedBox(height: AppSpacing.buttonCardGap),
            Text(
              'No trips yet',
              style: AppTypography.headlineSmall.copyWith(
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpacing.tight),
            Text(
              'Open a trip and choose Add to Collection to put it here.',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMedium.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
