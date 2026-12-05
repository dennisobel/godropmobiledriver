import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/core/models/trip_model.dart';
import 'package:go_drop/core/models/trip_stop_model.dart';
import 'package:go_drop/core/providers/trip_provider.dart';
import 'package:go_drop/core/providers/trip_stops_provider.dart';
import 'package:go_drop/core/services/storage_service.dart';
import 'package:go_drop/features/dashboard/widgets/trip_hero_card.dart';
import 'package:go_drop/features/trips/screens/trips_screen.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders the schedule and the dashboard's trip card with a realistic mix of trips, and
/// checks what a driver sees and that start/end ask first. Set SCREENSHOT_DIR to also
/// save PNGs of each state.

class _FakeTrips extends TripNotifier {
  _FakeTrips(TripState initial) {
    state = initial;
  }

  @override
  Future<void> loadDriverSchedule() async {}

  @override
  Future<void> loadActiveTrips() async {}
}

class _FakeStops extends TripStopsNotifier {
  _FakeStops(super.ref, this._loaded);

  final TripStopsState _loaded;

  @override
  Future<void> loadStops(String tripId, {bool silent = false}) async {
    state = _loaded;
  }
}

int _nextId = 1;

Trip _trip(
  String code,
  String route, {
  required DateTime start,
  TripStatus status = TripStatus.pending,
  TripType type = TripType.pickup,
  DateTime? actualStart,
}) {
  return Trip(
    id: _nextId++,
    tripId: code,
    driverId: 7,
    routeName: route,
    vehicleName: 'KDA 123X',
    status: status,
    type: type,
    scheduledStart: start,
    scheduledEnd: start.add(const Duration(minutes: 50)),
    actualStart: actualStart,
    createdAt: start,
    updatedAt: start,
  );
}

