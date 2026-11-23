import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/trip_stop_model.dart';
import '../../../core/providers/trip_stops_provider.dart';

/// Ride-hailing style "next stop" card for the driver's live trip.
///
/// Shows where the driver is heading (from the backend stop snapshot, in the
/// route's configured order), lets them launch Google Maps turn-by-turn,
/// confirm arrival, check students in, and advance to the next stop.
class NextStopCard extends ConsumerWidget {
  const NextStopCard({
    super.key,
    this.driverLatitude,
    this.driverLongitude,
  });

  final double? driverLatitude;
  final double? driverLongitude;

  static const _navy = Color(0xFF1E3A8A);
  static const _green = Color(0xFF059669);
  static const _amber = Color(0xFFD97706);
  static const _red = Color(0xFFDC2626);

  double? _distanceMeters(TripStop stop) {
    if (stop.distanceM != null) return stop.distanceM;
    if (driverLatitude == null ||
        driverLongitude == null ||
        stop.latitude == null ||
        stop.longitude == null) {
      return null;
    }
    const r = 6371000.0;
    final p1 = driverLatitude! * math.pi / 180;
    final p2 = stop.latitude! * math.pi / 180;
    final dp = (stop.latitude! - driverLatitude!) * math.pi / 180;
    final dl = (stop.longitude! - driverLongitude!) * math.pi / 180;
    final a = math.sin(dp / 2) * math.sin(dp / 2) +
        math.cos(p1) * math.cos(p2) * math.sin(dl / 2) * math.sin(dl / 2);
    return 2 * r * math.asin(math.min(1, math.sqrt(a)));
  }

  String _formatDistance(double? m) {
    if (m == null) return '--';
    if (m < 1000) return '${m.round()} m';
    return '${(m / 1000).toStringAsFixed(1)} km';
  }

  String _formatEta(double? m) {
    if (m == null) return '--';
    final minutes = (m / (25000 / 60)).ceil(); // ~25 km/h urban average
    if (minutes < 1) return 'now';
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }

