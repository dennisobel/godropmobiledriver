import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/models/trip_stop_model.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/providers/trip_stops_provider.dart';
import '../models/face_capture.dart';
import '../services/face_capture_pipeline.dart';
import '../services/face_checkin_api.dart';

class StopCheckinState {
  const StopCheckinState({
    this.captures = const [],
    this.recorded = const {},
    this.undone = const {},
    this.serviceDown = false,
  });

  /// Newest first.
  final List<FaceCapture> captures;

  /// Students checked in/out from this screen, by when — shown as done before
  /// the next stops refresh confirms it.
  final Map<int, DateTime> recorded;

  /// Students whose check-in was undone here, by when.
  final Map<int, DateTime> undone;

  /// The server said face recognition is offline (503).
  final bool serviceDown;

  bool isDone(TripStopStudent student) =>
      recorded.containsKey(student.id) ||
      (student.checked && !undone.containsKey(student.id));

  StopCheckinState copyWith({
    List<FaceCapture>? captures,
    Map<int, DateTime>? recorded,
    Map<int, DateTime>? undone,
    bool? serviceDown,
  }) {
    return StopCheckinState(
      captures: captures ?? this.captures,
      recorded: recorded ?? this.recorded,
      undone: undone ?? this.undone,
      serviceDown: serviceDown ?? this.serviceDown,
    );
  }
}

int _byName(TripStopStudent a, TripStopStudent b) =>
    a.name.toLowerCase().compareTo(b.name.toLowerCase());

/// Students still to check at [stop]: anyone done is gone, A–Z.
List<TripStopStudent> remainingAtStop(TripStop stop, StopCheckinState state) =>
    stop.students.where((s) => !state.isDone(s)).toList()..sort(_byName);

/// Students still to check anywhere on the trip in [mode] ('pickup' or
/// 'dropoff') — for a child who turns up at the wrong stop. A–Z.
List<TripStopStudent> remainingOnTrip(
  List<TripStop> stops,
  String mode,
  StopCheckinState state,
) {
  final byId = <int, TripStopStudent>{};
  for (final stop in stops) {
    for (final student in stop.students) {
      final action = student.isPickup ? 'pickup' : 'dropoff';
      if (action == mode && !state.isDone(student)) {
        byId.putIfAbsent(student.id, () => student);
      }
    }
  }
  return byId.values.toList()..sort(_byName);
}

List<TripStopStudent> searchStudents(List<TripStopStudent> students, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return students;
  return students
      .where((s) =>
          s.name.toLowerCase().contains(q) ||
          (s.studentCode ?? '').toLowerCase().contains(q))
      .toList();
}

class ManualCheckinResult {
  const ManualCheckinResult({this.sessionId, this.error, this.alreadyRecorded = false});

  final int? sessionId;
  final String? error;
  final bool alreadyRecorded;

  bool get ok => error == null;
}

/// Face captures for one stop: a parallel upload queue that never blocks the
/// camera, plus the roster actions (manual check-in, undo, corrections).
class StopCheckinNotifier extends StateNotifier<StopCheckinState> {
  StopCheckinNotifier(this._ref, this.tripStopId) : super(const StopCheckinState());

  final Ref _ref;
  final int tripStopId;

  /// Called once per finished capture (haptics, scanner retry).
  void Function(FaceCapture capture)? onResult;

  static const _maxInFlight = 3;
  static const _maxAttempts = 5;
  static const _maxKept = 30;
  final _queue = ListQueue<String>();
  int _inFlight = 0;
  Timer? _refreshTimer;
  final _uuid = const Uuid();

  TripStop? get stop {
    for (final s in _ref.read(tripStopsProvider).stops) {
      if (s.tripStopId == tripStopId) return s;
    }
    return null;
  }

  /// The scanner's mode at this stop: boarding or leaving the bus.
  String get mode => (stop?.isPickupPhase ?? true) ? 'pickup' : 'dropoff';

  FaceCapture? capture(String id) {
    for (final c in state.captures) {
      if (c.id == id) return c;
    }
    return null;
  }

  FaceCapture? latestForTrack(int trackingId) {
    for (final c in state.captures) {
      if (c.trackingId == trackingId) return c;
    }
    return null;
  }