TripStop _stop(int sequence, String name, TripStopStatus status, {int waiting = 0}) {
  return TripStop(
    tripStopId: sequence,
    sequence: sequence,
    status: status,
    stopId: 100 + sequence,
    name: name,
    students: [
      for (var i = 0; i < waiting; i++)
        TripStopStudent(id: sequence * 10 + i, name: 'Student $i'),
    ],
  );
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    hiveDir = await Directory.systemTemp.createTemp('driver_trip_screens_test');
    Hive.init(hiveDir.path);
    await StorageService.init();
    // Real icon glyphs in the screenshots (tests otherwise draw them as boxes).
    try {
      final loader = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await loader.load();
    } catch (_) {}
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      await hiveDir.delete(recursive: true);
    } catch (_) {}
  });

  final now = DateTime.now();
  DateTime day(int offset, int hour, int minute) =>
      DateTime(now.year, now.month, now.day + offset, hour, minute);

  final running = _trip(
    'RUN',
    'Westlands Morning',
    status: TripStatus.inProgress,
    start: now.subtract(const Duration(minutes: 30)),
    actualStart: now.subtract(const Duration(minutes: 25)),
  );
  final soon = _trip(
    'SOON',
    'Kilimani Loop',
    type: TripType.dropoff,
    start: now.add(const Duration(minutes: 40)),
  );
  final later = _trip('LATER', 'Lavington Run', start: day(3, 6, 30));
  final missed1 = _trip('M1', 'Westlands Morning', start: day(-1, 6, 30));
  final missed2 = _trip('M2', 'Westlands Morning', start: day(-2, 6, 30));
  final done = _trip(
    'DONE',
    'Kilimani Loop',
    status: TripStatus.completed,
    type: TripType.dropoff,
    start: day(-1, 15, 30),
    actualStart: day(-1, 15, 34),
  );
  final cancelled = _trip(
    'CXL',
    'Lavington Run',
    status: TripStatus.cancelled,
    start: day(-3, 6, 30),
  );

  final stops = TripStopsState(
    tripId: 'RUN',
    stops: [
      _stop(1, 'Kileleshwa Gate', TripStopStatus.departed),
      _stop(2, 'Riverside Drive', TripStopStatus.departed),
      _stop(3, 'Westlands Stage', TripStopStatus.pending, waiting: 3),
      _stop(4, 'Parklands Road', TripStopStatus.pending, waiting: 2),
      _stop(5, 'School', TripStopStatus.pending),
    ],
    nextSequence: 3,
  );

  Future<void> shoot(WidgetTester tester, GlobalKey key, String name) async {
    final dir = Platform.environment['SCREENSHOT_DIR'];
    if (dir == null || dir.isEmpty) return;
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
    });
  }

  Future<GlobalKey> pump(
    WidgetTester tester,
    Widget child, {
    required TripState trips,
    TripStopsState? stopsState,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(
      ProviderScope(
        // A new container each time: a rebuilt scope keeps its first overrides' state.
        key: UniqueKey(),
        overrides: [
          tripProvider.overrideWith((ref) => _FakeTrips(trips)),
          tripStopsProvider.overrideWith(
            (ref) => _FakeStops(ref, stopsState ?? const TripStopsState()),
          ),
        ],
        child: ScreenUtilInit(
          designSize: const Size(375, 812),
          // Around the whole app, so dialogs land in the screenshots too.
          builder: (context, _) => RepaintBoundary(
            key: key,
            child: MaterialApp(debugShowCheckedModeBanner: false, home: child),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => GoogleFonts.pendingFonts());
    await tester.pump();
    return key;
  }

  Widget heroOnly() => Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: const [TripHeroCard()]),
          ),
        ),
      );

  group('dashboard trip card', () {
    testWidgets('running: next stop, progress, map and check-in', (tester) async {
      final key = await pump(
        tester,
        heroOnly(),
        trips: TripState(trips: [running, soon], currentTrip: running),
        stopsState: stops,
      );
      expect(find.text('ON THE ROAD'), findsOneWidget);
      expect(find.text('Westlands Morning'), findsOneWidget);
      expect(find.text('Next stop: Westlands Stage'), findsOneWidget);
      expect(find.textContaining('2 of 5 stops done'), findsOneWidget);
      expect(find.textContaining('Started '), findsOneWidget);
      expect(find.text('Open map'), findsOneWidget);
      expect(find.text('Check in (3)'), findsOneWidget);
      await shoot(tester, key, 'driver_hero_running');
    });

    testWidgets('next trip soon: Start asks before doing anything', (tester) async {
      final key = await pump(tester, heroOnly(), trips: TripState(trips: [soon, later]));
      expect(find.text('NEXT TRIP'), findsOneWidget);
      expect(find.text('Kilimani Loop'), findsOneWidget);
      expect(find.textContaining('Starts in'), findsOneWidget);
      expect(find.text('Details'), findsOneWidget);
      await shoot(tester, key, 'driver_hero_next');

      await tester.tap(find.text('Start trip'));
      await tester.pumpAndSettle();
      expect(find.text('Start this trip?'), findsOneWidget);
      expect(find.textContaining('Drop-off on Kilimani Loop'), findsOneWidget);
      await shoot(tester, key, 'driver_hero_start_confirm');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Start this trip?'), findsNothing);
      expect(find.text('Start trip'), findsOneWidget, reason: 'nothing started');
    });

    testWidgets('next trip days away: no Start button, just the schedule', (tester) async {
      await pump(tester, heroOnly(), trips: TripState(trips: [later, missed1]));
      expect(find.text('Lavington Run'), findsOneWidget);
      expect(find.text('Start trip'), findsNothing);
      expect(find.text('View schedule'), findsOneWidget);
    });

    testWidgets('nothing scheduled, loading, and failed', (tester) async {
      await pump(tester, heroOnly(), trips: TripState(trips: [done, missed1]));
      expect(find.text('No trips coming up'), findsOneWidget);

      await pump(tester, heroOnly(), trips: const TripState(isLoading: true));
      expect(find.text('Loading your trips…'), findsOneWidget);

      await pump(
        tester,
        heroOnly(),
        trips: const TripState(
          error: 'Failed to load driver trips: DioException [connection error]',
        ),
      );
      expect(find.text("Couldn't load your trips"), findsOneWidget);
      expect(find.textContaining("Couldn't reach the server"), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('schedule', () {
    testWidgets('running first, then upcoming by day; old ones folded away', (tester) async {
      final key = await pump(
        tester,
        const TripsScreen(),
        trips: TripState(
          trips: [cancelled, missed2, later, done, soon, missed1, running],
          currentTrip: running,
        ),
      );
      expect(find.text('A trip is running'), findsOneWidget);
      expect(find.text('On the road'), findsWidgets);
      expect(find.text('End trip'), findsOneWidget);
      expect(find.text('Open map'), findsOneWidget);
      await shoot(tester, key, 'driver_schedule_top');

      // Ending asks first.
      await tester.tap(find.text('End trip'));
      await tester.pumpAndSettle();
      expect(find.text('End this trip?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      final list = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first;
      await tester.scrollUntilVisible(find.text('Upcoming'), 300, scrollable: list);
      await tester.scrollUntilVisible(find.text('Start trip').first, 300, scrollable: list);
      expect(find.text('Start trip'), findsWidgets);

      await tester.scrollUntilVisible(find.text('Show 2'), 300, scrollable: list);
      expect(find.text('Not started'), findsOneWidget, reason: 'folded: title only');
      await tester.tap(find.text('Show 2'));
      await tester.pumpAndSettle();
      expect(find.text('Hide'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Past'), 300, scrollable: list);
      await tester.scrollUntilVisible(find.text('Cancelled'), 300, scrollable: list);
      expect(find.text('Completed'), findsOneWidget);
      await shoot(tester, key, 'driver_schedule_bottom');
    });

    testWidgets('a failed first load says so and offers a retry', (tester) async {
      await pump(
        tester,
        const TripsScreen(),
        trips: const TripState(error: 'Failed to load driver trips: SocketException'),
      );
      expect(find.text("Couldn't load your schedule"), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('no trips at all', (tester) async {
      await pump(tester, const TripsScreen(), trips: const TripState());
      expect(find.text('No trips yet'), findsOneWidget);
      expect(find.text('Nothing coming up'), findsOneWidget);
    });
  });
}
