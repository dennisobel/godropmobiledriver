import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// One raw NV21 camera frame (Android image stream), addressed in *upright*
/// coordinates — the space ML Kit reports face boxes in.
///
/// [rotation] is the clockwise rotation (0/90/180/270) that turns the raw
/// buffer upright, i.e. the same value handed to ML Kit's InputImage.
class CameraFrame {
  const CameraFrame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.bytesPerRow,
    required this.rotation,
  });

  final Uint8List bytes;
  final int width;
  final int height;
  final int bytesPerRow;
  final int rotation;

  int get uprightWidth => rotation % 180 == 0 ? width : height;
  int get uprightHeight => rotation % 180 == 0 ? height : width;

  /// Raw-buffer (x, y) for an upright pixel.
  (int, int) rawPoint(int ux, int uy) {
    switch (rotation) {
      case 90:
        return (uy, height - 1 - ux);
      case 180:
        return (width - 1 - ux, height - 1 - uy);
      case 270:
        return (width - 1 - uy, ux);
      default:
        return (ux, uy);
    }
  }

  /// Packed 0xRRGGBB at an upright pixel (NV21: full-res Y, then interleaved VU).
  int rgbAt(int ux, int uy) {
    final (x, y) = rawPoint(ux, uy);
    final luma = bytes[y * bytesPerRow + x];
    final uv = bytesPerRow * height + (y >> 1) * bytesPerRow + (x & ~1);
    final v = bytes[uv] - 128;
    final u = bytes[uv + 1] - 128;
    final r = (luma + ((1436 * v) >> 10)).clamp(0, 255);
    final g = (luma - ((352 * u + 731 * v) >> 10)).clamp(0, 255);
    final b = (luma + ((1815 * u) >> 10)).clamp(0, 255);
    return (r << 16) | (g << 8) | b;
  }
}

/// Everything needed to cut one face out of a frame, safe to send to an isolate.
class FaceCropJob {
  const FaceCropJob({
    required this.frame,
    required this.left,
    required this.top,
    required this.faceWidth,
    required this.faceHeight,
    this.margin = 1.8,
    this.maxSide = 320,
    this.quality = 88,
  });

  final CameraFrame frame;
  // Face box in upright coordinates, as reported by ML Kit.
  final double left;
  final double top;
  final double faceWidth;
  final double faceHeight;
  // Square crop side as a multiple of the face size (context helps detection).
  final double margin;
  final int maxSide;
  final int quality;
}

/// JPEG of a square region around the face, upright.
///
/// Never upscales: the server rejects faces too small to identify reliably,
/// and an enlarged crop would hide how little detail a distant face has.
Uint8List encodeFaceCrop(FaceCropJob job) {
  final frame = job.frame;
  final side = math.max(job.faceWidth, job.faceHeight) * job.margin;
  final cx = job.left + job.faceWidth / 2;
  final cy = job.top + job.faceHeight / 2;
  final left = (cx - side / 2).floor().clamp(0, frame.uprightWidth - 1);
  final top = (cy - side / 2).floor().clamp(0, frame.uprightHeight - 1);
  final right = (cx + side / 2).ceil().clamp(left + 1, frame.uprightWidth);
  final bottom = (cy + side / 2).ceil().clamp(top + 1, frame.uprightHeight);
  final cropWidth = right - left;
  final cropHeight = bottom - top;

  final scale = math.min(1.0, job.maxSide / math.max(cropWidth, cropHeight));
  final outWidth = math.max(1, (cropWidth * scale).floor());
  final outHeight = math.max(1, (cropHeight * scale).floor());
  final out = img.Image(width: outWidth, height: outHeight);
  for (var oy = 0; oy < outHeight; oy++) {
    final uy = math.min(top + (oy / scale).floor(), bottom - 1);
    for (var ox = 0; ox < outWidth; ox++) {
      final ux = math.min(left + (ox / scale).floor(), right - 1);
      final rgb = frame.rgbAt(ux, uy);
      out.setPixelRgb(ox, oy, (rgb >> 16) & 0xff, (rgb >> 8) & 0xff, rgb & 0xff);
    }
  }
  return img.encodeJpg(out, quality: job.quality);
}
