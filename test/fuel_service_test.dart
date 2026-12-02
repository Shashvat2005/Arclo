import 'package:car_tracker/models/fuel_entry.dart';
import 'package:car_tracker/services/vehicle/fuel_service.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 8, 1, 9);

FuelValidationError? validate({
  DateTime? recordedAt,
  double odometer = 1000,
  double litres = 40,
  double? pricePerLitre,
  double? totalCost,
}) {
  return FuelService.validateEntry(
    recordedAt: recordedAt ?? now,
    odometer: odometer,
    litres: litres,
    pricePerLitre: pricePerLitre,
    totalCost: totalCost,
  );
}

void main() {
  test(
    'full-tank economy includes partial fills and excludes the opening fill',
    () {
      FuelEntry fill(int km, double litres, {bool full = false}) => FuelEntry(
        vehicleId: 1,
        recordedAt: DateTime(2026, 1, 1),
        odometer: km.toDouble(),
        litres: litres,
        isFullTank: full,
      );
      final entries = [
        fill(1000, 39, full: true),
        fill(1250, 10),
        fill(1500, 30, full: true),
      ];
      expect(FuelService.economyBetweenFullTanks(entries.take(2)), isNull);
      expect(FuelService.economyBetweenFullTanks(entries), 8);
    },
  );
  group('litres', () {
    test('a positive amount is accepted', () {
      expect(validate(litres: 42.3), isNull);
    });

    test('zero is rejected', () {
      expect(validate(litres: 0), FuelValidationError.litresNotPositive);
    });

    test('negative is rejected', () {
      expect(validate(litres: -5), FuelValidationError.litresNotPositive);
    });

    test('non-finite is rejected', () {
      expect(
        validate(litres: double.nan),
        FuelValidationError.litresNotPositive,
      );
      expect(
        validate(litres: double.infinity),
        FuelValidationError.litresNotPositive,
      );
    });
  });

  group('odometer', () {
    test('zero is allowed', () {
      expect(validate(odometer: 0), isNull);
    });

    test('negative is rejected', () {
      expect(validate(odometer: -1), FuelValidationError.odometerNegative);
    });

    test('non-finite is rejected', () {
      expect(
        validate(odometer: double.nan),
        FuelValidationError.odometerNegative,
      );
    });
  });

  group('price and total', () {
    test('both are optional', () {
      expect(validate(pricePerLitre: null, totalCost: null), isNull);
    });

    test('zero price is allowed', () {
      expect(validate(pricePerLitre: 0), isNull);
    });

    test('negative price is rejected', () {
      expect(validate(pricePerLitre: -1), FuelValidationError.priceNegative);
    });

    test('negative total is rejected', () {
      expect(validate(totalCost: -1), FuelValidationError.totalCostNegative);
    });

    test('non-finite price is rejected', () {
      expect(
        validate(pricePerLitre: double.infinity),
        FuelValidationError.priceNegative,
      );
    });
  });

  group('date', () {
    test('a sane date is accepted', () {
      expect(validate(recordedAt: DateTime(2026, 1, 1)), isNull);
    });

    test('an absurd year is rejected', () {
      expect(
        validate(recordedAt: DateTime(1500)),
        FuelValidationError.invalidDate,
      );
      expect(
        validate(recordedAt: DateTime(3000)),
        FuelValidationError.invalidDate,
      );
    });
  });

  group('total cost calculation', () {
    test('litres times price', () {
      expect(FuelService.computeTotalCost(42.3, 3.05), closeTo(129.015, 0.001));
    });

    test('null without a price', () {
      expect(FuelService.computeTotalCost(42.3, null), isNull);
    });

    test('null for a non-positive amount', () {
      expect(FuelService.computeTotalCost(0, 3), isNull);
      expect(FuelService.computeTotalCost(-1, 3), isNull);
    });

    test('null for non-finite input', () {
      expect(FuelService.computeTotalCost(10, double.nan), isNull);
      expect(FuelService.computeTotalCost(double.nan, 3), isNull);
    });
  });

  group('validation messages', () {
    test('every error explains itself', () {
      for (final error in FuelValidationError.values) {
        expect(error.message, isNotEmpty);
        // Messages are shown verbatim to the user.
        expect(error.message.endsWith('.'), isTrue);
      }
    });

    test('the odometer message names the problem', () {
      expect(
        FuelValidationError.odometerBelowCurrent.message.toLowerCase(),
        contains('lower'),
      );
    });
  });

  group('save results', () {
    test('success carries the new id', () {
      const result = FuelSaveResult.success(7);
      expect(result.isSuccess, isTrue);
      expect(result.entryId, 7);
      expect(result.error, isNull);
    });

    test('failure carries the reason', () {
      const result = FuelSaveResult.failure(
        FuelValidationError.litresNotPositive,
      );
      expect(result.isSuccess, isFalse);
      expect(result.entryId, isNull);
      expect(result.error, FuelValidationError.litresNotPositive);
    });
  });
}
