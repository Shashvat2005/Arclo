import 'package:car_tracker/design/tokens/colors.dart';
import 'package:car_tracker/screens/saved_places/saved_places_screen.dart';
import 'package:car_tracker/services/saved_places_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

class SavedPlaceLayer extends StatelessWidget {
  const SavedPlaceLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final service = SavedPlacesService.instance;
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (!service.visible || service.places.isEmpty) {
          return const SizedBox.shrink();
        }
        final symbols = {
          for (final collection in service.collections)
            collection.id: collection.symbol,
        };
        return MarkerLayer(
          markers: [
            for (final place in service.places)
              Marker(
                point: place.coordinate,
                width: 44,
                height: 44,
                rotate: true,
                child: _PlacePin(
                  place: place,
                  symbol:
                      place.symbol ??
                      symbols[place.collectionId] ??
                      PlaceSymbol.pin,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PlacePin extends StatelessWidget {
  const _PlacePin({required this.place, required this.symbol});
  final SavedPlace place;
  final PlaceSymbol symbol;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: place.name,
    excludeFromSemantics: true,
    child: Material(
      color: AppColors.of(context).surfaceBase,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: 'Edit ${place.name}',
        icon: Icon(
          placeSymbolIcon(symbol),
          color: placeSymbolColor(symbol, context),
        ),
        onPressed: () => showPlaceEditor(
          context,
          coordinate: place.coordinate,
          name: place.name,
          existing: place,
        ),
      ),
    ),
  );
}
