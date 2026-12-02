import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/services/saved_places_service.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

IconData placeSymbolIcon(PlaceSymbol symbol) => switch (symbol) {
  PlaceSymbol.pin => Icons.place_rounded,
  PlaceSymbol.star => Icons.star_rounded,
  PlaceSymbol.home => Icons.home_rounded,
  PlaceSymbol.work => Icons.work_rounded,
  PlaceSymbol.food => Icons.restaurant_rounded,
  PlaceSymbol.coffee => Icons.local_cafe_rounded,
  PlaceSymbol.park => Icons.park_rounded,
  PlaceSymbol.train => Icons.train_rounded,
  PlaceSymbol.flag => Icons.flag_rounded,
};

Color placeSymbolColor(PlaceSymbol symbol, BuildContext context) {
  final colors = AppColors.of(context);
  return switch (symbol) {
    PlaceSymbol.star ||
    PlaceSymbol.food ||
    PlaceSymbol.coffee => colors.warning,
    PlaceSymbol.park => colors.success,
    PlaceSymbol.flag => colors.error,
    _ => colors.brand,
  };
}

class SavedPlacesScreen extends StatefulWidget {
  const SavedPlacesScreen({super.key});

  @override
  State<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends State<SavedPlacesScreen> {
  final _service = SavedPlacesService.instance;
  late var _load = _service.load();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Saved Places'),
      actions: [
        IconButton(
          tooltip: 'New place collection',
          onPressed: () => showCollectionEditor(context),
          icon: const Icon(Icons.create_new_folder_outlined),
        ),
      ],
    ),
    body: FutureBuilder<void>(
      future: _load,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () {
                final retry = _service.load();
                setState(() {
                  _load = retry;
                });
              },
              child: const Text('Retry loading saved places'),
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListenableBuilder(
          listenable: _service,
          builder: (context, _) => ListView(
            children: [
              SwitchListTile(
                title: const Text('Show saved places on map'),
                value: _service.visible,
                onChanged: _service.setVisible,
              ),
              for (final collection in _service.collections)
                ExpansionTile(
                  key: PageStorageKey(collection.id),
                  leading: Icon(
                    placeSymbolIcon(collection.symbol),
                    color: placeSymbolColor(collection.symbol, context),
                  ),
                  title: Text(collection.name),
                  subtitle: Text(
                    '${_service.places.where((place) => place.collectionId == collection.id).length} saved',
                  ),
                  children: [
                    for (final place in _service.places.where(
                      (place) => place.collectionId == collection.id,
                    ))
                      ListTile(
                        leading: Icon(
                          placeSymbolIcon(place.symbol ?? collection.symbol),
                        ),
                        title: Text(place.name),
                        onTap: () => showPlaceEditor(
                          context,
                          coordinate: place.coordinate,
                          name: place.name,
                          existing: place,
                        ),
                      ),
                    ListTile(
                      leading: const Icon(Icons.edit_outlined),
                      title: const Text('Edit collection'),
                      onTap: () =>
                          showCollectionEditor(context, existing: collection),
                    ),
                    if (collection.id != SavedPlacesService.favoritesId)
                      ListTile(
                        leading: const Icon(Icons.delete_outline),
                        title: const Text('Delete collection'),
                        onTap: () => _deleteCollection(collection),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    ),
  );

  Future<void> _deleteCollection(PlaceCollection collection) async {
    final confirmed = await _confirmRemoval(
      context,
      'Delete ${collection.name}?',
      'The collection and its saved pins will be removed.',
    );
    if (!confirmed || !mounted) return;
    try {
      await _service.deleteCollection(collection.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not delete the collection.')),
      );
    }
  }
}

Future<int?> showCollectionEditor(
  BuildContext context, {
  PlaceCollection? existing,
}) async {
  final service = SavedPlacesService.instance;
  await service.load();
  if (!context.mounted) return null;
  var name = existing?.name ?? '';
  var symbol = existing?.symbol ?? PlaceSymbol.pin;
  var saving = false;
  String? error;
  return showDialog<int>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (_, update) => AlertDialog(
        title: Text(
          existing == null ? 'New Place Collection' : 'Edit Place Collection',
        ),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: name,
              enabled:
                  !saving && existing?.id != SavedPlacesService.favoritesId,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Collection name'),
              onChanged: (value) => name = value,
            ),
            _SymbolField(
              value: symbol,
              onChanged: saving
                  ? null
                  : (value) => update(() => symbol = value ?? PlaceSymbol.pin),
            ),
            if (error case final message?) Text(message),
          ],
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: saving
                ? null
                : () async {
                    update(() => saving = true);
                    try {
                      final id = await service.saveCollection(
                        name,
                        symbol,
                        id: existing?.id,
                      );
                      if (dialogContext.mounted) {
                        Navigator.pop(dialogContext, id);
                      }
                    } catch (_) {
                      if (dialogContext.mounted) {
                        update(() {
                          saving = false;
                          error = 'Enter a unique collection name.';
                        });
                      }
                    }
                  },
            child: const Text('Save Collection'),
          ),
        ],
      ),
    ),
  );
}

