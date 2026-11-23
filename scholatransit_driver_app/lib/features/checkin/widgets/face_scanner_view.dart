import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/face_capture.dart';
import '../services/face_capture_pipeline.dart';

/// What the overlay shows for one face in view.
class FaceBadge {
  const FaceBadge(this.color, [this.label]);

  final Color color;
  final String? label;
}

const _green = Color(0xFF16A34A);
const _amber = Color(0xFFF59E0B);
const _red = Color(0xFFDC2626);

/// Overlay colour for a face, from the latest capture of that person.
FaceBadge badgeFor(FaceCapture? capture) {
  if (capture == null) return const FaceBadge(Colors.white70);
  switch (capture.status) {
    case CaptureStatus.queued:
    case CaptureStatus.uploading:
      return const FaceBadge(Colors.white);
    case CaptureStatus.matched:
    case CaptureStatus.already:
      return FaceBadge(_green, capture.student?.firstName);
    case CaptureStatus.ambiguous:
      return const FaceBadge(_amber, 'Who?');
    case CaptureStatus.unknown:
    case CaptureStatus.failed:
      return const FaceBadge(_red, '?');
    case CaptureStatus.noFace:
    case CaptureStatus.undone:
      return const FaceBadge(Colors.white54);
  }
}

/// Live camera with a box over every face, coloured by what the scanner made
/// of that person. Fills its parent, cropping the preview to cover it.
class FaceScannerView extends StatelessWidget {
  const FaceScannerView({
    super.key,
    required this.pipeline,
    required this.badgeForTrack,
  });

  final FaceCapturePipeline pipeline;
  final FaceBadge Function(int trackingId) badgeForTrack;

  @override
  Widget build(BuildContext context) {
    final controller = pipeline.controller;
    if (controller == null || !controller.value.isInitialized) {
      return const ColoredBox(color: Colors.black);
    }
    final preview = controller.value.previewSize;
    return ValueListenableBuilder<List<TrackedFace>>(
      valueListenable: pipeline.faces,
      builder: (context, faces, _) {
        // Analysis frames are upright; before the first one, use the preview
        // size turned to portrait.
        var frame = pipeline.frameSize;
        if (frame.isEmpty && preview != null) frame = Size(preview.height, preview.width);
        if (frame.isEmpty) return const ColoredBox(color: Colors.black);
        return ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: frame.width,
              height: frame.height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CameraPreview(controller),
                  CustomPaint(
                    painter: _FaceOverlayPainter(
                      faces: faces,
                      badgeForTrack: badgeForTrack,
                      mirror: pipeline.isFrontCamera,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FaceOverlayPainter extends CustomPainter {
  _FaceOverlayPainter({
    required this.faces,
    required this.badgeForTrack,
    required this.mirror,
  });

  final List<TrackedFace> faces;
  final FaceBadge Function(int trackingId) badgeForTrack;
  final bool mirror;

  @override
  void paint(Canvas canvas, Size size) {
    for (final face in faces) {
      final badge = badgeForTrack(face.trackingId);
      var box = face.box;
      if (mirror) {
        // The front preview is mirrored; ML Kit boxes are not.
        box = Rect.fromLTRB(size.width - box.right, box.top, size.width - box.left, box.bottom);
      }
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width / 120
        ..color = badge.color;
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(box.width / 8)), stroke);

      final label = badge.label;
      if (label == null || label.isEmpty) continue;
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: GoogleFonts.poppins(
            fontSize: size.width / 22,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pad = size.width / 80;
      final chip = Rect.fromLTWH(
        box.left,
        box.top - text.height - pad * 2 - 4,
        text.width + pad * 2,
        text.height + pad * 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(chip, Radius.circular(pad * 1.5)),
        Paint()..color = badge.color,
      );
      text.paint(canvas, Offset(chip.left + pad, chip.top + pad));
    }
  }

  @override
  bool shouldRepaint(_FaceOverlayPainter old) => true;
}
