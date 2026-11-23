import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/models/student_model.dart';
import '../../../core/providers/trip_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/student_card.dart';

class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Load students for current trip if available
      final currentTrip = ref.read(tripProvider).currentTrip;
      if (currentTrip != null) {
        ref.read(tripProvider.notifier).loadTripStudents(currentTrip.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tripState = ref.watch(tripProvider);

    final studentCount = tripState.students.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            expandedHeight: 150.h,
            pinned: true,
            elevation: 0,
            backgroundColor: const Color(0xFF1E3A8A),
            automaticallyImplyLeading: false,
            centerTitle: false,
            title: Text(
              'Students',
              style: GoogleFonts.poppins(
                fontSize: 18.sp,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.parallax,
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [const Color(0xFF1E3A8A), const Color(0xFF3B82F6)],
                  ),
                ),
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 52.h),
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        tripState.currentTrip == null
                            ? 'No active trip'
                            : '$studentCount student${studentCount == 1 ? '' : 's'} on this trip',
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
              PopupMenuButton<String>(
                icon: const Icon(Icons.qr_code_scanner, color: Colors.white),
                onSelected: (value) {
                  if (value == 'hub') {
                    context.go('/students/check-in');
                  } else if (value == 'camera') {
                    context.go('/students/qr-scanner');
                  } else if (value == 'manual') {
                    context.go('/students/simple-qr-scanner');
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'hub',
                    child: Row(
                      children: [
                        Icon(Icons.fact_check_outlined),
                        SizedBox(width: 8),
                        Text('Check-in (QR & PIN)'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'camera',
                    child: Row(
                      children: [
                        Icon(Icons.camera_alt),
                        SizedBox(width: 8),
                        Text('Camera Scanner'),
                      ],
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'manual',
                    child: Row(
                      children: [
                        Icon(Icons.keyboard),
                        SizedBox(width: 8),
                        Text('Manual Entry'),
                      ],
                    ),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: Colors.white),
                onPressed: () {
                  final currentTrip = tripState.currentTrip;
                  if (currentTrip != null) {
                    ref
                        .read(tripProvider.notifier)
                        .loadTripStudents(currentTrip.id, force: true);
                  }
                },
              ),
            ],
          ),
        ],
        body: tripState.currentTrip == null
            ? _NoActiveTripState()
            : tripState.isLoading
            ? const Center(child: CircularProgressIndicator())
            : tripState.error != null
            ? _ErrorState(error: tripState.error!)
            : tripState.students.isEmpty
            ? _EmptyState()
            : RefreshIndicator(
                onRefresh: () async {
                  final currentTrip = tripState.currentTrip;
                  if (currentTrip != null) {
                    await ref
                        .read(tripProvider.notifier)
                        .loadTripStudents(currentTrip.id, force: true);
                  }
                },
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    16.w,
                    16.h,
                    16.w,
                    AppTheme.bottomNavClearance + 16.h,
                  ),
                  itemCount: tripState.students.length,
                  itemBuilder: (context, index) {
                    final student = tripState.students[index];
                    return StudentCard(
                      student: student,
                      onStatusUpdate: (status) =>
                          _checkStudent(context, student.id, status),
                    );
                  },
                ),
              ),
      ),
      floatingActionButton: tripState.currentTrip != null
          ? Padding(
              // Clears MainShell's floating pill nav + center FAB, offset a
              // little further up so the icon-only button doesn't crowd it.
              padding: EdgeInsets.only(bottom: AppTheme.bottomNavClearance + 16.h),
              // The trip's current stop: face scanning, with that stop's
              // remaining students as the manual list.
              child: FloatingActionButton(
                onPressed: () => context.push('/stop-check-in'),
                heroTag: 'check-in-hub',
                backgroundColor: AppTheme.primaryColor,
                tooltip: 'Check in at this stop',
                child: const Icon(Icons.face),
              ),
            )
          : null,
    );
  }

  /// Routes the card's quick "On Bus" / "Dropped" action through the Bus
  /// check-in/checkout hub (QR, PIN, or manual) instead of silently
  /// recording a manual verification — the hub is the one place that offers
  /// all three verification methods, and a check-in/out here needs to count
  /// toward validate_trip_ready_to_complete or End Trip stays blocked.
  void _checkStudent(BuildContext context, int studentId, StudentStatus status) {
    final isPickup = status == StudentStatus.onBus;
    context.push(
      '/students/check-in?mode=${isPickup ? 'pickup' : 'dropoff'}&studentId=$studentId',
    );
  }
}

class _NoActiveTripState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.directions_bus_outlined,
            size: 64.w,
            color: AppTheme.textTertiary,
          ),
          SizedBox(height: 16.h),
          Text(
            'No Active Trip',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(color: AppTheme.textSecondary),
          ),
          SizedBox(height: 8.h),
          Text(
            'Start a trip to view students',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppTheme.textTertiary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.school_outlined, size: 64.w, color: AppTheme.textTertiary),
          SizedBox(height: 16.h),
          Text(
            'No Students',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(color: AppTheme.textSecondary),
          ),
          SizedBox(height: 8.h),
          Text(
            'Students will appear here when assigned to your trip',
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppTheme.textTertiary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends ConsumerWidget {
  final String error;

  const _ErrorState({required this.error});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64.w, color: AppTheme.errorColor),
          SizedBox(height: 16.h),
          Text(
            'Error Loading Students',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(color: AppTheme.textSecondary),
          ),
          SizedBox(height: 8.h),
          Text(
            error,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppTheme.textTertiary),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 16.h),
          ElevatedButton(
            onPressed: () {
              // Retry loading students
              final tripState = ref.read(tripProvider);
              if (tripState.currentTrip != null) {
                ref
                    .read(tripProvider.notifier)
                    .loadTripStudents(tripState.currentTrip!.id, force: true);
              }
            },
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}
