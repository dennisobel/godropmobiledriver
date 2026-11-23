import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_drop/features/checkin/services/face_crop.dart';
import 'package:image/image.dart' as img;

/// NV21 frame whose luma encodes each pixel's raw position; chroma neutral, so
/// every pixel converts to grey with value == its luma.
CameraFrame positionFrame(int width, int height, int rotation) {
  final bytes = Uint8List(width * height * 3 ~/ 2);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      bytes[y * width + x] = (y * width + x) % 251;
    }
  }
  bytes.fillRange(width * height, bytes.length, 128);
  return CameraFrame(
    bytes: bytes,
    width: width,
    height: height,
    bytesPerRow: width,
    rotation: rotation,
  );
}

/// Where raw (x, y) lands after rotating the raw buffer clockwise.
(int, int) rotateClockwise(int x, int y, int width, int height, int rotation) {
  switch (rotation) {
    case 90:
      return (height - 1 - y, x);
    case 180:
      return (width - 1 - x, height - 1 - y);
    case 270:
      return (y, width - 1 - x);
    default:
      return (x, y);
  }
}

void main() {
  test('upright addressing is the clockwise rotation of the raw buffer', () {
    const width = 6, height = 4;
    for (final rotation in [0, 90, 180, 270]) {
      final frame = positionFrame(width, height, rotation);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final (ux, uy) = rotateClockwise(x, y, width, height, rotation);
          final grey = frame.rgbAt(ux, uy) & 0xff;
          expect(grey, (y * width + x) % 251, reason: 'rotation $rotation raw ($x,$y)');
        }
      }
      expect(frame.uprightWidth, rotation % 180 == 0 ? width : height);
    }
  });

  test('neutral chroma converts to grey', () {
    final frame = positionFrame(4, 2, 0);
    final rgb = frame.rgbAt(3, 1);
    final luma = (1 * 4 + 3) % 251;
    expect(rgb, (luma << 16) | (luma << 8) | luma);
  });

  test('a distant face is cropped at its real size, never enlarged', () {
    final frame = positionFrame(640, 480, 90);
    final jpeg = encodeFaceCrop(FaceCropJob(
      frame: frame,
      left: 200,
      top: 300,
      faceWidth: 40,
      faceHeight: 40,
    ));
    final decoded = img.decodeJpg(jpeg)!;
    expect(decoded.width, 72); // 40px face * 1.8 margin, no upscaling to 320
    expect(decoded.height, 72);
  });

  test('a close face is shrunk to the upload size and clipped to the frame', () {
    final frame = positionFrame(640, 480, 90); // upright 480 x 640
    final jpeg = encodeFaceCrop(FaceCropJob(
      frame: frame,
      left: 100,
      top: 150,
      faceWidth: 300,
      faceHeight: 300,
    ));
    final decoded = img.decodeJpg(jpeg)!;
    expect(decoded.width, lessThanOrEqualTo(320));
    expect(decoded.height, lessThanOrEqualTo(320));
    expect(decoded.width, greaterThan(250));
  });
}
