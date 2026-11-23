import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_theme.dart';
import '../services/face_checkin_api.dart';

/// A student's reference photo when they're enrolled for face check-in,
/// otherwise their initials. Uses Image.network (memory cache only) rather
/// than a disk cache: these are children's photos.
class StudentAvatar extends StatelessWidget {
  const StudentAvatar({
    super.key,
    required this.studentId,
    required this.name,
    this.showPhoto = false,
    this.size = 40,
  });

  final int studentId;
  final String name;
  final bool showPhoto;
  final double size;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      color: AppTheme.primaryColor.withValues(alpha: 0.12),
      alignment: Alignment.center,
      child: Text(
        _initials,
        style: GoogleFonts.poppins(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w600,
          color: AppTheme.primaryColor,
        ),
      ),
    );
    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: showPhoto
            ? Image.network(
                FaceCheckinApi.photoUrl(studentId),
                headers: FaceCheckinApi.authHeaders(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
                frameBuilder: (_, child, frame, _) => frame == null ? fallback : child,
              )
            : fallback,
      ),
    );
  }
}