  void addCapture(FaceCaptureEvent event) {
    final capture = FaceCapture(
      id: _uuid.v4(),
      trackingId: event.trackingId,
      jpeg: event.jpeg,
      capturedAt: event.capturedAt,
    );
    state = state.copyWith(captures: [capture, ...state.captures].take(_maxKept).toList());
    _queue.add(capture.id);
    _pump();
  }

  /// Retry a capture that failed (e.g. after the face service came back).
  void retry(String id) {
    final c = capture(id);
    if (c == null || c.isPending) return;
    _update(id, (c) => c.copyWith(status: CaptureStatus.queued, attempts: 0));
    _queue.add(id);
    _pump();
  }

  void _pump() {
    while (_inFlight < _maxInFlight && _queue.isNotEmpty) {
      final id = _queue.removeFirst();
      _inFlight++;
      _identify(id).whenComplete(() {
        _inFlight--;
        if (mounted) _pump();
      });
    }
  }

  Future<void> _identify(String id) async {
    final trip = _ref.read(tripProvider).currentTrip;
    final current = capture(id);
    if (current == null) return;
    if (trip == null) {
      _finish(id, (c) => c.copyWith(status: CaptureStatus.failed, message: 'No active trip'));
      return;
    }
    final attempt = current.attempts + 1;
    _update(id, (c) => c.copyWith(status: CaptureStatus.uploading, attempts: attempt));

    final response = await FaceCheckinApi.identify(
      capture: current,
      tripId: trip.tripId,
      tripStopId: tripStopId,
      mode: mode,
    );
    if (!mounted) return;

    if (response.success && response.data != null) {
      if (state.serviceDown) state = state.copyWith(serviceDown: false);
      _applyResult(id, response.data!);
      return;
    }
    if (response.statusCode == null && attempt < _maxAttempts) {
      // No connection: keep the capture and try again shortly.
      _update(id, (c) => c.copyWith(status: CaptureStatus.queued, message: 'Waiting for network'));
      Timer(Duration(seconds: math.min(1 << attempt, 16)), () {
        if (!mounted) return;
        _queue.add(id);
        _pump();
      });
      return;
    }
    final down = response.statusCode == 503;
    if (down) state = state.copyWith(serviceDown: true);
    _finish(
      id,
      (c) => c.copyWith(
        status: CaptureStatus.failed,
        message: down ? 'Recognition offline' : (response.error ?? 'Not sent'),
      ),
    );
  }

  void _applyResult(String id, Map<String, dynamic> data) {
    final student = CaptureStudent.fromJson(data['student']);
    final status = data['correction'] == 'undone'
        ? CaptureStatus.undone
        : switch (data['outcome']) {
            'matched' => CaptureStatus.matched,
            'already_checked_in' => CaptureStatus.already,
            'ambiguous' => CaptureStatus.ambiguous,
            'unknown' => CaptureStatus.unknown,
            'no_face' => CaptureStatus.noFace,
            _ => CaptureStatus.failed,
          };
    // A correction makes whatever the scanner decided moot.
    final resolved = data['correction'] == 'confirmed' || data['correction'] == 'reassigned';
    final effective = resolved ? CaptureStatus.matched : status;
    if (student != null &&
        (effective == CaptureStatus.matched || effective == CaptureStatus.already)) {
      _markRecorded(student.id);
    }
    final candidates = (data['candidates'] as List<dynamic>? ?? [])
        .map(CaptureStudent.fromJson)
        .whereType<CaptureStudent>()
        .toList();
    _finish(
      id,
      (c) => c.copyWith(
        status: effective,
        message: data['message']?.toString(),
        student: student,
        clearStudent: student == null,
        checkinType: data['checkin_type']?.toString(),
        candidates: candidates,
        onServer: true,
      ),
    );
    _scheduleRefresh();
  }

