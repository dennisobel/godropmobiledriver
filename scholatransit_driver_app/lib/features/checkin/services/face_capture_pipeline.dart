import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'face_crop.dart';

/// Top-level so the isolate closure captures only the job: a closure made
/// inside a pipeline method could drag the (unsendable) pipeline along.
Future<Uint8List> _encodeInBackground(FaceCropJob job) =>
    Isolate.run(() => encodeFaceCrop(job));

/// One person's best face, cropped and ready to identify.
class FaceCaptureEvent {
  const FaceCaptureEvent({
    required this.trackingId,
    required this.jpeg,
    required this.capturedAt,
  });

  final int trackingId;
  final Uint8List jpeg;
  final DateTime capturedAt;
}

/// A face currently in view, for the overlay (upright frame coordinates).
class TrackedFace {
  const TrackedFace(this.trackingId, this.box);

  final int trackingId;
  final Rect box;
}

class _Track {
  _Track(this.id, this.firstSeen) : lastSeen = firstSeen;

  final int id;
  DateTime firstSeen;
  DateTime lastSeen;
  Rect? box;
  double bestQuality = 0;
  CameraFrame? bestFrame;
  Rect? bestBox;
  int captures = 0;
  int allowedCaptures = 1;
}

/// Walk-through face capture: the camera stays live, ML Kit tracks every face
/// in view, and each person is captured once — from their best frame — with
/// no tap and no waiting. Identification happens elsewhere, in parallel.
///
/// Android only for now (NV21 image stream).
class FaceCapturePipeline {
  FaceCapturePipeline({required this.onCapture});

  final void Function(FaceCaptureEvent event) onCapture;

  /// Faces in view, refreshed every processed frame.
  final ValueNotifier<List<TrackedFace>> faces = ValueNotifier(const []);

  /// Upright size of the analysed frames (the overlay's coordinate space).
  Size frameSize = Size.zero;

  CameraController? controller;
  bool paused = false;

