import 'package:car_tracker/services/trip/trip_durations.dart';
import 'package:flutter_test/flutter_test.dart';

final DateTime t0 = DateTime.utc(2026, 8, 14, 10, 0, 0);

DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

void main() {
  group('PauseLedger', () {
    test('a trip never paused banks nothing', () {
      final ledger = PauseLedger();

      expect(ledger.total, Duration.zero);
      expect(ledger.isPaused, isFalse);
    });

    test('one pause banks its length on resume', () {
      final ledger = PauseLedger()
        ..pause(at(30))
        ..resume(at(40));

      expect(ledger.total, const Duration(minutes: 10));
      expect(ledger.isPaused, isFalse);
    });

    test('pauses accumulate', () {
      final ledger = PauseLedger()
        ..pause(at(10))
        ..resume(at(15))
        ..pause(at(30))
        ..resume(at(37));

      expect(ledger.total, const Duration(minutes: 12));
    });

    test('pausing twice does not restart the clock', () {
      final ledger = PauseLedger()
        ..pause(at(10))
        ..pause(at(12))
        ..resume(at(20));

      expect(ledger.total, const Duration(minutes: 10));
    });

    test('resuming when not paused is a no-op', () {
      final ledger = PauseLedger()..resume(at(5));

      expect(ledger.total, Duration.zero);
    });

    test('an open pause is not banked until it ends', () {
      final ledger = PauseLedger()..pause(at(10));

      expect(ledger.isPaused, isTrue);
      expect(ledger.total, Duration.zero);
    });

    test('discarding an open pause drops it', () {
      final ledger = PauseLedger()
        ..pause(at(10))
        ..resume(at(20))
        ..pause(at(30))
        ..discardOpenPause();

      // Only the pause that actually ended counts.
      expect(ledger.total, const Duration(minutes: 10));
      expect(ledger.isPaused, isFalse);
    });

    test('a clock that steps backwards cannot subtract time', () {
      final ledger = PauseLedger()
        ..pause(at(30))
        ..resume(at(25));

      expect(ledger.total, Duration.zero);
    });

    test('reset clears everything for the next trip', () {
      final ledger = PauseLedger()
        ..pause(at(10))
        ..resume(at(20))
        ..pause(at(30))
        ..reset();

      expect(ledger.total, Duration.zero);
      expect(ledger.isPaused, isFalse);
    });
  });

  group('RecordedDurations', () {
    test('a continuous trip records the whole session', () {
      final durations = RecordedDurations.from(
        total: const Duration(minutes: 60),
        paused: Duration.zero,
        movingSeconds: 3400,
      );

      expect(durations.totalSeconds, 3600);
      expect(durations.pausedSeconds, 0);
      // The 200 seconds the GPS did not call movement are stopped time.
      expect(durations.stoppedSeconds, 200);
    });

    test('a pause is stopped time, and is not subtracted twice', () {
      final durations = RecordedDurations.from(
        total: const Duration(minutes: 60),
        paused: const Duration(minutes: 10),
        movingSeconds: 2400,
      );

      expect(durations.totalSeconds, 3600);
      // 20 minutes not moving, of which 10 were the pause. The pause does not
      // shrink the total, and does not appear anywhere twice.
      expect(durations.stoppedSeconds, 1200);
      expect(durations.pausedSeconds, 600);
      expect(
        durations.movingSeconds + durations.stoppedSeconds,
        durations.totalSeconds,
      );
    });

    test('moving plus stopped always equals the total', () {
      for (final moving in [0.0, 100.0, 1799.0, 1800.0, 5000.0]) {
        final durations = RecordedDurations.from(
          total: const Duration(minutes: 30),
          paused: Duration.zero,
          movingSeconds: moving,
        );

        expect(
          durations.movingSeconds + durations.stoppedSeconds,
          closeTo(durations.totalSeconds, 0.001),
          reason: 'moving $moving should not break the identity',
        );
      }
    });

    test('moving cannot exceed the trip it happened in', () {
      final durations = RecordedDurations.from(
        total: const Duration(minutes: 10),
        paused: Duration.zero,
        movingSeconds: 9999,
      );

      expect(durations.movingSeconds, 600);
      expect(durations.stoppedSeconds, 0);
    });

    test('nothing goes negative', () {
      final durations = RecordedDurations.from(
        total: const Duration(minutes: -5),
        paused: const Duration(minutes: -2),
        movingSeconds: -100,
      );

      expect(durations.totalSeconds, 0);
      expect(durations.pausedSeconds, 0);
      expect(durations.totalSeconds, 0);
      expect(durations.stoppedSeconds, 0);
    });

    test('a pause longer than the trip leaves the total alone', () {
      final durations = RecordedDurations.from(
        total: const Duration(minutes: 10),
        paused: const Duration(minutes: 30),
        movingSeconds: 0,
      );

      // Nonsense pause data cannot shorten a trip that really happened.
      expect(durations.totalSeconds, 600);
      expect(durations.stoppedSeconds, 600);
    });

    test('a non-finite moving figure does not poison the stop time', () {
      final durations = RecordedDurations.from(
        total: const Duration(minutes: 10),
        paused: Duration.zero,
        movingSeconds: double.nan,
      );

      expect(durations.stoppedSeconds, 600);
      expect(durations.stoppedSeconds.isNaN, isFalse);
    });

    test('average speed uses the total, and never divides by zero', () {
      final driving = RecordedDurations.from(
        total: const Duration(seconds: 100),
        paused: Duration.zero,
        movingSeconds: 100,
      );
      expect(driving.averageSpeed(1000), 10);

      final stationary = RecordedDurations.from(
        total: Duration.zero,
        paused: Duration.zero,
        movingSeconds: 0,
      );
      expect(stationary.averageSpeed(1000), 0);
      expect(stationary.averageSpeed(1000).isNaN, isFalse);
    });
  });

  group('the lifecycle a trip actually goes through', () {
    test('START, drive, STOP: the trip accounts for its whole length', () {
      final ledger = PauseLedger();

      final durations = RecordedDurations.from(
        total: const Duration(minutes: 60),
        paused: ledger.total,
        movingSeconds: 3400,
      );

      expect(durations.totalSeconds, 3600);
      expect(durations.pausedSeconds, 0);
      expect(
        durations.movingSeconds + durations.stoppedSeconds,
        durations.totalSeconds,
      );
    });

    test('START, PAUSE, RESUME, STOP: the pause lands in stopped', () {
      final ledger = PauseLedger()
        ..pause(at(30))
        ..resume(at(40));

      // No fixes arrive while paused, so the ten paused minutes are simply
      // ten minutes the GPS did not call movement.
      final durations = RecordedDurations.from(
        total: const Duration(minutes: 60),
        paused: ledger.total,
        movingSeconds: 3000,
      );

      expect(durations.pausedSeconds, 600);
      expect(durations.stoppedSeconds, 600);
      expect(durations.totalSeconds, 3600);
    });

    test('START, PAUSE, STOP while paused: the open pause is not counted', () {
      // The end point is the last fix before the pause, so the total only
      // covers the recorded part and the open pause falls outside it.
      final ledger = PauseLedger()..pause(at(30));
      ledger.discardOpenPause();

      final durations = RecordedDurations.from(
        total: const Duration(minutes: 30),
        paused: ledger.total,
        movingSeconds: 1750,
      );

      expect(durations.totalSeconds, 1800);
      expect(durations.pausedSeconds, 0);
      expect(durations.stoppedSeconds, 50);
    });
  });
}