  /// Who a capture was: confirms an ambiguous one, names an unrecognised one,
  /// or corrects a wrong match. Returns an error message, or null.
  Future<String?> assign(String captureId, TripStopStudent student) async {
    final current = capture(captureId);
    if (current == null) return 'Capture not found';
    if (!current.onServer) {
      // The upload never got through; record the child from the roster.
      final result = await checkInManually(student);
      if (result.ok) {
        _update(
          captureId,
          (c) => c.copyWith(
            status: CaptureStatus.matched,
            student: CaptureStudent(id: student.id, name: student.name, firstName: student.name.split(' ').first),
            message: '${student.name.split(' ').first} checked ${student.isPickup ? 'in' : 'out'}',
          ),
        );
      }
      return result.error;
    }
    final previous = current.status == CaptureStatus.matched ? current.student?.id : null;
    final response = await FaceCheckinApi.resolve(captureId, studentId: student.id);
    if (!mounted) return null;
    if (!response.success || response.data == null) {
      return response.error ?? 'Could not save';
    }
    if (previous != null && previous != student.id) _markUndone(previous);
    _applyResult(captureId, response.data!);
    return null;
  }

  Future<String?> undo(String captureId) async {
    final current = capture(captureId);
    if (current == null) return 'Capture not found';
    final response = await FaceCheckinApi.resolve(captureId, undo: true);
    if (!mounted) return null;
    if (!response.success) return response.error ?? 'Could not undo';
    final student = current.student;
    if (student != null && current.status == CaptureStatus.matched) _markUndone(student.id);
    _update(captureId, (c) => c.copyWith(status: CaptureStatus.undone, message: 'Undone'));
    _scheduleRefresh();
    return null;
  }

  Future<ManualCheckinResult> checkInManually(TripStopStudent student) async {
    final trip = _ref.read(tripProvider).currentTrip;
    if (trip == null) return const ManualCheckinResult(error: 'No active trip');
    final response = await FaceCheckinApi.manualCheckin(
      studentId: student.id,
      checkinType: student.isPickup ? 'pickup' : 'dropoff',
      tripId: trip.tripId,
      vehicleId: trip.vehicleId,
      routeId: trip.routeId,
      stopId: stop?.stopId,
    );
    if (!mounted) return const ManualCheckinResult();
    if (!response.success) {
      return ManualCheckinResult(error: response.error ?? 'Check-in failed');
    }
    _markRecorded(student.id);
    _scheduleRefresh();
    final session = response.data?['session'];
    return ManualCheckinResult(
      sessionId: session is Map ? (session['id'] as num?)?.toInt() : null,
      alreadyRecorded: response.data?['already_recorded'] == true,
    );
  }

  Future<String?> undoManual(TripStopStudent student, int sessionId) async {
    final response = await FaceCheckinApi.cancelSession(sessionId);
    if (!mounted) return null;
    if (!response.success) return response.error ?? 'Could not undo';
    _markUndone(student.id);
    _scheduleRefresh();
    return null;
  }

  void _markRecorded(int studentId) {
    state = state.copyWith(
      recorded: {...state.recorded, studentId: DateTime.now()},
      undone: Map.of(state.undone)..remove(studentId),
    );
  }

  void _markUndone(int studentId) {
    state = state.copyWith(
      undone: {...state.undone, studentId: DateTime.now()},
      recorded: Map.of(state.recorded)..remove(studentId),
    );
  }

  void _update(String id, FaceCapture Function(FaceCapture) change) {
    state = state.copyWith(
      captures: [for (final c in state.captures) c.id == id ? change(c) : c],
    );
  }

  void _finish(String id, FaceCapture Function(FaceCapture) change) {
    _update(id, change);
    final done = capture(id);
    if (done != null) onResult?.call(done);
  }

  /// Pull the stops (and the Students tab) after changes settle. Optimistic
  /// marks made before the refresh started are then the server's to show.
  void _scheduleRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 1200), () async {
      final startedAt = DateTime.now();
      await _ref.read(tripStopsProvider.notifier).refreshAfterCheckin();
      if (!mounted) return;
      Map<int, DateTime> newerThanRefresh(Map<int, DateTime> marks) =>
          {for (final e in marks.entries) if (e.value.isAfter(startedAt)) e.key: e.value};
      state = state.copyWith(
        recorded: newerThanRefresh(state.recorded),
        undone: newerThanRefresh(state.undone),
      );
      final trip = _ref.read(tripProvider).currentTrip;
      if (trip != null) {
        unawaited(_ref.read(tripProvider.notifier).loadTripStudents(trip.id));
      }
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}

final stopCheckinProvider = StateNotifierProvider.autoDispose
    .family<StopCheckinNotifier, StopCheckinState, int>(
  (ref, tripStopId) => StopCheckinNotifier(ref, tripStopId),
);
