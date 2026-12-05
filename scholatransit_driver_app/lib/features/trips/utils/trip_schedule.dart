import '../../../core/models/trip_model.dart';
import '../../../core/utils/time_format.dart';

/// The driver's trips, sorted into what is running, what is next, and what is over.
///
/// The trips endpoint returns every trip the driver has had, unpaginated. Trips the
/// scheduler generated but nobody started stay "scheduled" for good, so a plain
/// "scheduled = upcoming" split put last week's unstarted runs at the top of Upcoming
/// (oldest first) and made the dashboard lead with them.
class TripSchedule {
  /// Running now. The API allows one trip in progress per driver, so normally one.
  final List<Trip> inProgress;

  /// Not started and still due: soonest first.
  final List<Trip> upcoming;

  /// Never started, and more than [missedAfter] past their scheduled end: newest first.
  final List<Trip> notStarted;

  /// Completed, cancelled, or delayed without starting: newest first.
  final List<Trip> past;

  const TripSchedule._({
    required this.inProgress,
    required this.upcoming,
    required this.notStarted,
    required this.past,
  });

  /// How long after its scheduled end an unstarted trip stays in Upcoming. A driver running
  /// a little late still finds the trip at the top; a morning run nobody started doesn't
  /// sit above the afternoon one all day.
  static const missedAfter = Duration(hours: 2);

  factory TripSchedule.of(Iterable<Trip> trips, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final inProgress = <Trip>[];
    final upcoming = <Trip>[];
    final notStarted = <Trip>[];
    final past = <Trip>[];

    for (final trip in trips) {
      if (trip.isActive) {
        inProgress.add(trip);
      } else if (canStart(trip)) {
        (isMissed(trip, now: at) ? notStarted : upcoming).add(trip);
      } else {
        past.add(trip);
      }
    }

    int soonestFirst(Trip a, Trip b) => a.scheduledStart.compareTo(b.scheduledStart);
    int newestFirst(Trip a, Trip b) => b.scheduledStart.compareTo(a.scheduledStart);
    inProgress.sort(
      (a, b) => (b.actualStart ?? b.scheduledStart).compareTo(a.actualStart ?? a.scheduledStart),
    );
    upcoming.sort(soonestFirst);
    notStarted.sort(newestFirst);
    past.sort(newestFirst);

    return TripSchedule._(
      inProgress: inProgress,
      upcoming: upcoming,
      notStarted: notStarted,
      past: past,
    );
  }

  /// The API starts only scheduled trips; anything else gets a 400.
  static bool canStart(Trip trip) => trip.status == TripStatus.pending;

  /// An unstarted trip whose time has clearly passed.
  static bool isMissed(Trip trip, {DateTime? now}) {
    final end = trip.scheduledEnd.isAfter(trip.scheduledStart)
        ? trip.scheduledEnd
        : trip.scheduledStart;
    return (now ?? DateTime.now()).isAfter(end.add(missedAfter));
  }

  bool get isEmpty =>
      inProgress.isEmpty && upcoming.isEmpty && notStarted.isEmpty && past.isEmpty;

  int get length => inProgress.length + upcoming.length + notStarted.length + past.length;

  /// What the dashboard leads with: the trip running, else the next one due.
  Trip? get focus {
    if (inProgress.isNotEmpty) return inProgress.first;
    if (upcoming.isNotEmpty) return upcoming.first;
    return null;
  }

  /// [trips] grouped by local calendar day, keeping their order.
  static List<TripDay> byDay(List<Trip> trips) {
    final days = <TripDay>[];
    for (final trip in trips) {
      final day = TimeFormat.day(trip.scheduledStart);
      if (days.isEmpty || days.last.day != day) {
        days.add(TripDay(day, [trip]));
      } else {
        days.last.trips.add(trip);
      }
    }
    return days;
  }
}

/// One day's worth of trips.
class TripDay {
  final DateTime day;
  final List<Trip> trips;

  TripDay(this.day, this.trips);
}

/// Words the driver sees for a trip.
class TripLabels {
  TripLabels._();

  static String type(TripType type) {
    switch (type) {
      case TripType.pickup:
        return 'Pickup';
      case TripType.dropoff:
        return 'Drop-off';
      case TripType.scheduled:
        return 'Scheduled trip';
      case TripType.emergency:
        return 'Emergency trip';
    }
  }

  /// The route's name, or the trip's code when the route has none.
  static String title(Trip trip) {
    final route = trip.routeName?.trim() ?? '';
    return route.isNotEmpty ? route : 'Trip ${trip.tripId}';
  }

  static String status(Trip trip) {
    switch (trip.status) {
      case TripStatus.pending:
        return 'Scheduled';
      case TripStatus.inProgress:
        return 'On the road';
      case TripStatus.completed:
        return 'Completed';
      case TripStatus.cancelled:
        return 'Cancelled';
      case TripStatus.delayed:
        return trip.actualStart != null ? 'Running late' : 'Delayed';
    }
  }

  /// A place name fit to show, or null. The tracking API sends start and end points as
  /// WKT ("SRID=4326;POINT (36.8 -1.28)"), which used to be printed as-is.
  static String? place(String? raw) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return null;
    final upper = text.toUpperCase();
    if (upper.startsWith('SRID') || upper.startsWith('POINT')) return null;
    return text;
  }

  /// Error text for the driver. Raw exception dumps ("DioException [connection error]...")
  /// become a plain sentence; the server's own messages pass through.
  static String friendlyError(String error) {
    final lower = error.toLowerCase();
    const network = [
      'socketexception',
      'dioexception',
      'connection',
      'timed out',
      'timeout',
      'failed host lookup',
      'network',
    ];
    if (network.any(lower.contains)) {
      return "Couldn't reach the server. Check your connection and try again.";
    }
    if (lower.contains('exception') || lower.contains('bad state')) {
      return 'Something went wrong. Please try again.';
    }
    return error;
  }
}
