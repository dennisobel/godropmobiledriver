import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/models/trip_model.dart';
import '../../../core/providers/location_provider.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_format.dart';
import 'trip_schedule.dart';

/// Starts and ends trips from any screen, the same way everywhere: ask first, then make sure
/// there is a GPS fix, then call the API and say how it went.
class TripActionHandler {
  static const String _locationErrorMessage =
      'Unable to get current location. Please enable location services.';

  /// How far ahead of its scheduled start a trip can be started without an extra warning.
  static const _earlyStartWarning = Duration(minutes: 30);

  static Future<bool> _ensurePosition({
    required WidgetRef ref,
    required BuildContext context,
  }) async {
    final locationState = ref.read(locationProvider);
    final currentPosition = locationState.currentPosition;
    if (currentPosition != null) return true;

    await ref.read(locationProvider.notifier).getCurrentPosition();
    final updatedPosition = ref.read(locationProvider).currentPosition;
    if (updatedPosition != null) return true;

    if (!context.mounted) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(_locationErrorMessage),
        backgroundColor: AppTheme.errorColor,
      ),
    );
    return false;
  }

  static Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String message,
    required String action,
    required Color color,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  static void _showError(BuildContext context, String? error) {
    if (error == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(TripLabels.friendlyError(error)),
        backgroundColor: AppTheme.errorColor,
      ),
    );
  }

  /// The text of the "Start this trip?" question, warning when the trip is not due yet.
  static String startMessage(Trip trip, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final when = TimeFormat.dayAndClock(trip.scheduledStart, now: at);
    final what = '${TripLabels.type(trip.type)} on ${TripLabels.title(trip)}, scheduled $when.';
    final early = trip.scheduledStart.difference(at);
    if (early > _earlyStartWarning) {
      return '$what\n\nThis trip isn\'t due for ${TimeFormat.duration(early)}. '
          'Start it now anyway?';
    }
    return '$what\n\nYour location is shared live while the trip runs.';
  }

  /// Asks, then starts [trip]. Returns true when the trip started. [onConfirmed] runs once
  /// the driver has said yes, before the GPS fix and the API call (to show a spinner).
  static Future<bool> startTrip({
    required WidgetRef ref,
    required BuildContext context,
    required Trip trip,
    bool confirm = true,
    VoidCallback? onConfirmed,
  }) async {
    // The API refuses a second running trip; say so before asking for GPS.
    final running = ref
        .read(tripProvider)
        .trips
        .where((t) => t.status == TripStatus.inProgress && t.tripId != trip.tripId)
        .toList();
    if (running.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Finish your current trip first'),
          content: Text(
            '${TripLabels.title(running.first)} is still running. '
            'End it before starting another trip.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return false;
    }

    if (confirm) {
      final ok = await _confirm(
        context,
        title: 'Start this trip?',
        message: startMessage(trip),
        action: 'Start trip',
        color: AppTheme.successColor,
      );
      if (!ok || !context.mounted) return false;
    }
    onConfirmed?.call();

    final hasPosition = await _ensurePosition(ref: ref, context: context);
    if (!hasPosition) return false;
    if (!context.mounted) return false;

    final router = GoRouter.maybeOf(context);
    final position = ref.read(locationProvider).currentPosition!;
    final success = await ref.read(tripProvider.notifier).startTrip(
          trip.tripId,
          startLocation: trip.startLocation ?? 'Unknown Location',
          latitude: position.latitude,
          longitude: position.longitude,
        );

    if (success) {
      if (!context.mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Trip started: ${TripLabels.title(trip)}'),
          backgroundColor: AppTheme.successColor,
          action: router == null
              ? null
              : SnackBarAction(
                  label: 'Open map',
                  textColor: Colors.white,
                  onPressed: () => router.go('/map'),
                ),
        ),
      );
      return true;
    }

    if (context.mounted) _showError(context, ref.read(tripProvider).error);
    return false;
  }

  /// Asks, then ends [trip]. Returns true when the trip ended. [onConfirmed] as for [startTrip].
  static Future<bool> endTrip({
    required WidgetRef ref,
    required BuildContext context,
    required Trip trip,
    bool confirm = true,
    VoidCallback? onConfirmed,
  }) async {
    if (confirm) {
      final ok = await _confirm(
        context,
        title: 'End this trip?',
        message: '${TripLabels.title(trip)} will be marked completed. '
            'Every student on board must be checked out first.',
        action: 'End trip',
        color: AppTheme.errorColor,
      );
      if (!ok || !context.mounted) return false;
    }
    onConfirmed?.call();

    final hasPosition = await _ensurePosition(ref: ref, context: context);
    if (!hasPosition) return false;
    if (!context.mounted) return false;

    final position = ref.read(locationProvider).currentPosition!;
    final success = await ref.read(tripProvider.notifier).endTrip(
          trip: trip,
          endLocation: trip.endLocation ?? 'Unknown Location',
          latitude: position.latitude,
          longitude: position.longitude,
        );

    if (success) {
      final summary = ref.read(tripProvider).lastTripSummary;
      final message = summary?.message ?? 'Trip ended: ${TripLabels.title(trip)}';
      if (!context.mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: AppTheme.successColor),
      );
      return true;
    }

    if (context.mounted) _showError(context, ref.read(tripProvider).error);
    return false;
  }
}
