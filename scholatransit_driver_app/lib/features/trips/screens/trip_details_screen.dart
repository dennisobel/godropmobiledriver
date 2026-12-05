import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/models/trip_model.dart';
import '../../../core/models/student_model.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_format.dart';
import '../utils/trip_action_handler.dart';
import '../utils/trip_schedule.dart';

class TripDetailsScreen extends ConsumerStatefulWidget {
  final int tripId;

  const TripDetailsScreen({super.key, required this.tripId});

  @override
  ConsumerState<TripDetailsScreen> createState() => _TripDetailsScreenState();
}

class _TripDetailsScreenState extends ConsumerState<TripDetailsScreen> {
  Future<String>? _startPlace;
  Future<String>? _endPlace;
  String? _placesKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tripProvider.notifier).loadTripDetails(widget.tripId);
    });
  }

  /// The trip this page is about. The details call fills [TripState.selectedTrip], which
  /// keeps the previously opened trip until it answers (or for good when it fails), so it
  /// counts only when it is this trip. The schedule's copy shows straight away, and wins
  /// when it is newer (it is reloaded after a start or end; selectedTrip is not).
  Trip? _tripFor(TripState state) {
    Trip? listed;
    for (final t in state.trips) {
      if (t.id == widget.tripId) {
        listed = t;
        break;
      }
    }
    final selected = state.selectedTrip;
    final selectedIsThis = selected != null &&
        (selected.id == widget.tripId ||
            (listed != null && selected.tripId == listed.tripId));
    if (!selectedIsThis) return listed;
    if (listed != null && listed.updatedAt.isAfter(selected.updatedAt)) {
      return listed;
    }
    return selected;
  }

  static Future<String> _placeName(
    double? lat,
    double? lng,
    String? raw,
    String fallback,
  ) async {
    if (lat != null && lng != null) {
      final name = await LocationService.getAddressFromCoordinates(lat, lng);
      if (name != null) return name;
    }
    return TripLabels.place(raw) ?? fallback;
  }

  /// Looks the start and end places up once per trip, not on every rebuild.
  void _resolvePlaces(Trip trip) {
    final key = '${trip.tripId}|${trip.startLatitude},${trip.startLongitude}'
        '|${trip.endLatitude},${trip.endLongitude}';
    if (key == _placesKey) return;
    _placesKey = key;
    _startPlace = _placeName(
      trip.startLatitude,
      trip.startLongitude,
      trip.startLocation,
      'Start point',
    );
    _endPlace = _placeName(
      trip.endLatitude,
      trip.endLongitude,
      trip.endLocation,
      'End point',
    );
  }

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/trips');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tripState = ref.watch(tripProvider);
    final trip = _tripFor(tripState);

    if (trip == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Trip details'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: _close,
          ),
        ),
        body: tripState.isLoading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: Padding(
                  padding: EdgeInsets.all(24.w),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.cloud_off_outlined,
                          size: 48.w, color: Colors.grey[500]),
                      SizedBox(height: 16.h),
                      Text(
                        "Couldn't load this trip",
                        style: GoogleFonts.poppins(
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        TripLabels.friendlyError(
                          tripState.error ?? 'It may have been removed from your schedule.',
                        ),
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 14.sp,
                          color: Colors.grey[600],
                        ),
                      ),
                      SizedBox(height: 20.h),
                      FilledButton.icon(
                        onPressed: () async {
                          final notifier = ref.read(tripProvider.notifier);
                          await notifier.loadDriverSchedule();
                          if (!mounted) return;
                          await notifier.loadTripDetails(widget.tripId);
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              ),
      );
    }

    _resolvePlaces(trip);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: Icon(Icons.close, color: Colors.grey[700], size: 24.w),
          tooltip: 'Close',
          onPressed: _close,
        ),
        // Was "<start> to <end>", which printed the API's WKT points
        // ("SRID=4326;POINT (36.8 -1.28) to ...").
        title: Text(
          TripLabels.title(trip),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontSize: 18.sp,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF1E3A8A),
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.refresh, color: Colors.grey[600], size: 24.w),
            tooltip: 'Refresh',
            onPressed: () {
              ref.read(tripProvider.notifier).loadTripDetails(widget.tripId);
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20.w,
          10.h,
          20.w,
          AppTheme.bottomNavClearance + 10.h,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Trip Date Header
            _buildTripDateHeader(trip),
            SizedBox(height: 24.h),

            // Trip Route Card
            _buildRouteCard(trip),
            SizedBox(height: 24.h),

            // Trip Information Card
            _buildInfoCard(trip),
            SizedBox(height: 24.h),

            // Students List Card
            _buildStudentsCard(),
            SizedBox(height: 24.h),

            // Trip Actions Card
            _buildActionsCard(trip),
            SizedBox(height: 20.h),
          ],
        ),
      ),
    );
  }

  Widget _buildTripDateHeader(Trip trip) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 16.h),
      decoration: BoxDecoration(
        color: const Color(0xFF1E3A8A),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Row(
        children: [
          Icon(Icons.directions_bus, color: Colors.white, size: 24.w),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _formatDate(trip.scheduledStart),
                  style: GoogleFonts.poppins(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  'Trip ID: ${trip.tripId}',
                  style: GoogleFonts.poppins(
                    fontSize: 14.sp,
                    color: Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(16.r),
            ),
            child: Text(
              TripLabels.status(trip),
              style: GoogleFonts.poppins(
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard(Trip trip) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Trip Information Header
          Row(
            children: [
              Container(
                width: 4.w,
                height: 24.h,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E3A8A),
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
              SizedBox(width: 12.w),
              Text(
                'Trip Information',
                style: GoogleFonts.poppins(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
            ],
          ),
          SizedBox(height: 24.h),

          // Trip Details Grid
          Row(
            children: [
              Expanded(
                child: _buildInfoItem(
                  icon: Icons.directions_bus,
                  label: 'Vehicle',
                  value: trip.vehicleName ?? 'Unknown',
                  color: const Color(0xFF1E3A8A),
                ),
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: _buildInfoItem(
                  icon: Icons.person,
                  label: 'Driver',
                  value: trip.driverName ?? 'Unknown',
                  color: const Color(0xFF059669),
                ),
              ),
            ],
          ),

          SizedBox(height: 16.h),

          Row(
            children: [
              Expanded(
                child: _buildInfoItem(
                  icon: Icons.schedule,
                  label: 'Duration',
                  value: trip.duration != null
                      ? _formatDuration(trip.duration!)
                      : 'N/A',
                  color: const Color(0xFFDC2626),
                ),
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: _buildInfoItem(
                  icon: Icons.straighten,
                  label: 'Distance',
                  value: trip.distance != null
                      ? '${trip.distance!.toStringAsFixed(1)} km'
                      : 'N/A',
                  color: const Color(0xFF7C3AED),
                ),
              ),
            ],
          ),

          SizedBox(height: 16.h),

          // Trip Type
          Container(
            padding: EdgeInsets.all(16.w),
            decoration: BoxDecoration(
              color: Colors.grey[50],
              borderRadius: BorderRadius.circular(12.r),
              border: Border.all(color: Colors.grey[200]!),
            ),
            child: Row(
              children: [
                Icon(Icons.category, color: Colors.grey[600], size: 20.w),
                SizedBox(width: 12.w),
                Text(
                  'Trip Type:',
                  style: GoogleFonts.poppins(
                    fontSize: 14.sp,
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(width: 8.w),
                Text(
                  TripLabels.type(trip.type),
                  style: GoogleFonts.poppins(
                    fontSize: 14.sp,
                    color: Colors.black,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRouteCard(Trip trip) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Route Header
          Row(
            children: [
              Container(
                width: 4.w,
                height: 24.h,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E3A8A),
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
              SizedBox(width: 12.w),
              Text(
                'Route Details',
                style: GoogleFonts.poppins(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
            ],
          ),
          SizedBox(height: 24.h),

          // Departure Information
          _buildLocationSection(
            icon: Icons.directions_bus,
            time: _formatTime(trip.scheduledStart),
            place: _startPlace,
            label: 'Departure',
            color: const Color(0xFF1E3A8A),
          ),

          SizedBox(height: 20.h),

          // Route Line with Details
          _buildRouteLine(trip),

          SizedBox(height: 20.h),

          // Arrival Information
          _buildLocationSection(
            icon: Icons.bus_alert,
            time: _formatTime(trip.scheduledEnd),
            place: _endPlace,
            label: 'Arrival',
            color: const Color(0xFF059669),
          ),

          if (trip.notes != null && trip.notes!.isNotEmpty) ...[
            SizedBox(height: 24.h),
            Container(
              padding: EdgeInsets.all(16.w),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(12.r),
                border: Border.all(color: Colors.grey[200]!),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Notes',
                    style: GoogleFonts.poppins(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700],
                    ),
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    trip.notes!,
                    style: GoogleFonts.poppins(
                      fontSize: 14.sp,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStudentsCard() {
    final tripState = ref.watch(tripProvider);
    final students = tripState.students;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Students Header
          Row(
            children: [
              Container(
                width: 4.w,
                height: 24.h,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E3A8A),
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
              SizedBox(width: 12.w),
              Text(
                'Students (${students.length})',
                style: GoogleFonts.poppins(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => context.go('/students'),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E3A8A).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Text(
                    'View All',
                    style: GoogleFonts.poppins(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1E3A8A),
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 20.h),

          if (students.isEmpty)
            Center(
              child: Column(
                children: [
                  Container(
                    width: 60.w,
                    height: 60.w,
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.school_outlined,
                      size: 30.w,
                      color: Colors.grey[400],
                    ),
                  ),
                  SizedBox(height: 12.h),
                  Text(
                    'No students assigned',
                    style: GoogleFonts.poppins(
                      fontSize: 16.sp,
                      color: Colors.grey[600],
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            )
          else
            ...students
                .take(3)
                .map(
                  (student) => Padding(
                    padding: EdgeInsets.only(bottom: 12.h),
                    child: _buildStudentRow(student),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _buildActionsCard(Trip trip) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(20.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Actions Header
          Row(
            children: [
              Container(
                width: 4.w,
                height: 24.h,
                decoration: BoxDecoration(
                  color: const Color(0xFF1E3A8A),
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
              SizedBox(width: 12.w),
              Text(
                'Trip Actions',
                style: GoogleFonts.poppins(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.black,
                ),
              ),
            ],
          ),
          SizedBox(height: 20.h),

          // Action Buttons
          if (trip.status == TripStatus.pending)
            _buildActionButton(
              icon: Icons.play_arrow,
              label: 'Start Trip',
              description: 'Begin the scheduled trip',
              color: const Color(0xFF059669),
              onTap: () => _startTrip(trip),
            ),

          if (trip.isActive) ...[
            _buildActionButton(
              icon: Icons.map,
              label: 'Track Location',
              description: 'View real-time location tracking',
              color: const Color(0xFF1E3A8A),
              onTap: () => context.go('/map'),
            ),
            SizedBox(height: 12.h),
            _buildActionButton(
              icon: Icons.route,
              label: 'View Route Map',
              description: 'See parent locations and route to school',
              color: const Color(0xFF059669),
              onTap: () => context.go('/trips/route-map/${trip.id}'),
            ),
            SizedBox(height: 12.h),
            _buildActionButton(
              icon: Icons.stop,
              label: 'End Trip',
              description: 'Complete the current trip',
              color: const Color(0xFFDC2626),
              onTap: () => _endTrip(trip),
            ),
          ],
          if (trip.status == TripStatus.pending) ...[
            _buildActionButton(
              icon: Icons.route,
              label: 'View Route Map',
              description: 'See parent locations and route to school',
              color: const Color(0xFF059669),
              onTap: () => context.go('/trips/route-map/${trip.id}'),
            ),
          ],

          if (trip.status == TripStatus.completed)
            _buildActionButton(
              icon: Icons.check_circle,
              label: 'Trip Completed',
              description: 'This trip has been completed successfully',
              color: const Color(0xFF059669),
              onTap: null,
            ),

          if (trip.status == TripStatus.cancelled)
            _buildActionButton(
              icon: Icons.cancel,
              label: 'Trip Cancelled',
              description: 'This trip has been cancelled',
              color: const Color(0xFFDC2626),
              onTap: null,
            ),
        ],
      ),
    );
  }

  String _studentListInitial(Student student) {
    for (final part in [student.firstName, student.lastName]) {
      final t = part.trim();
      if (t.isNotEmpty) return t[0].toUpperCase();
    }
    return '?';
  }

  Widget _buildStudentRow(Student student) {
    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: Colors.grey[200]!),
      ),
      child: Row(
        children: [
          Container(
            width: 40.w,
            height: 40.w,
            decoration: BoxDecoration(
              color: _getStudentStatusColor(student.status).withValues(alpha: 0.1),
              shape: BoxShape.circle,
              border: Border.all(
                color: _getStudentStatusColor(student.status).withValues(alpha: 0.3),
                width: 2,
              ),
            ),
            child: Center(
              child: Text(
                _studentListInitial(student),
                style: GoogleFonts.poppins(
                  color: _getStudentStatusColor(student.status),
                  fontWeight: FontWeight.bold,
                  fontSize: 16.sp,
                ),
              ),
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${student.firstName} ${student.lastName}',
                  style: GoogleFonts.poppins(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w600,
                    color: Colors.black,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  'ID: ${student.studentId}',
                  style: GoogleFonts.poppins(
                    fontSize: 12.sp,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 6.h),
            decoration: BoxDecoration(
              color: _getStudentStatusColor(student.status).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16.r),
              border: Border.all(
                color: _getStudentStatusColor(student.status).withValues(alpha: 0.3),
              ),
            ),
            child: Text(
              _getStudentStatusText(student.status),
              style: GoogleFonts.poppins(
                color: _getStudentStatusColor(student.status),
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDuration(int minutes) {
    final hours = minutes ~/ 60;
    final mins = minutes % 60;
    if (hours > 0) {
      return '${hours}h ${mins}m';
    }
    return '${mins}m';
  }

  Color _getStudentStatusColor(StudentStatus status) {
    switch (status) {
      case StudentStatus.waiting:
        return AppTheme.warningColor;
      case StudentStatus.onBus:
        return AppTheme.primaryColor;
      case StudentStatus.pickedUp:
        return AppTheme.successColor;
      case StudentStatus.droppedOff:
        return AppTheme.infoColor;
      case StudentStatus.absent:
        return AppTheme.errorColor;
    }
  }

  String _getStudentStatusText(StudentStatus status) {
    switch (status) {
      case StudentStatus.waiting:
        return 'Waiting';
      case StudentStatus.onBus:
        return 'On Bus';
      case StudentStatus.pickedUp:
        return 'Picked Up';
      case StudentStatus.droppedOff:
        return 'Dropped Off';
      case StudentStatus.absent:
        return 'Absent';
    }
  }

  Widget _buildLocationSection({
    required IconData icon,
    required String time,
    required Future<String>? place,
    required String label,
    required Color color,
  }) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20.w),
        SizedBox(width: 12.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FutureBuilder<String>(
                future: place,
                builder: (context, snapshot) => Text(
                  '$time · ${snapshot.data ?? '…'}',
                  style: GoogleFonts.poppins(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 12.sp,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRouteLine(Trip trip) {
    return Row(
      children: [
        SizedBox(width: 10.w),
        Container(
          width: 2.w,
          height: 40.h,
          decoration: BoxDecoration(
            color: Colors.grey[300],
            borderRadius: BorderRadius.circular(1.r),
          ),
        ),
        SizedBox(width: 20.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_formatDuration(trip.duration ?? trip.scheduledDuration.inMinutes)} trip',
                style: GoogleFonts.poppins(
                  fontSize: 12.sp,
                  color: Colors.grey[600],
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                trip.routeName ?? 'Unknown Route',
                style: GoogleFonts.poppins(
                  fontSize: 12.sp,
                  color: Colors.grey[600],
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                'Vehicle: ${trip.vehicleName ?? 'Unknown'}',
                style: GoogleFonts.poppins(
                  fontSize: 12.sp,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoItem({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 16.w),
              SizedBox(width: 8.w),
              Text(
                label,
                style: GoogleFonts.poppins(
                  fontSize: 12.sp,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          SizedBox(height: 8.h),
          Text(
            value,
            style: GoogleFonts.poppins(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: Colors.black,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required String description,
    required Color color,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(16.w),
        decoration: BoxDecoration(
          color: onTap != null ? color.withValues(alpha: 0.1) : Colors.grey[100],
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: onTap != null ? color.withValues(alpha: 0.3) : Colors.grey[300]!,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: EdgeInsets.all(8.w),
              decoration: BoxDecoration(
                color: onTap != null ? color : Colors.grey[400],
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: Icon(icon, color: Colors.white, size: 20.w),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.poppins(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w600,
                      color: onTap != null ? color : Colors.grey[600],
                    ),
                  ),
                  SizedBox(height: 2.h),
                  Text(
                    description,
                    style: GoogleFonts.poppins(
                      fontSize: 12.sp,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ),
            ),
            if (onTap != null)
              Icon(Icons.arrow_forward_ios, color: color, size: 16.w),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime dateTime) {
    final date = TimeFormat.date(dateTime);
    final label = TimeFormat.dayLabel(dateTime);
    return label == date ? date : '$label, $date';
  }

  String _formatTime(DateTime dateTime) => TimeFormat.clock(dateTime);

  Future<void> _startTrip(Trip trip) async {
    if (!mounted) return;
    final started =
        await TripActionHandler.startTrip(ref: ref, context: context, trip: trip);
    if (started && mounted) {
      await ref.read(tripProvider.notifier).loadTripDetails(widget.tripId);
    }
  }

  Future<void> _endTrip(Trip trip) async {
    if (!mounted) return;
    final ended =
        await TripActionHandler.endTrip(ref: ref, context: context, trip: trip);
    if (ended && mounted) {
      await ref.read(tripProvider.notifier).loadTripDetails(widget.tripId);
    }
  }
}
