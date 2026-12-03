import 'package:car_tracker/core/location/location_filter.dart';
import 'package:car_tracker/core/location/route_view.dart';
import 'package:car_tracker/models/location_point.dart';
import 'package:car_tracker/models/trip_leg.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/import/trip_import_service.dart';
import 'package:car_tracker/services/trip/trip_leg_statistics.dart';
import 'package:car_tracker/services/trip/trip_service.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => useIsolatedDatabase('manual_travel_modes'));

  test(
    'car, train, and walk share one trip and survive recovery, editing, and backup',
    () async {
      final recorder = TripService.instance;
      addTearDown(recorder.discardCurrentTrip);
      final vehicles = VehicleService.instance;
      final car = (await vehicles.createVehicle(
        const Vehicle(name: 'Car', fuelEconomy: 8),
      ))!;
      final start = DateTime(2026, 1, 1);
      DateTime at(int second) => start.add(Duration(seconds: second));
      LocationPoint fix(int second, double longitude, double speed) =>
          LocationPoint(
            latitude: 0,
            longitude: longitude,
            altitude: 0,
            speed: speed,
            bearing: 90,
            accuracy: 5,
            timestamp: at(second),
          );

      await recorder.startTrip(
        name: 'Across town',
        startPoint: fix(0, 0, 10),
        vehicleId: car,
        mode: TravelMode.car,
      );
      final id = recorder.currentTripId!;
      await recorder.recordPoint(fix(1, 0, 10));
      await recorder.recordPoint(fix(11, 0.0009, 10));
      await recorder.changeMode(TravelMode.train, at: at(12));
      await recorder.recordPoint(fix(13, 0.001, 88));
      expect(
        (await recorder.recordPoint(fix(23, 0.0085, 88))).accepted,
        isTrue,
      );
      await recorder.abandonForTesting();
      await recorder.resumeInterruptedTrip(
        (await recorder.interruptedTrips()).single,
      );
      expect(recorder.activeLeg?.mode, TravelMode.train);
      await recorder.changeMode(TravelMode.walk, at: at(24));
      await recorder.recordPoint(fix(25, 0.0086, 1.5));
      await recorder.recordPoint(fix(35, 0.00875, 1.5));
      await recorder.finishTrip(endPoint: fix(36, 0.00875, 0));
      final trip = (await recorder.getTrips()).single;
      expect(trip.id, id);
      final legs = await recorder.legsForTrip(id);
      expect(legs.map((leg) => leg.mode), TravelMode.values);
      expect(legs.map((leg) => leg.end), [at(12), at(24), at(36)]);
      final route = await recorder.getRoute(id);
      final stats = TripLegStatistics.calculate(legs, route);
      expect(
        stats.fold<double>(0, (total, leg) => total + leg.distance),
        closeTo(trip.totalDistance!, 0.01),
      );
      expect(
        (await vehicles.drivingTrips(car)).single.totalDistance,
        closeTo(stats.first.distance, 0.01),
      );
      expect((await vehicles.drivingTrips(car)).single.maxSpeed, 10);

      await recorder.replaceLegs(trip, [
        TripLeg(
          mode: TravelMode.car,
          start: start,
          end: at(10),
          vehicleId: car,
        ),
        TripLeg(mode: TravelMode.train, start: at(10), end: at(24)),
        legs.last,
      ]);
      final json = await recorder.exportTripJson(trip, route);
      await recorder.clearAllTrips();
      final imported = await TripImportService.instance.importFiles([
        (name: 'commute.json', read: () async => json),
      ]);
      expect(imported.failures, isEmpty);
      expect(imported.imported, 1);
      final restored = (await recorder.getTrips()).single;
      expect((await recorder.legsForTrip(restored.id!)).first.end, at(10));
    },
  );

  test('a journey can start and finish without any vehicle', () async {
    final recorder = TripService.instance;
    addTearDown(recorder.discardCurrentTrip);
    final point = LocationPoint(
      latitude: 0,
      longitude: 0,
      altitude: 0,
      speed: 1,
      bearing: 0,
      accuracy: 4,
      timestamp: DateTime.now(),
    );
    await recorder.startTrip(
      name: 'On foot',
      startPoint: point,
      vehicleId: null,
      mode: TravelMode.walk,
    );
    final tripId = recorder.currentTripId!;
    await recorder.finishTrip(endPoint: point);
    expect((await recorder.getTrip(tripId))!.vehicleId, isNull);
    expect((await recorder.legsForTrip(tripId)).single.mode, TravelMode.walk);
  });

  test(
    'post-filtering keeps its source through repeated edits and restore',
    () async {
      final recorder = TripService.instance;
      addTearDown(recorder.discardCurrentTrip);
      final start = DateTime.utc(2026, 2);
      LocationPoint fix(int seconds, double longitude) => LocationPoint(
        latitude: 0,
        longitude: longitude,
        altitude: 0,
        speed: 1.5,
        bearing: 90,
        accuracy: 4,
        timestamp: start.add(Duration(seconds: seconds)),
      );
      final first = fix(0, 0);
      final middle = fix(10, 0.0001);
      final last = fix(60, 0.0007);
      await recorder.startTrip(
        name: 'Edit my route',
        startPoint: first,
        vehicleId: null,
        mode: TravelMode.walk,
      );
      final id = recorder.currentTripId!;
      for (final point in [first, middle, last]) {
        expect((await recorder.recordPoint(point)).accepted, isTrue);
      }
      await recorder.finishTrip(endPoint: last, savedRoute: RouteView.filtered);

      await recorder.postFilter(
        id,
        const FilterSettings(minMovementDistance: 50),
      );
      var route = await recorder.getRoute(id);
      expect(route.map((point) => point.isFiltered), [0, 1, 0]);
      expect((await recorder.getTrip(id))!.pointCount, 2);
      await expectLater(
        recorder.postFilter(id, const FilterSettings(maxAccuracy: 3)),
        throwsStateError,
      );
      expect((await recorder.getTrip(id))!.pointCount, 2);

      await recorder.postFilter(
        id,
        const FilterSettings(minMovementDistance: 5),
      );
      expect((await recorder.getTrip(id))!.pointCount, 3);
      await recorder.postFilter(
        id,
        const FilterSettings(minMovementDistance: 50),
      );
      await recorder.postFilter(id, null);
      route = await recorder.getRoute(id);
      expect(route.map((point) => point.isFiltered), [0, 0, 0]);
      expect((await recorder.getTrip(id))!.pointCount, 3);
    },
  );

  for (final view in [RouteView.original, RouteView.both]) {
    test(
      'post-filtering a ${view.name} trip always uses the original fixes',
      () async {
        final recorder = TripService.instance;
        addTearDown(recorder.discardCurrentTrip);
        final start = DateTime(2026, 3);
        LocationPoint fix(int seconds, double longitude, double accuracy) =>
            LocationPoint(
              latitude: 0,
              longitude: longitude,
              altitude: 0,
              speed: 1.5,
              bearing: 90,
              accuracy: accuracy,
              timestamp: start.add(Duration(seconds: seconds)),
            );
        final points = [fix(0, 0, 4), fix(30, 0.0003, 18), fix(60, 0.0007, 4)];
        await recorder.startTrip(
          name: 'Original walk',
          startPoint: points.first,
          vehicleId: null,
          mode: TravelMode.walk,
        );
        final id = recorder.currentTripId!;
        for (final point in points) {
          await recorder.recordPoint(point);
        }
        await recorder.finishTrip(endPoint: points.last, savedRoute: view);
        final before = await recorder.getRoute(id);
        expect(before.map((point) => point.isFiltered), [0, 1, 0]);
        await recorder.postFilter(id, const FilterSettings(maxAccuracy: 25));
        expect((await recorder.getTrip(id))!.savedRoute, RouteView.both);
        expect((await recorder.getTrip(id))!.pointCount, 3);
        await recorder.postFilter(id, const FilterSettings(maxAccuracy: 10));
        final after = await recorder.getRoute(id);
        expect(after.map((point) => point.isFiltered), [0, 1, 0]);
        expect(after.map((point) => point.id), before.map((point) => point.id));
        expect(
          after.map((point) => point.longitude),
          points.map((point) => point.longitude),
        );
        expect((await recorder.getTrip(id))!.pointCount, 2);
        await recorder.postFilter(id, const FilterSettings(maxAccuracy: 25));
        expect((await recorder.getTrip(id))!.pointCount, 3);
      },
    );
  }
}
