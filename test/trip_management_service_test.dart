import 'package:car_tracker/repository/collection_repository.dart';
import 'package:car_tracker/services/trip/trip_management_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('trip name normalization', () {
    test('trims surrounding whitespace', () {
      expect(
        TripManagementService.normalizeName('  Oman road trip  '),
        'Oman road trip',
      );
    });

    test('rejects an empty or whitespace-only name', () {
      expect(TripManagementService.normalizeName(''), isNull);
      expect(TripManagementService.normalizeName('   '), isNull);
      expect(TripManagementService.normalizeName('\n\t '), isNull);
    });

    test('leaves interior spacing alone', () {
      expect(
        TripManagementService.normalizeName('Dubai  to   Hatta'),
        'Dubai  to   Hatta',
      );
    });
  });

  group('notes normalization', () {
    test('null and blank both clear the note', () {
      expect(TripManagementService.normalizeNotes(null), isNull);
      expect(TripManagementService.normalizeNotes(''), isNull);
      expect(TripManagementService.normalizeNotes('   \n  '), isNull);
    });

    test('preserves interior line breaks', () {
      const note = 'Oman drive. Stopped at Nizwa for lunch.\n'
          'GPS was excellent throughout the mountain section.';

      expect(TripManagementService.normalizeNotes(note), note);
      expect(TripManagementService.normalizeNotes(note), contains('\n'));
    });

    test('trims the ends without touching the middle', () {
      expect(
        TripManagementService.normalizeNotes('\n  first\nsecond  \n'),
        'first\nsecond',
      );
    });

    test('caps pathological length', () {
      final huge = 'x' * (TripManagementService.maxNotesLength + 500);
      final result = TripManagementService.normalizeNotes(huge);

      expect(result, isNotNull);
      expect(result!.length, TripManagementService.maxNotesLength);
    });

    test('a note exactly at the limit is kept whole', () {
      final exact = 'y' * TripManagementService.maxNotesLength;
      expect(
        TripManagementService.normalizeNotes(exact)!.length,
        TripManagementService.maxNotesLength,
      );
    });
  });

  group('collection name normalization', () {
    test('trims and rejects blanks', () {
      expect(
        CollectionRepository.normalizeName('  Weekend Drives '),
        'Weekend Drives',
      );
      expect(CollectionRepository.normalizeName(''), isNull);
      expect(CollectionRepository.normalizeName('    '), isNull);
    });

    test('caps an over-long name', () {
      final huge = 'z' * (CollectionRepository.maxNameLength + 20);
      final result = CollectionRepository.normalizeName(huge);

      expect(result!.length, CollectionRepository.maxNameLength);
    });
  });
}