  Future<void> _launchNavigation(BuildContext context, TripStop stop) async {
    if (stop.latitude == null || stop.longitude == null) return;
    // Google Maps turn-by-turn (driving); falls back to browser when the app
    // is not installed.
    final uri = Uri.parse(
      'google.navigation:q=${stop.latitude},${stop.longitude}&mode=d',
    );
    final web = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${stop.latitude},${stop.longitude}&travelmode=driving',
    );
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(web, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open navigation')),
        );
      }
    }
  }

  Future<void> _confirmSkip(
    BuildContext context,
    WidgetRef ref,
    TripStop stop,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Skip this stop?'),
        content: Text(
          stop.students.isEmpty
              ? 'Mark "${stop.name}" as skipped and continue to the next stop?'
              : '${stop.students.length} student(s) are assigned to '
                  '"${stop.name}". Skip anyway?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Skip stop',
                style: TextStyle(color: NextStopCard._red)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(tripStopsProvider.notifier).markSkipped(stop.sequence);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stopsState = ref.watch(tripStopsProvider);

    if (stopsState.tripId == null) return const SizedBox.shrink();

    final next = stopsState.nextStop;
    if (next == null) {
      if (stopsState.stops.isEmpty) return const SizedBox.shrink();
      return _card(
        child: Row(
          children: [
            Icon(Icons.flag_circle, color: _green, size: 32.w),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                'All ${stopsState.stops.length} stops completed — you can end the trip.',
                style: GoogleFonts.poppins(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final distance = _distanceMeters(next);
    final arrived = next.isArrived;
    final total = stopsState.stops.length;
    final toBoard = next.uncheckedStudentCount;

    return _card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: NEXT STOP x/y + distance & ETA
          Row(
            children: [
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.h),
                decoration: BoxDecoration(
                  color: (arrived ? _green : _navy).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6.r),
                ),
                child: Text(
                  arrived
                      ? 'AT STOP ${next.sequence} OF $total'
                      : 'NEXT STOP ${next.sequence} OF $total',
                  style: GoogleFonts.poppins(
                    fontSize: 10.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: arrived ? _green : _navy,
                  ),
                ),
              ),
              const Spacer(),
              if (!arrived) ...[
                Icon(Icons.near_me, size: 14.w, color: Colors.grey[600]),
                SizedBox(width: 3.w),
                Text(
                  '${_formatDistance(distance)} · ${_formatEta(distance)}',
                  style: GoogleFonts.poppins(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 8.h),

          // Stop name + address
          Text(
            next.name,
            style: GoogleFonts.poppins(
              fontSize: 16.sp,
              fontWeight: FontWeight.w700,
              color: Colors.black,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if ((next.address ?? '').isNotEmpty)
            Text(
              next.address!,
              style: GoogleFonts.poppins(
                fontSize: 12.sp,
                color: Colors.grey[600],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),

          // Students at this stop
          if (next.students.isNotEmpty) ...[
            SizedBox(height: 6.h),
            Row(
              children: [
                Icon(Icons.groups, size: 16.w, color: _amber),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    toBoard == 0
                        ? 'All ${next.students.length} student(s) checked'
                        : '$toBoard of ${next.students.length} student(s) to check '
                            '· ${next.students.where((s) => !s.checked).map((s) => s.name).take(3).join(', ')}'
                            '${toBoard > 3 ? '…' : ''}',
                    style: GoogleFonts.poppins(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w500,
                      color: Colors.grey[800],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
          SizedBox(height: 10.h),

          // Actions
          if (!arrived)
            Row(
              children: [
                Expanded(
                  child: _actionButton(
                    label: 'Navigate',
                    icon: Icons.navigation,
                    color: _green,
                    onTap: () => _launchNavigation(context, next),
                  ),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: _actionButton(
                    label: 'Arrived',
                    icon: Icons.where_to_vote,
                    color: _navy,
                    onTap: () async {
                      await ref
                          .read(tripStopsProvider.notifier)
                          .markArrived(next.sequence);
                    },
                  ),
                ),
                SizedBox(width: 6.w),
                _iconButton(
                  icon: Icons.redo,
                  tooltip: 'Skip stop',
                  onTap: () => _confirmSkip(context, ref, next),
                ),
              ],
            )
          else
            Row(
              children: [
                if (next.students.isNotEmpty) ...[
                  Expanded(
                    child: _actionButton(
                      label: toBoard == 0
                          ? (next.isPickupPhase ? 'Check-ins done' : 'Check-outs done')
                          : (next.isPickupPhase
                              ? 'Check in ($toBoard)'
                              : 'Check out ($toBoard)'),
                      icon: Icons.face,
                      color: toBoard > 0 ? _amber : Colors.grey,
                      // Face scanning first, with this stop's roster as the
                      // manual fallback (QR/PIN stay reachable from there).
                      onTap: () => context.push(
                        '/stop-check-in?sequence=${next.sequence}',
                      ),
                    ),
                  ),
                  SizedBox(width: 10.w),
                ],
                Expanded(
                  child: _actionButton(
                    label: next.sequence == total ? 'Done — last stop' : 'Depart',
                    icon: Icons.arrow_forward,
                    color: _green,
                    onTap: () async {
                      await ref
                          .read(tripStopsProvider.notifier)
                          .markDeparted(next.sequence);
                    },
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _actionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(10.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(10.r),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 10.h),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 16.w),
              SizedBox(width: 6.w),
              Flexible(
                child: Text(
                  label,
                  style: GoogleFonts.poppins(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(10.r),
        child: InkWell(
          borderRadius: BorderRadius.circular(10.r),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(10.w),
            child: Icon(icon, size: 16.w, color: Colors.grey[700]),
          ),
        ),
      ),
    );
  }
}
