import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/models/trip_model.dart';
import '../../../core/services/location_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/time_format.dart';
import '../utils/trip_action_handler.dart';
import '../utils/trip_schedule.dart';

const _navy = Color(0xFF1E3A8A);
const _blue = Color(0xFF3B82F6);
const _green = Color(0xFF059669);
const _red = Color(0xFFDC2626);
const _amber = Color(0xFFD97706);

String _capitalised(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

Color _statusColor(Trip trip) {
  switch (trip.status) {
    case TripStatus.pending:
      return _blue;
    case TripStatus.inProgress:
      return _green;
    case TripStatus.completed:
      return const Color(0xFF2563EB);
    case TripStatus.cancelled:
      return _red;
    case TripStatus.delayed:
      return _amber;
  }
}

class TripsScreen extends ConsumerStatefulWidget {
  const TripsScreen({super.key});

  @override
  ConsumerState<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends ConsumerState<TripsScreen> {
  /// The trip whose start or end is in flight: its button spins, the others wait.
  String? _busyTripId;
  bool _pulling = false;
  bool _showNotStarted = false;
  bool _showAllPast = false;
  static const _pastPreview = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(tripProvider.notifier).loadDriverSchedule();
    });
  }

  Future<void> _refresh() async {
    setState(() => _pulling = true);
    try {
      await ref.read(tripProvider.notifier).loadDriverSchedule();
    } finally {
      if (mounted) setState(() => _pulling = false);
    }
  }

  // Pushed, so Back returns to this list where it was.
  void _openDetails(Trip trip) => context.push('/trips/details/${trip.id}');

  Future<void> _startTrip(Trip trip) async {
    if (_busyTripId != null) return;
    try {
      await TripActionHandler.startTrip(
        ref: ref,
        context: context,
        trip: trip,
        onConfirmed: () => setState(() => _busyTripId = trip.tripId),
      );
    } finally {
      if (mounted && _busyTripId != null) setState(() => _busyTripId = null);
    }
  }

  Future<void> _endTrip(Trip trip) async {
    if (_busyTripId != null) return;
    try {
      await TripActionHandler.endTrip(
        ref: ref,
        context: context,
        trip: trip,
        onConfirmed: () => setState(() => _busyTripId = trip.tripId),
      );
    } finally {
      if (mounted && _busyTripId != null) setState(() => _busyTripId = null);
    }
  }

  String _headline(TripSchedule schedule, DateTime now) {
    if (schedule.inProgress.isNotEmpty) return 'A trip is running';
    final next = schedule.upcoming.isEmpty ? null : schedule.upcoming.first;
    if (next == null) return 'Nothing coming up';
    return 'Next: ${TimeFormat.dayAndClock(next.scheduledStart, now: now)}';
  }

  @override
  Widget build(BuildContext context) {
    final tripState = ref.watch(tripProvider);

    ref.listen<AuthState>(authProvider, (previous, next) {
      if (previous != null && !next.isAuthenticated && previous.isAuthenticated) {
        ref.read(tripProvider.notifier).resetState();
      }
    });

    final now = DateTime.now();
    final schedule = TripSchedule.of(tripState.trips, now: now);

    Widget body;
    if (schedule.isEmpty && tripState.isLoading) {
      body = const Center(
        child: CircularProgressIndicator(
          valueColor: AlwaysStoppedAnimation<Color>(_blue),
        ),
      );
    } else if (schedule.isEmpty) {
      body = RefreshIndicator(
        onRefresh: _refresh,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: _EmptyState(
                  error: tripState.error,
                  onRetry: () =>
                      ref.read(tripProvider.notifier).loadDriverSchedule(),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      body = RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            20.w,
            16.h,
            20.w,
            AppTheme.bottomNavClearance + 32.h,
          ),
          children: _sections(schedule, tripState, now),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            expandedHeight: 150.h,
            pinned: true,
            elevation: 0,
            backgroundColor: _navy,
            automaticallyImplyLeading: false,
            centerTitle: false,
            title: Text(
              'My schedule',
              style: GoogleFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [_navy, _blue],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 52.h),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        _headline(schedule, now),
                        style: GoogleFonts.poppins(
                          fontSize: 14.sp,
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            actions: [
              IconButton(
                onPressed: tripState.isLoading
                    ? null
                    : () => ref.read(tripProvider.notifier).loadDriverSchedule(),
                icon: Icon(Icons.refresh, color: Colors.white, size: 24.w),
                tooltip: 'Refresh',
              ),
            ],
          ),
        ],
        body: Column(
          children: [
            // A reload keeps the list on screen; this thin bar says it's happening.
            if (tripState.isLoading && !_pulling && !schedule.isEmpty)
              const LinearProgressIndicator(
                minHeight: 2,
                color: _blue,
                backgroundColor: Colors.transparent,
              ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(TripSchedule schedule, TripState tripState, DateTime now) {
    final anyBusy = _busyTripId != null;

    Widget spaced(Widget card) =>
        Padding(padding: EdgeInsets.only(bottom: 16.h), child: card);

    return [
      if (tripState.error != null) ...[
        _ErrorBanner(
          message: TripLabels.friendlyError(tripState.error!),
          onClose: () => ref.read(tripProvider.notifier).clearError(),
        ),
        SizedBox(height: 16.h),
      ],
      if (schedule.inProgress.isNotEmpty) ...[
        const _SectionTitle(
          title: 'On the road',
          subtitle: 'End the trip once every student is off the bus.',
        ),
        for (final trip in schedule.inProgress)
          spaced(
            _ModernTripCard(
              key: ValueKey('live-${trip.tripId}'),
              trip: trip,
              now: now,
              busy: _busyTripId == trip.tripId,
              actionsEnabled: !anyBusy,
              onTap: () => _openDetails(trip),
              onOpenMap: () => context.go('/map'),
              onEnd: () => _endTrip(trip),
            ),
          ),
      ],
      if (schedule.upcoming.isNotEmpty) ...[
        const _SectionTitle(
          title: 'Upcoming',
          subtitle: 'Start a trip when you are ready to leave.',
        ),
        for (final day in TripSchedule.byDay(schedule.upcoming)) ...[
          _DayLabel(TimeFormat.dayLabel(day.day, now: now)),
          for (final trip in day.trips)
            spaced(
              _ModernTripCard(
                key: ValueKey('next-${trip.tripId}'),
                trip: trip,
                now: now,
                busy: _busyTripId == trip.tripId,
                actionsEnabled: !anyBusy,
                onTap: () => _openDetails(trip),
                // Only trips due within the next 12 hours get a Start button here;
                // later ones can still be started from their details page.
                onStart: TimeFormat.startsIn(trip.scheduledStart, now: now) == null
                    ? null
                    : () => _startTrip(trip),
              ),
            ),
        ],
      ],
      if (schedule.notStarted.isNotEmpty) ...[
        _SectionTitle(
          title: 'Not started',
          subtitle: 'Scheduled trips whose time has passed.',
          trailing: TextButton(
            onPressed: () => setState(() => _showNotStarted = !_showNotStarted),
            child: Text(
              _showNotStarted ? 'Hide' : 'Show ${schedule.notStarted.length}',
            ),
          ),
        ),
        if (_showNotStarted)
          for (final trip in schedule.notStarted)
            spaced(
              _CompactTripCard(
                trip: trip,
                now: now,
                statusLabel: 'Not started',
                statusColor: Colors.grey.shade600,
                onTap: () => _openDetails(trip),
              ),
            ),
      ],
      if (schedule.past.isNotEmpty) ...[
        const _SectionTitle(
          title: 'Past',
          subtitle: 'Completed and cancelled trips.',
        ),
        for (final trip in _showAllPast
            ? schedule.past
            : schedule.past.take(_pastPreview))
          spaced(
            _CompactTripCard(
              trip: trip,
              now: now,
              statusLabel: TripLabels.status(trip),
              statusColor: _statusColor(trip),
              onTap: () => _openDetails(trip),
            ),
          ),
        if (!_showAllPast && schedule.past.length > _pastPreview)
          Center(
            child: TextButton(
              onPressed: () => setState(() => _showAllPast = true),
              child: Text('Show all ${schedule.past.length} past trips'),
            ),
          ),
      ],
    ];
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onClose;

  const _ErrorBanner({required this.message, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.red.shade50,
      borderRadius: BorderRadius.circular(8.r),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12.w, 4.h, 4.w, 4.h),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: Colors.red.shade700, size: 20.w),
            SizedBox(width: 8.w),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 8.h),
                child: Text(
                  message,
                  style: GoogleFonts.poppins(
                    fontSize: 13.sp,
                    color: Colors.red.shade900,
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: onClose,
              tooltip: 'Dismiss',
              icon: Icon(Icons.close, size: 18.w, color: Colors.red.shade700),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _SectionTitle({
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12.h, top: 8.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.poppins(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w700,
                    color: _navy,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  subtitle,
                  style: GoogleFonts.poppins(
                    fontSize: 13.sp,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  final String text;

  const _DayLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h, top: 4.h, left: 2.w),
      child: Text(
        text.toUpperCase(),
        style: GoogleFonts.poppins(
          fontSize: 12.sp,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: Colors.grey[600],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusChip({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12.r),
      ),
      child: Text(
        label,
        style: GoogleFonts.poppins(
          fontSize: 12.sp,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

/// A trip that needs the driver: running now, or coming up.
class _ModernTripCard extends StatefulWidget {
  final Trip trip;
  final DateTime now;
  final VoidCallback? onTap;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;
  final VoidCallback? onOpenMap;

  /// This card's start or end is in flight.
  final bool busy;

  /// False while another card's action runs.
  final bool actionsEnabled;

  const _ModernTripCard({
    super.key,
    required this.trip,
    required this.now,
    this.onTap,
    this.onStart,
    this.onEnd,
    this.onOpenMap,
    this.busy = false,
    this.actionsEnabled = true,
  });

  @override
  State<_ModernTripCard> createState() => _ModernTripCardState();
}

class _ModernTripCardState extends State<_ModernTripCard> {
  String? _startName;
  String? _endName;
  bool _resolving = true;

  @override
  void initState() {
    super.initState();
    _resolvePlaces();
  }

  Future<String?> _placeFor(double? lat, double? lng, String? raw) async {
    if (lat != null && lng != null) {
      final name = await LocationService.getAddressFromCoordinates(lat, lng);
      if (name != null) return name;
    }
    return TripLabels.place(raw);
  }

  Future<void> _resolvePlaces() async {
    final trip = widget.trip;
    final results = await Future.wait([
      _placeFor(trip.startLatitude, trip.startLongitude, trip.startLocation),
      _placeFor(trip.endLatitude, trip.endLongitude, trip.endLocation),
    ]);
    if (!mounted) return;
    setState(() {
      _startName = results[0];
      _endName = results[1];
      _resolving = false;
    });
  }

  String _placeText(String? name, String fallback) =>
      name ?? (_resolving ? '…' : fallback);

  String _formatMinutes(int minutes) =>
      minutes >= 60 ? '${minutes ~/ 60}h ${minutes % 60}m' : '$minutes min';

  String _getDurationDisplay() {
    final actual = widget.trip.actualDuration;
    if (actual != null) return _formatMinutes(actual.inMinutes);
    final duration = widget.trip.duration;
    if (duration != null) return _formatMinutes(duration);
    return _formatMinutes(widget.trip.scheduledDuration.inMinutes);
  }

  String _getDistanceDisplay() {
    final trip = widget.trip;
    if (trip.distance != null) {
      if (trip.distance! >= 1.0) {
        return '${trip.distance!.toStringAsFixed(1)} km';
      }
      return '${(trip.distance! * 1000).toStringAsFixed(0)} m';
    }

    if (trip.startLatitude != null &&
        trip.startLongitude != null &&
        trip.endLatitude != null &&
        trip.endLongitude != null) {
      final distance = LocationService.calculateDistance(
        trip.startLatitude!,
        trip.startLongitude!,
        trip.endLatitude!,
        trip.endLongitude!,
      );
      final distanceKm = distance / 1000;
      if (distanceKm >= 1.0) {
        return '${distanceKm.toStringAsFixed(1)} km';
      }
      return '${distance.toStringAsFixed(0)} m';
    }

    return 'N/A';
  }

  /// "Pickup · started 06:32" for a running trip; "Drop-off · KDA 123X" for one to come
  /// (the day is already the heading above it).
  String _subtitle() {
    final trip = widget.trip;
    final type = TripLabels.type(trip.type);
    if (trip.isActive && trip.actualStart != null) {
      return '$type · started ${TimeFormat.clock(trip.actualStart!)}';
    }
    // Non-breaking spaces keep a plate like "KDA 123X" on one line.
    final vehicle = (trip.vehicleName?.trim() ?? '').replaceAll(' ', '\u00A0');
    return vehicle.isEmpty ? type : '$type · $vehicle';
  }

  ({String label, Color color}) _chip() {
    final trip = widget.trip;
    if (trip.isActive) {
      // The section is already called "On the road"; keep the chip short.
      return trip.status == TripStatus.delayed
          ? (label: 'Running late', color: _amber)
          : (label: 'Live', color: _green);
    }
    if (TripSchedule.canStart(trip)) {
      final due = TimeFormat.startsIn(trip.scheduledStart, now: widget.now);
      if (due == null) return (label: 'Scheduled', color: _blue);
      if (due.endsWith('late')) return (label: _capitalised(due), color: _amber);
      if (due == 'due now') return (label: 'Due now', color: _green);
      // "In 25 min": the section already says these are upcoming.
      return (label: 'In ${due.replaceFirst('starts in ', '')}', color: _blue);
    }
    return (label: TripLabels.status(trip), color: _statusColor(trip));
  }

  Widget _spinner() => SizedBox(
        width: 18.w,
        height: 18.w,
        child: const CircularProgressIndicator(
          strokeWidth: 2,
          color: Colors.white,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final chip = _chip();
    final enabled = widget.actionsEnabled && !widget.busy;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.r),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16.r),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          child: Padding(
            padding: EdgeInsets.all(20.w),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 40.w,
                      height: 40.w,
                      decoration: BoxDecoration(
                        color: chip.color.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10.r),
                      ),
                      child: Icon(
                        Icons.directions_bus,
                        color: chip.color,
                        size: 20.w,
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            TripLabels.title(trip),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.black,
                            ),
                          ),
                          SizedBox(height: 2.h),
                          Text(
                            _subtitle(),
                            style: GoogleFonts.poppins(
                              fontSize: 12.sp,
                              color: Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 8.w),
                    _StatusChip(label: chip.label, color: chip.color),
                  ],
                ),

                SizedBox(height: 20.h),

                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _placeText(_startName, 'Start point'),
                            style: GoogleFonts.poppins(
                              fontSize: 12.sp,
                              color: Colors.grey[600],
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            TimeFormat.clock(trip.scheduledStart),
                            style: GoogleFonts.poppins(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.black,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Container(height: 1.h, color: Colors.grey[300]),
                          SizedBox(height: 8.h),
                          Container(
                            width: 24.w,
                            height: 24.w,
                            decoration: const BoxDecoration(
                              color: _blue,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.directions_bus,
                              color: Colors.white,
                              size: 12.w,
                            ),
                          ),
                          SizedBox(height: 8.h),
                          Container(height: 1.h, color: Colors.grey[300]),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _placeText(_endName, 'End point'),
                            style: GoogleFonts.poppins(
                              fontSize: 12.sp,
                              color: Colors.grey[600],
                            ),
                            textAlign: TextAlign.right,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            TimeFormat.clock(trip.scheduledEnd),
                            style: GoogleFonts.poppins(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w600,
                              color: Colors.black,
                            ),
                            textAlign: TextAlign.right,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                if (trip.estimatedArrival != null) ...[
                  SizedBox(height: 16.h),
                  _buildETAInfo(),
                ],

                SizedBox(height: 16.h),

                Row(
                  children: [
                    _TripAttribute(
                      icon: Icons.schedule,
                      label: 'Duration',
                      value: _getDurationDisplay(),
                    ),
                    SizedBox(width: 16.w),
                    _TripAttribute(
                      icon: Icons.straighten,
                      label: 'Distance',
                      value: _getDistanceDisplay(),
                    ),
                  ],
                ),

                if (widget.onStart != null) ...[
                  SizedBox(height: 16.h),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: enabled ? widget.onStart : null,
                      icon: widget.busy
                          ? _spinner()
                          : Icon(Icons.play_arrow, size: 22.w),
                      label: Text(
                        widget.busy ? 'Starting…' : 'Start trip',
                        style: GoogleFonts.poppins(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: _green,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: _green.withValues(alpha: 0.5),
                        disabledForegroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(vertical: 14.h),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.r),
                        ),
                      ),
                    ),
                  ),
                ],

                if (widget.onEnd != null || widget.onOpenMap != null) ...[
                  SizedBox(height: 16.h),
                  Row(
                    children: [
                      if (widget.onOpenMap != null)
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: widget.onOpenMap,
                            icon: Icon(Icons.map_outlined, size: 20.w),
                            label: Text(
                              'Open map',
                              style: GoogleFonts.poppins(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _navy,
                              side: const BorderSide(color: _navy),
                              padding: EdgeInsets.symmetric(vertical: 12.h),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12.r),
                              ),
                            ),
                          ),
                        ),
                      if (widget.onOpenMap != null && widget.onEnd != null)
                        SizedBox(width: 12.w),
                      if (widget.onEnd != null)
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: enabled ? widget.onEnd : null,
                            icon: widget.busy
                                ? _spinner()
                                : Icon(Icons.stop, size: 20.w),
                            label: Text(
                              widget.busy ? 'Ending…' : 'End trip',
                              style: GoogleFonts.poppins(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: _red,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: _red.withValues(alpha: 0.5),
                              disabledForegroundColor: Colors.white,
                              padding: EdgeInsets.symmetric(vertical: 12.h),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12.r),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildETAInfo() {
    final late = widget.trip.isRunningLate;
    final color = late ? Colors.red : Colors.green;
    return Container(
      padding: EdgeInsets.all(12.w),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1),
      ),
      child: Row(
        children: [
          Icon(late ? Icons.warning : Icons.schedule, color: color, size: 16.w),
          SizedBox(width: 8.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ETA: ${widget.trip.formattedTimeToArrival}',
                  style: GoogleFonts.poppins(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (widget.trip.trafficConditions != 'Unknown') ...[
                  SizedBox(height: 2.h),
                  Text(
                    widget.trip.trafficConditions,
                    style: GoogleFonts.poppins(
                      fontSize: 10.sp,
                      color: Colors.grey[600],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (late)
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4.r),
              ),
              child: Text(
                'Running late',
                style: GoogleFonts.poppins(
                  fontSize: 10.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.red,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A trip that is over (or whose time has passed): one line, tap for details.
class _CompactTripCard extends StatelessWidget {
  final Trip trip;
  final DateTime now;
  final String statusLabel;
  final Color statusColor;
  final VoidCallback onTap;

  const _CompactTripCard({
    required this.trip,
    required this.now,
    required this.statusLabel,
    required this.statusColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final when = TimeFormat.dayAndClock(trip.scheduledStart, now: now);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12.r),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 12.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12.r),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.directions_bus_outlined, color: statusColor, size: 22.w),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      TripLabels.title(trip),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Colors.black87,
                      ),
                    ),
                    SizedBox(height: 2.h),
                    Text(
                      '${TripLabels.type(trip.type)} · $when',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12.sp,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              _StatusChip(label: statusLabel, color: statusColor),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripAttribute extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _TripAttribute({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 12.w, color: Colors.grey[600]),
            SizedBox(width: 4.w),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 10.sp,
                color: Colors.grey[600],
              ),
            ),
          ],
        ),
        SizedBox(height: 2.h),
        Text(
          value,
          style: GoogleFonts.poppins(
            fontSize: 12.sp,
            fontWeight: FontWeight.w600,
            color: Colors.black,
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final String? error;
  final VoidCallback onRetry;

  const _EmptyState({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final failed = error != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(24.w, 24.h, 24.w, AppTheme.bottomNavClearance),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80.w,
            height: 80.w,
            decoration: BoxDecoration(
              color: (failed ? _red : _blue).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              failed ? Icons.cloud_off_outlined : Icons.directions_bus_outlined,
              size: 40.w,
              color: failed ? _red : _blue,
            ),
          ),
          SizedBox(height: 24.h),
          Text(
            failed ? "Couldn't load your schedule" : 'No trips yet',
            style: GoogleFonts.poppins(
              fontSize: 20.sp,
              fontWeight: FontWeight.w600,
              color: Colors.black,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 8.h),
          Text(
            failed
                ? TripLabels.friendlyError(error!)
                : 'Trips the school assigns to you show up here. Pull down to refresh.',
            style: GoogleFonts.poppins(
              fontSize: 14.sp,
              color: Colors.grey[600],
            ),
            textAlign: TextAlign.center,
          ),
          if (failed) ...[
            SizedBox(height: 20.h),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    );
  }
}
