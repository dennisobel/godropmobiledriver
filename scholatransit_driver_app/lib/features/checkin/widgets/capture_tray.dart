import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/face_capture.dart';

/// Recent captures, newest first: each person's face with what became of it.
/// Tapping one that needs an answer opens [onTap].
class CaptureTray extends StatelessWidget {
  const CaptureTray({super.key, required this.captures, required this.onTap});

  final List<FaceCapture> captures;
  final void Function(FaceCapture capture) onTap;

  @override
  Widget build(BuildContext context) {
    final visible = captures.where((c) => c.status != CaptureStatus.noFace || _recent(c)).toList();
    if (visible.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        child: Text(
          'Hold the phone up as each child steps on. Faces are captured and '
          'checked automatically, with nothing to tap.',
          style: GoogleFonts.poppins(fontSize: 12.sp, color: Colors.white70),
        ),
      );
    }
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
      itemCount: visible.length,
      separatorBuilder: (_, _) => SizedBox(width: 10.w),
      itemBuilder: (context, i) => _CaptureTile(capture: visible[i], onTap: onTap),
    );
  }

  // "No face" tiles only linger briefly; they need nothing from the driver.
  static bool _recent(FaceCapture c) =>
      DateTime.now().difference(c.capturedAt) < const Duration(seconds: 4);
}

class _CaptureTile extends StatelessWidget {
  const _CaptureTile({required this.capture, required this.onTap});

  final FaceCapture capture;
  final void Function(FaceCapture capture) onTap;

  (Color, IconData?, String) get _look {
    final c = capture;
    switch (c.status) {
      case CaptureStatus.queued:
        return (Colors.white54, Icons.schedule, c.message ?? 'Queued');
      case CaptureStatus.uploading:
        return (Colors.white, null, 'Checking…');
      case CaptureStatus.matched:
        return (const Color(0xFF16A34A), Icons.check_circle, c.student?.firstName ?? 'Done');
      case CaptureStatus.already:
        return (const Color(0xFF0EA5E9), Icons.check, c.student?.firstName ?? 'Already');
      case CaptureStatus.ambiguous:
        return (const Color(0xFFF59E0B), Icons.help, 'Who?');
      case CaptureStatus.unknown:
        return (const Color(0xFFDC2626), Icons.person_search, 'Not recognised');
      case CaptureStatus.noFace:
        return (Colors.white38, Icons.zoom_out_map, 'Too far');
      case CaptureStatus.failed:
        return (const Color(0xFFDC2626), Icons.cloud_off, c.message ?? 'Not sent');
      case CaptureStatus.undone:
        return (Colors.white38, Icons.undo, 'Undone');
    }
  }

  @override
  Widget build(BuildContext context) {
    final (color, icon, label) = _look;
    final tappable = capture.status != CaptureStatus.noFace && !capture.isPending;
    return GestureDetector(
      onTap: tappable ? () => onTap(capture) : null,
      child: SizedBox(
        width: 72.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 64.w,
                  height: 64.w,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12.r),
                    border: Border.all(color: color, width: 3),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9.r),
                    child: Image.memory(capture.jpeg, fit: BoxFit.cover, gaplessPlayback: true),
                  ),
                ),
                if (capture.status == CaptureStatus.uploading)
                  Positioned.fill(
                    child: Center(
                      child: SizedBox(
                        width: 22.w,
                        height: 22.w,
                        child: const CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                      ),
                    ),
                  ),
                if (icon != null)
                  Positioned(
                    right: -6,
                    top: -6,
                    child: Container(
                      decoration: const BoxDecoration(color: Colors.black, shape: BoxShape.circle),
                      padding: const EdgeInsets.all(1),
                      child: Icon(icon, size: 20.w, color: color),
                    ),
                  ),
              ],
            ),
            SizedBox(height: 4.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 11.sp,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
