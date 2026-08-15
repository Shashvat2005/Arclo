import 'package:car_tracker/models/trip.dart';
import 'package:car_tracker/models/vehicle.dart';
import 'package:car_tracker/services/vehicle/vehicle_analyzer.dart';
import 'package:car_tracker/services/vehicle/vehicle_service.dart';
import 'package:flutter_test/flutter_test.dart';

Trip trip({double? distance, double? movingSeconds}) {
  return Trip(
    name: 'Trip',
    vehicleId: 1,
    createdAt: DateTime.utc(2026, 1, 1),
    startLatitude: 0,
    startLongitude: 0,
    totalDistance: distance,
    movingDuration: movingSeconds,
  );
}

void main() {
  const analyzer = VehicleAnalyzer();
  const bare = Vehicle(id: 1, name: 'Car');

  group('lifetime statistics', () {
    final trips = [
      trip(distance: 10000, movingSeconds: 600),
      trip(distance: 30000, movingSeconds: 1200),
      trip(distance: 5000, movingSeconds: 300),
    ];

    test('aggregates distance, count, time, average and longest', () {
      final result = analyzer.analyze(vehicle: bare, trips: trips);

      expect(result.lifetimeDistance, 45000);
      expect(result.tripCount, 3);
      expect(result.lifetimeDrivingTime, const Duration(seconds: 2100));
      expect(result.averageTripDistance, closeTo(15000, 0.01));
      expect(result.longestTripDistance, 30000);
      expect(result.lifetimeAverageSpeed, closeTo(45000 / 2100, 0.01));
    });

    test('no trips yields zeros that stay finite', () {
      final result = analyzer.analyze(vehicle: bare, trips: const []);

      expect(result.tripCount, 0);
      expect(result.lifetimeDistance, 0);
      expect(result.averageTripDistance, 0);
      expect(result.lifetimeAverageSpeed, 0);
      expect(result.lifetimeAverageSpeed.isFinite, isTrue);
      expect(result.lifetimeDrivingTime, Duration.zero);
    });

    test('trips with null or non-finite values do not corrupt totals', () {
      final result = analyzer.analyze(
        vehicle: bare,
        trips: [
          trip(),
          trip(distance: double.nan, movingSeconds: double.infinity),
          trip(distance: 1000, movingSeconds: 100),
        ],
      );

      expect(result.lifetimeDistance, 1000);
      expect(result.lifetimeDistance.isFinite, isTrue);
      expect(result.lifetimeAverageSpeed.isFinite, isTrue);
    });
  });

  group('estimated fuel', () {
    final trips = [trip(distance: 100000, movingSeconds: 3600)];

    test('unavailable without a configured economy', () {
      final result = analyzer.analyze(vehicle: bare, trips: trips);

      expect(result.hasFuelEconomy, isFalse);
      expect(result.lifetimeFuelLitres, isNull);
      expect(result.lifetimeFuelCost, isNull);
    });

    test('litres derive from L/100 km economy', () {
      const vehicle = Vehicle(id: 1, name: 'Car', fuelEconomy: 10);
      final result = analyzer.analyze(vehicle: vehicle, trips: trips);

      // 100 km at 10 L/100 km = 10 L.
      expect(result.lifetimeFuelLitres, closeTo(10, 0.0001));
      expect(result.hasFuelEconomy, isTrue);
    });

    test('cost needs both economy and price', () {
      const noPrice = Vehicle(id: 1, name: 'Car', fuelEconomy: 10);
      expect(
        analyzer.analyze(vehicle: noPrice, trips: trips).lifetimeFuelCost,
        isNull,
      );

      const priced = Vehicle(
        id: 1,
        name: 'Car',
        fuelEconomy: 10,
        fuelPricePerLitre: 3,
      );
      expect(
        analyzer.analyze(vehicle: priced, trips: trips).lifetimeFuelCost,
        closeTo(30, 0.0001),
      );
    });

    test('electric vehicles report no litre estimate', () {
      const ev = Vehicle(
        id: 1,
        name: 'EV',
        fuelEconomy: 10,
        fuelPricePerLitre: 3,
        fuelType: FuelType.electric,
      );
      final result = analyzer.analyze(vehicle: ev, trips: trips);

      expect(result.lifetimeFuelLitres, isNull);
      expect(result.lifetimeFuelCost, isNull);
    });

    test('non-positive economy is rejected', () {
      const zero = Vehicle(id: 1, name: 'Car', fuelEconomy: 0);
      expect(
        analyzer.analyze(vehicle: zero, trips: trips).lifetimeFuelLitres,
        isNull,
      );
    });

    test('per-trip estimate uses the focused trip distance', () {
      const vehicle = Vehicle(id: 1, name: 'Car', fuelEconomy: 10);
      final result = analyzer.analyze(
        vehicle: vehicle,
        trips: trips,
        tripDistance: 50000,
      );

      expect(result.tripFuelLitres, closeTo(5, 0.0001));
      expect(result.lifetimeFuelLitres, closeTo(10, 0.0001));
    });
  });

  group('fuel economy units', () {
    test('L/100 km is stored and displayed unchanged', () {
      const v = Vehicle(name: 'Car', fuelEconomy: 8);
      expect(v.displayFuelEconomy, 8);
    });

    test('km/L display converts from the stored L/100 km', () {
      const v = Vehicle(
        name: 'Car',
        fuelEconomy: 10,
        fuelEconomyUnit: FuelEconomyUnit.kmPerLitre,
      );
      // 10 L/100 km is 10 km per litre.
      expect(v.displayFuelEconomy, closeTo(10, 0.0001));

      const thirsty = Vehicle(
        name: 'Car',
        fuelEconomy: 20,
        fuelEconomyUnit: FuelEconomyUnit.kmPerLitre,
      );
      expect(thirsty.displayFuelEconomy, closeTo(5, 0.0001));
    });

    test('input converts back to storage without drift', () {
      final stored = Vehicle.convertEconomyToStorage(
        12.5,
        FuelEconomyUnit.kmPerLitre,
      );
      final shown = Vehicle.convertEconomyFromStorage(
        stored,
        FuelEconomyUnit.kmPerLitre,
      );

      expect(shown, closeTo(12.5, 0.0001));
    });

    test('invalid economy values convert to null', () {
      expect(
        Vehicle.convertEconomyToStorage(0, FuelEconomyUnit.litresPer100km),
        isNull,
      );
      expect(
        Vehicle.convertEconomyToStorage(-5, FuelEconomyUnit.kmPerLitre),
        isNull,
      );
      expect(
        Vehicle.convertEconomyToStorage(null, FuelEconomyUnit.kmPerLitre),
        isNull,
      );
    });
  });

  group('input normalization', () {
    test('text trims and rejects blanks', () {
      expect(VehicleService.normalizeText('  Fortuner '), 'Fortuner');
      expect(VehicleService.normalizeText('   '), isNull);
      expect(VehicleService.normalizeText(null), isNull);
    });

    test('numbers reject blanks, zero and nonsense', () {
      expect(VehicleService.parsePositive('7.5'), 7.5);
      expect(VehicleService.parsePositive('7,5'), 7.5);
      expect(VehicleService.parsePositive(''), isNull);
      expect(VehicleService.parsePositive('0'), isNull);
      expect(VehicleService.parsePositive('-3'), isNull);
      expect(VehicleService.parsePositive('abc'), isNull);
    });

    test('years outside a plausible range are rejected', () {
      expect(VehicleService.parseYear('2021'), 2021);
      expect(VehicleService.parseYear('21'), isNull);
      expect(VehicleService.parseYear('20255'), isNull);
      expect(VehicleService.parseYear(''), isNull);
    });
  });

  group('descriptor', () {
    test('joins the parts that are set', () {
      const v = Vehicle(
        name: 'Daily',
        make: 'Toyota',
        model: 'Fortuner',
        variant: 'GR-S',
        modelYear: 2021,
      );
      expect(v.descriptor, '2021 Toyota Fortuner GR-S');
      expect(v.hasDescriptor, isTrue);
    });

    test('is empty when nothing is set', () {
      const v = Vehicle(name: 'Daily');
      expect(v.descriptor, '');
      expect(v.hasDescriptor, isFalse);
    });

    test('skips blank fields rather than leaving gaps', () {
      const v = Vehicle(name: 'Daily', make: '  ', model: 'Civic');
      expect(v.descriptor, 'Civic');
    });
  });
}
