import 'package:car_tracker/core/travel/travel_mode.dart';
import 'package:car_tracker/services/settings_store.dart';
import 'package:car_tracker/services/travel_mode_service.dart';
import 'package:flutter_test/flutter_test.dart';

late TravelModeService travel;
late InMemorySettingsStore store;

void main() {
  setUp(() async {
    store = InMemorySettingsStore();
    travel = TravelModeService.withStore(store);
    await travel.load();
  });

  group('a fresh installation', () {
    test('starts in car, without having been told', () {
      expect(travel.defaultMode, TravelMode.car);
      expect(travel.current, TravelMode.car);
    });

    test('an existing user who never chose gets car, losing nothing', () async {
      // Nothing stored is every user who upgrades into this build, and every
      // trip they have recorded was a drive.
      final upgraded = TravelModeService.withStore(InMemorySettingsStore());
      await upgraded.load();

      expect(upgraded.defaultMode, TravelMode.car);
      expect(upgraded.isOverridden, isFalse);
    });

    test('loading writes nothing, so nothing can be clobbered', () async {
      expect(store.values, isEmpty);
    });
  });

  group('the default', () {
    test('survives a relaunch', () async {
      await travel.setDefaultMode(TravelMode.cycling);

      final next = TravelModeService.withStore(store);
      await next.load();

      expect(next.defaultMode, TravelMode.cycling);
      expect(next.current, TravelMode.cycling);
    });

    test('every mode round-trips', () async {
      for (final mode in TravelMode.values) {
        await travel.setDefaultMode(mode);

        final next = TravelModeService.withStore(store);
        await next.load();

        expect(next.defaultMode, mode, reason: mode.name);
      }
    });

    test(
      'carries the current mode with it when Home has not overridden',
      () async {
        await travel.setDefaultMode(TravelMode.walking);

        expect(travel.current, TravelMode.walking);
        expect(travel.isOverridden, isFalse);
      },
    );

    test('does not undo a choice the user made on Home', () async {
      travel.setCurrent(TravelMode.train);
      await travel.setDefaultMode(TravelMode.walking);

      // Settings changed what tomorrow looks like; today is still a train.
      expect(travel.defaultMode, TravelMode.walking);
      expect(travel.current, TravelMode.train);
      expect(travel.isOverridden, isTrue);
    });
  });

  group('the current mode', () {
    test('changes for this session without being persisted', () async {
      travel.setCurrent(TravelMode.walking);
      expect(travel.current, TravelMode.walking);

      // A single walk must not silently redefine what the app assumes next
      // month, which is exactly what persisting this would do.
      final next = TravelModeService.withStore(store);
      await next.load();
      expect(next.current, TravelMode.car);
    });

    test('falls back to the default until it is set', () async {
      await travel.setDefaultMode(TravelMode.cycling);
      expect(travel.current, TravelMode.cycling);
      expect(travel.isOverridden, isFalse);
    });

    test('can be handed back to the default', () async {
      travel.setCurrent(TravelMode.train);
      expect(travel.isOverridden, isTrue);

      travel.clearCurrent();
      expect(travel.current, TravelMode.car);
      expect(travel.isOverridden, isFalse);
    });

    test('setting it to the default is not an override', () {
      travel.setCurrent(TravelMode.car);
      expect(travel.isOverridden, isFalse);
    });
  });

  group('listeners', () {
    test('are told, so Home and Settings both redraw', () async {
      var notifications = 0;
      void listener() => notifications++;
      travel.addListener(listener);
      addTearDown(() => travel.removeListener(listener));

      travel.setCurrent(TravelMode.walking);
      expect(notifications, 1);

      travel.setCurrent(TravelMode.walking);
      expect(notifications, 1, reason: 'no change, no redraw');

      await travel.setDefaultMode(TravelMode.cycling);
      expect(notifications, 2);
    });
  });
}
