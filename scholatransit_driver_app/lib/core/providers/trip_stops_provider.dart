import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/trip_stop_model.dart';
import '../services/api_service.dart';
import 'trip_provider.dart';

/// Stop-by-stop progression state for the driver's active trip.
///
/// Source of truth is the backend snapshot at
/// GET /tracking/trips/{trip_id}/stops/ — arrive/depart/skip post back and the
/// backend may also auto-advance via geofence, so we refresh on an interval
/// while a trip is running.
class TripStopsState {
  final bool isLoading;
  final String? tripId;
  final List<TripStop> stops;
  final int? nextSequence;
  final String? error;

  const TripStopsState({
    this.isLoading = false,
    this.tripId,
    this.stops = const [],
    this.nextSequence,
    this.error,
  });

  TripStop? get nextStop {
    if (nextSequence == null) return null;
    for (final stop in stops) {
      if (stop.sequence == nextSequence) return stop;
    }
    return null;
  }

  int get completedCount => stops.where((s) => s.isDone).length;

  TripStopsState copyWith({
    bool? isLoading,
    String? tripId,
    List<TripStop>? stops,
    int? nextSequence,
    bool clearNextSequence = false,
    String? error,
  }) {
    return TripStopsState(
      isLoading: isLoading ?? this.isLoading,
      tripId: tripId ?? this.tripId,
      stops: stops ?? this.stops,
      nextSequence:
          clearNextSequence ? null : (nextSequence ?? this.nextSequence),
      error: error,
    );
  }
}

class TripStopsNotifier extends StateNotifier<TripStopsState> {
  TripStopsNotifier(this._ref) : super(const TripStopsState()) {
    // Follow the active trip: load stops when a trip starts, clear when it ends.
    _ref.listen<TripState>(tripProvider, (previous, next) {
      final prevId = previous?.currentTrip?.tripId;
      final nextTrip = next.currentTrip;
      if (nextTrip == null || !nextTrip.isActive) {
        if (state.tripId != null) _clear();
        return;
      }
      if (nextTrip.tripId != prevId || state.tripId != nextTrip.tripId) {
        unawaited(loadStops(nextTrip.tripId));
      }
    }, fireImmediately: true);
  }

  final Ref _ref;
  Timer? _refreshTimer;

  void _clear() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    state = const TripStopsState();
  }

  void _ensureRefreshTimer() {
    _refreshTimer ??= Timer.periodic(const Duration(seconds: 20), (_) {
      final tripId = state.tripId;
      if (tripId != null) {
        unawaited(loadStops(tripId, silent: true));
      }
    });
  }

  Future<void> loadStops(String tripId, {bool silent = false}) async {
    if (!silent) {
      state = state.copyWith(isLoading: true, tripId: tripId);
    }
    final response = await ApiService.get<Map<String, dynamic>>(
      '/tracking/trips/$tripId/stops/',
    );
    if (!mounted) return;
    if (response.success && response.data != null) {
      final data = response.data!;
      final stops = (data['stops'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((s) => TripStop.fromJson(Map<String, dynamic>.from(s)))
          .toList()
        ..sort((a, b) => a.sequence.compareTo(b.sequence));
      state = TripStopsState(
        isLoading: false,
        tripId: tripId,
        stops: stops,
        nextSequence: (data['next_sequence'] as num?)?.toInt(),
      );
      _ensureRefreshTimer();
    } else if (!silent) {
      state = state.copyWith(
        isLoading: false,
        error: response.error ?? 'Failed to load trip stops',
      );
    }
  }

  /// POST arrive / depart / skip for a stop, then apply the server's answer.
  Future<bool> _stopAction(int sequence, String action) async {
    final tripId = state.tripId;
    if (tripId == null) return false;
    final response = await ApiService.post<Map<String, dynamic>>(
      '/tracking/trips/$tripId/stops/$sequence/$action/',
    );
    if (!mounted) return false;
    if (response.success && response.data != null) {
      final data = response.data!;
      final updated = data['stop'];
      final stops = [...state.stops];
      if (updated is Map) {
        final parsed = TripStop.fromJson(Map<String, dynamic>.from(updated));
        final idx = stops.indexWhere((s) => s.sequence == parsed.sequence);
        if (idx >= 0) stops[idx] = parsed;
      }
      final next = data['next_stop'];
      state = state.copyWith(
        stops: stops,
        nextSequence:
            next is Map ? (next['sequence'] as num?)?.toInt() : null,
        clearNextSequence: next is! Map,
      );
      return true;
    }
    state = state.copyWith(error: response.error ?? 'Action failed');
    return false;
  }

  Future<bool> markArrived(int sequence) => _stopAction(sequence, 'arrive');
  Future<bool> markDeparted(int sequence) => _stopAction(sequence, 'depart');
  Future<bool> markSkipped(int sequence) => _stopAction(sequence, 'skip');

  /// Re-pull after a check-in so the stop's student `checked` flags update.
  Future<void> refreshAfterCheckin() async {
    final tripId = state.tripId;
    if (tripId != null) {
      await loadStops(tripId, silent: true);
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}

final tripStopsProvider =
    StateNotifierProvider<TripStopsNotifier, TripStopsState>((ref) {
  return TripStopsNotifier(ref);
});
