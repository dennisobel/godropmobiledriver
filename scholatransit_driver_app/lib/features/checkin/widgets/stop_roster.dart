import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/models/trip_stop_model.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/stop_checkin_provider.dart';
import 'student_avatar.dart';

/// Students still to check, narrowed to this stop by default: done students
/// drop off, the list is A–Z and searchable, and "Whole trip" covers a child
/// who turned up at the wrong stop.
class StopRosterList extends StatefulWidget {
  const StopRosterList({
    super.key,
    required this.atStop,
    required this.onTrip,
    required this.onCheckIn,
    required this.stopName,
  });

  final List<TripStopStudent> atStop;
  final List<TripStopStudent> onTrip;
  final Future<void> Function(TripStopStudent student) onCheckIn;
  final String stopName;

  @override
  State<StopRosterList> createState() => _StopRosterListState();
}

class _StopRosterListState extends State<StopRosterList> {
  final _search = TextEditingController();
  bool _wholeTrip = false;
  final Set<int> _busy = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _checkIn(TripStopStudent student) async {
    setState(() => _busy.add(student.id));
    await widget.onCheckIn(student);
    if (mounted) setState(() => _busy.remove(student.id));
  }

  @override
  Widget build(BuildContext context) {
    final source = _wholeTrip ? widget.onTrip : widget.atStop;
    final students = searchStudents(source, _search.text);
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 8.h),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Search by name',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(_search.clear),
                    ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12.r),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.w),
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text('This stop (${widget.atStop.length})')),
              ButtonSegment(value: true, label: Text('Whole trip (${widget.onTrip.length})')),
            ],
            selected: {_wholeTrip},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _wholeTrip = s.first),
          ),
        ),
        SizedBox(height: 4.h),
        Expanded(
          child: students.isEmpty
              ? _EmptyRoster(
                  searching: _search.text.trim().isNotEmpty,
                  wholeTrip: _wholeTrip,
                  stopName: widget.stopName,
                )
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 24.h),
                  itemCount: students.length,
                  separatorBuilder: (_, _) => SizedBox(height: 8.h),
                  itemBuilder: (context, i) {
                    final s = students[i];
                    return StudentRow(
                      student: s,
                      trailing: FilledButton.tonal(
                        onPressed: _busy.contains(s.id) ? null : () => _checkIn(s),
                        child: _busy.contains(s.id)
                            ? SizedBox(
                                width: 18.w,
                                height: 18.w,
                                child: const CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(s.isPickup ? 'Check in' : 'Check out'),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class StudentRow extends StatelessWidget {
  const StudentRow({super.key, required this.student, this.trailing, this.onTap});

  final TripStopStudent student;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final details = [
      if ((student.grade ?? '').isNotEmpty) student.grade!,
      student.faceEnrolled ? 'Face check-in on' : 'No face on file',
    ].join(' · ');
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        borderRadius: BorderRadius.circular(14.r),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
          child: Row(
            children: [
              StudentAvatar(
                studentId: student.id,
                name: student.name,
                showPhoto: student.faceEnrolled,
                size: 44.w,
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      student.name,
                      style: GoogleFonts.poppins(fontSize: 14.sp, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      details,
                      style: GoogleFonts.poppins(fontSize: 11.sp, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyRoster extends StatelessWidget {
  const _EmptyRoster({required this.searching, required this.wholeTrip, required this.stopName});

  final bool searching;
  final bool wholeTrip;
  final String stopName;

  @override
  Widget build(BuildContext context) {
    final text = searching
        ? 'No one by that name is still to check.'
        : wholeTrip
            ? 'Everyone on this trip is checked.'
            : 'Everyone at $stopName is checked.';
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              searching ? Icons.search_off : Icons.task_alt,
              size: 48.w,
              color: searching ? AppTheme.textSecondary : AppTheme.successColor,
            ),
            SizedBox(height: 12.h),
            Text(
              text,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 14.sp, color: AppTheme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pick who a capture was: this stop's remaining students first, then the
/// rest of the trip.
Future<TripStopStudent?> showStudentPicker(
  BuildContext context, {
  required String title,
  required List<TripStopStudent> atStop,
  required List<TripStopStudent> onTrip,
}) {
  return showModalBottomSheet<TripStopStudent>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFFF8FAFC),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20.r))),
    builder: (context) => _StudentPickerSheet(title: title, atStop: atStop, onTrip: onTrip),
  );
}

class _StudentPickerSheet extends StatefulWidget {
  const _StudentPickerSheet({required this.title, required this.atStop, required this.onTrip});

  final String title;
  final List<TripStopStudent> atStop;
  final List<TripStopStudent> onTrip;

  @override
  State<_StudentPickerSheet> createState() => _StudentPickerSheetState();
}

class _StudentPickerSheetState extends State<_StudentPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final here = searchStudents(widget.atStop, _query);
    final hereIds = here.map((s) => s.id).toSet();
    final elsewhere = searchStudents(widget.onTrip, _query).where((s) => !hereIds.contains(s.id)).toList();
    Widget section(String label) => Padding(
          padding: EdgeInsets.fromLTRB(4.w, 12.h, 4.w, 6.h),
          child: Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 12.sp,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
        );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 0),
        child: Column(
          children: [
            Text(widget.title, style: GoogleFonts.poppins(fontSize: 16.sp, fontWeight: FontWeight.w700)),
            SizedBox(height: 10.h),
            TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search by name',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.r),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                controller: scroll,
                children: [
                  if (here.isNotEmpty) section('At this stop'),
                  for (final s in here)
                    Padding(
                      padding: EdgeInsets.only(bottom: 8.h),
                      child: StudentRow(student: s, onTap: () => Navigator.pop(context, s)),
                    ),
                  if (elsewhere.isNotEmpty) section('Rest of the trip'),
                  for (final s in elsewhere)
                    Padding(
                      padding: EdgeInsets.only(bottom: 8.h),
                      child: StudentRow(student: s, onTap: () => Navigator.pop(context, s)),
                    ),
                  if (here.isEmpty && elsewhere.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24.w),
                      child: Text(
                        'No one left to check matches that.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(color: AppTheme.textSecondary),
                      ),
                    ),
                  SizedBox(height: 24.h),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