  final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableTracking: true,
      enableClassification: true, // eyes-open probability, for frame choice
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.1,
    ),
  );
  final Map<int, _Track> _tracks = {};
  bool _busy = false;
  bool _disposed = false;
  int _rotation = 90;

  // Smallest face worth sending (upright px). The server refuses anything it
  // measures under 64px; ML Kit boxes run a little larger than its detector's.
  static const double _minFacePx = 80;
  static const double _minQuality = 0.35;
  static const double _excellentQuality = 0.72;
  static const Duration _settle = Duration(milliseconds: 650);
  static const Duration _lostAfter = Duration(milliseconds: 450);

  bool get isFrontCamera =>
      controller?.description.lensDirection == CameraLensDirection.front;

  Future<void> start(CameraDescription camera) async {
    final c = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.nv21,
    );
    await c.initialize();
    if (_disposed) {
      await c.dispose();
      return;
    }
    try {
      await c.lockCaptureOrientation(DeviceOrientation.portraitUp);
    } catch (_) {
      // Some camera implementations refuse; the screen is held in portrait anyway.
    }
    // The screen is held in portrait, so the frame's upright rotation is just
    // the sensor's mounting angle (front and back cameras alike).
    _rotation = camera.sensorOrientation;
    controller = c;
    await c.startImageStream(_onFrame);
  }

  Future<void> setTorch(bool on) async {
    final c = controller;
    if (c == null || !c.value.isInitialized) return;
    await c.setFlashMode(on ? FlashMode.torch : FlashMode.off);
  }

  /// Let a person who wasn't recognised be captured once more while still in
  /// view (they may have turned towards the camera since).
  void allowRetry(int trackingId) {
    final track = _tracks[trackingId];
    if (track == null || track.allowedCaptures >= 2) return;
    track.allowedCaptures = 2;
    track.bestQuality = 0;
    track.bestFrame = null;
    track.firstSeen = DateTime.now();
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_busy || paused || _disposed || image.planes.length != 1) return;
    _busy = true;
    try {
      final plane = image.planes.first;
      final input = InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: InputImageRotationValue.fromRawValue(_rotation) ??
              InputImageRotation.rotation90deg,
          format: InputImageFormat.nv21,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
      final detected = await _detector.processImage(input);
      if (_disposed) return;
      // Each frame arrives in a fresh buffer, so keeping a reference is safe.
      _update(
        detected,
        CameraFrame(
          bytes: plane.bytes,
          width: image.width,
          height: image.height,
          bytesPerRow: plane.bytesPerRow,
          rotation: _rotation,
        ),
      );
    } catch (e) {
      debugPrint('Face detection frame failed: $e');
    } finally {
      _busy = false;
    }
  }

  void _update(List<Face> detected, CameraFrame frame) {
    final now = DateTime.now();
    frameSize = Size(frame.uprightWidth.toDouble(), frame.uprightHeight.toDouble());
    final seen = <int>{};
    for (final face in detected) {
      final id = face.trackingId;
      if (id == null) continue;
      seen.add(id);
      final track = _tracks.putIfAbsent(id, () => _Track(id, now));
      track.lastSeen = now;
      track.box = face.boundingBox;
      final quality = _quality(face);
      if (quality > track.bestQuality) {
        track.bestQuality = quality;
        track.bestFrame = frame;
        track.bestBox = face.boundingBox;
      }
      if (_due(track, now)) _capture(track, now);
    }

    // People who walked out of view: send their best frame if still owed.
    final gone = _tracks.values
        .where((t) => !seen.contains(t.id) && now.difference(t.lastSeen) > _lostAfter)
        .toList();
    for (final track in gone) {
      if (track.captures < track.allowedCaptures && track.bestQuality >= _minQuality) {
        _capture(track, now);
      }
      _tracks.remove(track.id);
    }

    faces.value = [
      for (final t in _tracks.values)
        if (seen.contains(t.id) && t.box != null) TrackedFace(t.id, t.box!),
    ];
  }

  /// 0..1: bigger, more frontal, eyes open is better. 0 = unusable.
  double _quality(Face face) {
    final box = face.boundingBox;
    final inFrame = box.left >= 0 &&
        box.top >= 0 &&
        box.right <= frameSize.width &&
        box.bottom <= frameSize.height;
    if (!inFrame || math.min(box.width, box.height) < _minFacePx) return 0;
    final size = (box.width / frameSize.width / 0.45).clamp(0.0, 1.0);
    double turn(double? angle, double limit) =>
        (1 - (angle ?? 0).abs() / limit).clamp(0.0, 1.0);
    final pose = turn(face.headEulerAngleY, 45) *
        turn(face.headEulerAngleX, 45) *
        turn(face.headEulerAngleZ, 60);
    final eyes = (((face.leftEyeOpenProbability ?? 0.9) +
                (face.rightEyeOpenProbability ?? 0.9)) /
            2)
        .clamp(0.0, 1.0);
    return 0.45 * size + 0.45 * pose + 0.10 * eyes;
  }

  bool _due(_Track track, DateTime now) {
    if (track.captures >= track.allowedCaptures) return false;
    if (track.bestQuality < _minQuality) return false;
    final age = now.difference(track.firstSeen);
    if (track.bestQuality >= _excellentQuality &&
        age >= const Duration(milliseconds: 120)) {
      return true;
    }
    return age >= _settle;
  }

  void _capture(_Track track, DateTime now) {
    final frame = track.bestFrame;
    final box = track.bestBox;
    if (frame == null || box == null) return;
    track.captures++;
    track.bestFrame = null; // release the buffer
    final job = FaceCropJob(
      frame: frame,
      left: box.left,
      top: box.top,
      faceWidth: box.width,
      faceHeight: box.height,
    );
    final trackingId = track.id;
    _encodeInBackground(job).then((jpeg) {
      if (!_disposed) {
        onCapture(FaceCaptureEvent(trackingId: trackingId, jpeg: jpeg, capturedAt: now));
      }
    }).catchError((Object e) {
      debugPrint('Face crop failed: $e');
    });
  }

  Future<void> dispose() async {
    _disposed = true;
    final c = controller;
    controller = null;
    _tracks.clear();
    faces.dispose();
    try {
      if (c != null && c.value.isStreamingImages) await c.stopImageStream();
    } catch (_) {}
    await c?.dispose();
    await _detector.close();
  }
}
