import 'package:car_tracker/services/saved_places_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'support/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('collections, icon overrides, and visibility persist on disk', () async {
    await useIsolatedDatabase('saved_places');
    final service = SavedPlacesService();
    await service.load();
    expect(service.collections.single.name, 'Favorites');
    final stations = await service.saveCollection(
      'Stations',
      PlaceSymbol.train,
    );
    const station = LatLng(12.9, 77.5);
    await service.savePlace(
      collectionId: stations,
      name: 'Old station name',
      coordinate: station,
      symbol: null,
    );
    await service.savePlace(
      collectionId: stations,
      name: 'Station cafe',
      coordinate: station,
      symbol: PlaceSymbol.coffee,
    );
    await service.savePlace(
      collectionId: SavedPlacesService.favoritesId,
      name: 'Station',
      coordinate: station,
      symbol: null,
    );
    await service.setVisible(false);

    final reopened = SavedPlacesService();
    await reopened.load();
    expect(reopened.visible, isFalse);
    expect(reopened.collections.last.symbol, PlaceSymbol.train);
    expect(reopened.places.length, 2);
    expect(
      reopened.places
          .singleWhere((place) => place.collectionId == stations)
          .symbol,
      PlaceSymbol.coffee,
    );
    await reopened.deleteCollection(stations);
    expect(reopened.places.single.name, 'Station');
  });
}