Future<bool?> showPlaceEditor(
  BuildContext context, {
  required LatLng coordinate,
  required String name,
  SavedPlace? existing,
}) async {
  final service = SavedPlacesService.instance;
  await service.load();
  if (!context.mounted) return null;
  return showDialog<bool>(
    context: context,
    builder: (_) =>
        _PlaceEditor(coordinate: coordinate, name: name, existing: existing),
  );
}

class _PlaceEditor extends StatefulWidget {
  const _PlaceEditor({
    required this.coordinate,
    required this.name,
    this.existing,
  });

  final LatLng coordinate;
  final String name;
  final SavedPlace? existing;

  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  final _service = SavedPlacesService.instance;
  late var _name = widget.name;
  late var _collection =
      widget.existing?.collectionId ?? SavedPlacesService.favoritesId;
  late var _symbol = widget.existing?.symbol;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await _service.savePlace(
        id: widget.existing?.id,
        collectionId: _collection,
        name: _name,
        coordinate: widget.coordinate,
        symbol: _symbol,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save this place. Check its name and collection.';
        });
      }
    }
  }

  Future<void> _remove() async {
    final confirmed = await _confirmRemoval(
      context,
      'Remove saved place?',
      'This pin will be removed from its collection.',
    );
    if (!confirmed || !mounted) return;
    try {
      await _service.deletePlace(widget.existing!.id);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not remove this place.');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Save Place' : 'Edit Saved Place'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          initialValue: _name,
          enabled: !_saving,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Place name'),
          onChanged: (value) => _name = value,
        ),
        DropdownButtonFormField<int>(
          key: ValueKey(_collection),
          initialValue: _collection,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Collection'),
          items: [
            for (final collection in _service.collections)
              DropdownMenuItem(
                value: collection.id,
                child: Text(collection.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() => _collection = value!),
        ),
        TextButton.icon(
          onPressed: _saving
              ? null
              : () async {
                  final id = await showCollectionEditor(context);
                  if (mounted && id != null) setState(() => _collection = id);
                },
          icon: const Icon(Icons.add_rounded),
          label: const Text('New collection'),
        ),
        _SymbolField(
          value: _symbol,
          useCollection: true,
          onChanged: _saving
              ? null
              : (value) => setState(() => _symbol = value),
        ),
        if (_error case final error?) Text(error),
        if (widget.existing != null)
          TextButton(
            onPressed: _saving ? null : _remove,
            child: const Text('Remove place'),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: const Text('Save Place'),
      ),
    ],
  );
}

class _SymbolField extends StatelessWidget {
  const _SymbolField({
    required this.value,
    required this.onChanged,
    this.useCollection = false,
  });

  final PlaceSymbol? value;
  final ValueChanged<PlaceSymbol?>? onChanged;
  final bool useCollection;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value?.name ?? '',
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Map icon'),
    items: [
      if (useCollection)
        const DropdownMenuItem(value: '', child: Text('Collection icon')),
      for (final symbol in PlaceSymbol.values)
        DropdownMenuItem(
          value: symbol.name,
          child: Row(
            children: [
              Icon(
                placeSymbolIcon(symbol),
                color: placeSymbolColor(symbol, context),
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(symbol.label)),
            ],
          ),
        ),
    ],
    onChanged: onChanged == null
        ? null
        : (choice) =>
              onChanged!(choice == '' ? null : PlaceSymbol.fromName(choice)),
  );
}

Future<bool> _confirmRemoval(
  BuildContext context,
  String title,
  String body,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    ) ??
    false;
