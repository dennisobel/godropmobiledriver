import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/models/trip_model.dart';
import 'package:go_drop/features/trips/utils/trip_action_handler.dart';
import 'package:go_drop/features/trips/utils/trip_schedule.dart';

int _nextId = 1;

Trip trip(
  String code, {
  required DateTime start,
  TripStatus status = TripStatus.pending,
  TripType type = TripType.pickup,
  Duration length = const Duration(hours: 1),
  DateTime? actualStart,
  String? route = 'Route A',
}) {
  return Trip(
    id: _nextId++,
    tripId: code,
    driverId: 7,
    routeName: route,
    status: status,
    type: type,
    scheduledStart: start,
    scheduledEnd: start.add(length),
    actualStart: actualStart,
    createdAt: start,
    updatedAt: start,
  );
}

List<String> codes(List<Trip> trips) => [for (final t in trips) t.tripId];

void main() {
  final now = DateTime(2026, 12, 4, 10, 0);

  final running = trip(
    'RUN',
    status: TripStatus.inProgress,
    start: DateTime(2026, 12, 4, 9, 30),
    actualStart: DateTime(2026, 12, 4, 9, 35),
  );
  final slightlyLate = trip('LATE', start: DateTime(2026, 12, 4, 8, 30)); // ended 09:30
  final afternoon = trip('PM', type: TripType.dropoff, start: DateTime(2026, 12, 4, 15, 30));
  final tomorrow = trip('TMRW', start: DateTime(2026, 12, 5, 6, 30));
  final thisMorning = trip('AM', start: DateTime(2026, 12, 4, 6, 30)); // ended 07:30
  final lastWeek = trip('OLD', start: DateTime(2026, 11, 27, 6, 30));
  final done = trip('DONE', status: TripStatus.completed, start: DateTime(2026, 12, 3, 6, 30));
  final cancelled =
      trip('CXL', status: TripStatus.cancelled, start: DateTime(2026, 12, 2, 6, 30));
  final delayedNotStarted =
      trip('DLY', status: TripStatus.delayed, start: DateTime(2026, 12, 4, 7, 0));

  group('TripSchedule', () {
    test('sorts trips into running, upcoming, not started and past', () {
      final s = TripSchedule.of([
        lastWeek,
        done,
        tomorrow,
        afternoon,
        running,
        thisMorning,
        cancelled,
        slightlyLate,
        delayedNotStarted,
      ], now: now);

      expect(codes(s.inProgress), ['RUN']);
      expect(codes(s.upcoming), ['LATE', 'PM', 'TMRW'], reason: 'soonest first');
      expect(codes(s.notStarted), ['AM', 'OLD'], reason: 'newest first');
      expect(codes(s.past), ['DLY', 'DONE', 'CXL'], reason: 'newest first');
      expect(s.length, 9);
      expect(s.focus, same(running));
    });

    test("with nothing running, the focus is the next trip due, not old leftovers", () {
      final s = TripSchedule.of([lastWeek, thisMorning, afternoon], now: now);
      expect(s.focus, same(afternoon));
    });

    test('an unstarted trip stays upcoming for two hours after its scheduled end', () {
      expect(TripSchedule.isMissed(slightlyLate, now: now), isFalse);
      expect(
        TripSchedule.isMissed(slightlyLate, now: DateTime(2026, 12, 4, 11, 31)),
        isTrue,
      );
    });

    test('a trip with no length is judged from its start', () {
      final zero = trip('ZERO', start: DateTime(2026, 12, 4, 7, 0), length: Duration.zero);
      expect(TripSchedule.isMissed(zero, now: DateTime(2026, 12, 4, 8, 59)), isFalse);
      expect(TripSchedule.isMissed(zero, now: DateTime(2026, 12, 4, 9, 1)), isTrue);
    });

    test('a delayed trip that already started counts as running', () {
      final runningLate = trip(
        'RLATE',
        status: TripStatus.delayed,
        start: DateTime(2026, 12, 4, 9, 0),
        actualStart: DateTime(2026, 12, 4, 9, 20),
      );
      expect(codes(TripSchedule.of([runningLate], now: now).inProgress), ['RLATE']);
    });

    test('only scheduled trips can be started (the API refuses the rest)', () {
      expect(TripSchedule.canStart(afternoon), isTrue);
      expect(TripSchedule.canStart(delayedNotStarted), isFalse);
      expect(TripSchedule.canStart(done), isFalse);
    });

    test('empty', () {
      final s = TripSchedule.of(const [], now: now);
      expect(s.isEmpty, isTrue);
      expect(s.focus, isNull);
    });

    test('byDay groups consecutive trips by local day', () {
      final days = TripSchedule.byDay([slightlyLate, afternoon, tomorrow]);
      expect(days, hasLength(2));
      expect(days[0].day, DateTime(2026, 12, 4));
      expect(codes(days[0].trips), ['LATE', 'PM']);
      expect(days[1].day, DateTime(2026, 12, 5));
      expect(codes(days[1].trips), ['TMRW']);
    });
  });

  group('TripLabels', () {
    test('title falls back to the trip code', () {
      expect(TripLabels.title(afternoon), 'Route A');
      expect(TripLabels.title(trip('T-9', start: now, route: '  ')), 'Trip T-9');
      expect(TripLabels.title(trip('T-10', start: now, route: null)), 'Trip T-10');
    });

    test('status words', () {
      expect(TripLabels.status(afternoon), 'Scheduled');
      expect(TripLabels.status(running), 'On the road');
      expect(TripLabels.status(done), 'Completed');
      expect(TripLabels.status(cancelled), 'Cancelled');
      expect(TripLabels.status(delayedNotStarted), 'Delayed');
      final runningLate = trip(
        'RL',
        status: TripStatus.delayed,
        start: now,
        actualStart: now,
      );
      expect(TripLabels.status(runningLate), 'Running late');
    });

    test('place hides the WKT points the API sends', () {
      expect(TripLabels.place('SRID=4326;POINT (36.8172 -1.2864)'), isNull);
      expect(TripLabels.place('POINT(36.8 -1.28)'), isNull);
      expect(TripLabels.place('   '), isNull);
      expect(TripLabels.place(null), isNull);
      expect(TripLabels.place(' Westlands Stage '), 'Westlands Stage');
    });

    test('raw exceptions become a sentence; server messages pass through', () {
      expect(
        TripLabels.friendlyError(
          'Failed to load driver trips: DioException [connection error]: refused',
        ),
        "Couldn't reach the server. Check your connection and try again.",
      );
      expect(
        TripLabels.friendlyError('Failed to load trip details: Bad state: No element'),
        'Something went wrong. Please try again.',
      );
      const server = 'You already have an active trip (TRIP-1). End it before starting another.';
      expect(TripLabels.friendlyError(server), server);
    });
  });

  group('start confirmation', () {
    test('warns when the trip is not due yet', () {
      final message = TripActionHandler.startMessage(afternoon, now: now);
      expect(message, contains('Drop-off on Route A, scheduled Today 15:30.'));
      expect(message, contains("isn't due for 5 h 30 min"));
    });

    test('on time, it says the location is shared', () {
      final soon = trip('SOON', start: DateTime(2026, 12, 4, 10, 15));
      final message = TripActionHandler.startMessage(soon, now: now);
      expect(message, isNot(contains("isn't due")));
      expect(message, contains('shared live'));
    });
  });
}
