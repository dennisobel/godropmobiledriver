import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/models/trip_model.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/providers/trip_stops_provider.dart';
import '../../../core/utils/time_format.dart';
import '../../trips/utils/trip_action_handler.dart';
import '../../trips/utils/trip_schedule.dart';

/// The dashboard's lead card. Running a trip: where it is up to and the next stop, with the
/// map and check-in a tap away. Otherwise the next trip, with Start once it is close.
/// Otherwise a way to the schedule. (It used to say "Current Trip" or "No Active Trip" and
/// do nothing when tapped.)
class TripHeroCard extends ConsumerStatefulWidget {
  const TripHeroCard({super.key});

  /// A trip can be started from here this long before it is due; earlier than that the
  /// card offers its details instead, so a tap can't start tomorrow's run.
  static const startWindow = Duration(hours: 2);

  @override
  ConsumerState<TripHeroCard> createState() => _TripHeroCardState();
}

class _TripHeroCardState extends ConsumerState<TripHeroCard> {
  static const _blue = Color(0xFF0052CC);
  static const _green = Color(0xFF34D399);

  bool _starting = false;

  void _openDetails(Trip trip) => context.push('/trips/details/${trip.id}');

  Future<void> _start(Trip trip) async {
    try {
      await TripActionHandler.startTrip(
        ref: ref,
        context: context,
        trip: trip,
        onConfirmed: () => setState(() => _starting = true),
      );
    } finally {
      if (mounted && _starting) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tripState = ref.watch(tripProvider);
    final now = DateTime.now();
    final schedule = TripSchedule.of(tripState.trips, now: now);
    final current = tripState.currentTrip;
    final running = current != null && current.isActive
        ? current
        : (schedule.inProgress.isEmpty ? null : schedule.inProgress.first);

    final Widget content;
    VoidCallback? onTap;
    if (running != null) {
      content = _running(running);
      onTap = () => _openDetails(running);
    } else if (schedule.upcoming.isNotEmpty) {
      final next = schedule.upcoming.first;
      content = _next(next, now);
      onTap = () => _openDetails(next);
    } else if (tripState.trips.isEmpty && tripState.isLoading) {
      content = _loading();
    } else if (tripState.trips.isEmpty && tripState.error != null) {
      content = _failed(tripState.error!);
    } else {
      content = _nothing();
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: _blue.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: _blue,
        borderRadius: BorderRadius.circular(16.r),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: EdgeInsets.all(20.w), child: content),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- states

  Widget _running(Trip trip) {
    final stopsState = ref.watch(tripStopsProvider);
    final stops = stopsState.tripId == trip.tripId ? stopsState : null;
    final total = stops?.stops.length ?? 0;
    final done = stops?.completedCount ?? 0;
    final next = stops?.nextStop;

    String? stopTitle;
    String? stopDetail;
    if (stops != null && total > 0) {
      if (next != null) {
        stopTitle = 'Next stop: ${next.name}';
        stopDetail = '$done of $total stops done'
            '${next.etaSeconds != null ? ' · ${next.formattedEta} away' : ''}';
      } else {
        stopTitle = 'All $total stops done';
        stopDetail = 'End the trip once everyone is off the bus.';
      }
    }

    final toCheck = next?.uncheckedStudentCount ?? 0;
    final checkLabel = next == null
        ? null
        : toCheck == 0
            ? (next.isPickupPhase ? 'Check-ins' : 'Check-outs')
            : (next.isPickupPhase ? 'Check in ($toCheck)' : 'Check out ($toCheck)');
    final vehicle = trip.vehicleName?.trim() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _pill('ON THE ROAD', dot: _green),
            SizedBox(width: 8.w),
            // Gives way (ellipsis) before the pill does, at any text size.
            Expanded(
              child: Text(
                trip.actualStart == null
                    ? ''
                    : 'Started ${TimeFormat.clock(trip.actualStart!)}',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _small(alpha: 0.8),
              ),
            ),
          ],
        ),
        SizedBox(height: 12.h),
        Text(TripLabels.title(trip), style: _title(), maxLines: 2),
        SizedBox(height: 2.h),
        Text(
          [TripLabels.type(trip.type), if (vehicle.isNotEmpty) vehicle].join(' · '),
          style: _body(alpha: 0.85),
        ),
        if (stopTitle != null) ...[
          SizedBox(height: 14.h),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(12.w),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10.r),
            ),
            child: Row(
              children: [
                Icon(
                  next == null ? Icons.flag_outlined : Icons.place_outlined,
                  color: Colors.white,
                  size: 22.w,
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stopTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _body(weight: FontWeight.w600),
                      ),
                      if (stopDetail != null)
                        Text(
                          stopDetail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _small(alpha: 0.8),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: 16.h),
        Row(
          children: [
            Expanded(
              child: _solidButton(
                icon: Icons.map_outlined,
                label: 'Open map',
                onPressed: () => context.go('/map'),
              ),
            ),
            if (checkLabel != null) ...[
              SizedBox(width: 12.w),
              Expanded(
                child: _outlineButton(
                  icon: Icons.face_outlined,
                  label: checkLabel,
                  onPressed: () =>
                      context.push('/stop-check-in?sequence=${next!.sequence}'),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _next(Trip trip, DateTime now) {
    final due = TimeFormat.startsIn(trip.scheduledStart, now: now);
    final startable =
        trip.scheduledStart.difference(now) <= TripHeroCard.startWindow;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _pill('NEXT TRIP'),
            SizedBox(width: 8.w),
            Expanded(
              child: Text(
                due == null ? '' : due[0].toUpperCase() + due.substring(1),
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _small(weight: FontWeight.w600),
              ),
            ),
          ],
        ),
        SizedBox(height: 12.h),
        Text(TripLabels.title(trip), style: _title(), maxLines: 2),
        SizedBox(height: 2.h),
        Text(
          '${TripLabels.type(trip.type)} · '
          '${TimeFormat.dayAndClock(trip.scheduledStart, now: now)}',
          style: _body(alpha: 0.85),
        ),
        SizedBox(height: 16.h),
        Row(
          children: [
            if (startable) ...[
              Expanded(
                child: _solidButton(
                  icon: Icons.play_arrow,
                  label: _starting ? 'Starting…' : 'Start trip',
                  busy: _starting,
                  onPressed: _starting ? null : () => _start(trip),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: _outlineButton(
                  icon: Icons.info_outline,
                  label: 'Details',
                  onPressed: () => _openDetails(trip),
                ),
              ),
            ] else
              Expanded(
                child: _outlineButton(
                  icon: Icons.calendar_month_outlined,
                  label: 'View schedule',
                  onPressed: () => context.go('/trips'),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _nothing() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('No trips coming up', style: _title()),
        SizedBox(height: 4.h),
        Text(
          'Trips the school assigns to you show up here.',
          style: _body(alpha: 0.85),
        ),
        SizedBox(height: 16.h),
        _outlineButton(
          icon: Icons.calendar_month_outlined,
          label: 'View schedule',
          onPressed: () => context.go('/trips'),
        ),
      ],
    );
  }

  Widget _loading() {
    return Row(
      children: [
        SizedBox(
          width: 22.w,
          height: 22.w,
          child: const CircularProgressIndicator(
            strokeWidth: 2.5,
            color: Colors.white,
          ),
        ),
        SizedBox(width: 14.w),
        Text('Loading your trips…', style: _body()),
      ],
    );
  }

  Widget _failed(String error) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text("Couldn't load your trips", style: _title()),
        SizedBox(height: 4.h),
        Text(TripLabels.friendlyError(error), style: _body(alpha: 0.85)),
        SizedBox(height: 16.h),
        _outlineButton(
          icon: Icons.refresh,
          label: 'Try again',
          onPressed: () => ref.read(tripProvider.notifier).loadActiveTrips(),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- pieces

  TextStyle _title() => GoogleFonts.poppins(
        fontSize: 20.sp,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      );

  TextStyle _body({double alpha = 1, FontWeight weight = FontWeight.w400}) =>
      GoogleFonts.poppins(
        fontSize: 14.sp,
        fontWeight: weight,
        color: Colors.white.withValues(alpha: alpha),
      );

  TextStyle _small({double alpha = 1, FontWeight weight = FontWeight.w400}) =>
      GoogleFonts.poppins(
        fontSize: 12.sp,
        fontWeight: weight,
        color: Colors.white.withValues(alpha: alpha),
      );

  Widget _pill(String text, {Color? dot}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            SizedBox(width: 6.w),
          ],
          Text(
            text,
            style: GoogleFonts.poppins(
              fontSize: 11.sp,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.8,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _solidButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    bool busy = false,
  }) {
    return FilledButton.icon(
      onPressed: onPressed,
      icon: busy
          ? SizedBox(
              width: 18.w,
              height: 18.w,
              child: const CircularProgressIndicator(strokeWidth: 2, color: _blue),
            )
          : Icon(icon, size: 20.w),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(fontSize: 14.sp, fontWeight: FontWeight.w600),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: _blue,
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.7),
        disabledForegroundColor: _blue,
        padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 12.w),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.r)),
      ),
    );
  }

  Widget _outlineButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20.w),
      label: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.poppins(fontSize: 14.sp, fontWeight: FontWeight.w600),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.7)),
        padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 12.w),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.r)),
      ),
    );
  }
}
