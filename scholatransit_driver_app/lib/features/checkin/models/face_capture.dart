import 'dart:typed_data';

enum CaptureStatus {
  queued,
  uploading,
  matched,
  already,
  ambiguous,
  unknown,
  noFace,
  failed,
  undone,
}

class CaptureStudent {
  const CaptureStudent({required this.id, required this.name, required this.firstName});

  final int id;
  final String name;
  final String firstName;

  static CaptureStudent? fromJson(dynamic json) {
    if (json is! Map) return null;
    final id = (json['id'] as num?)?.toInt();
    if (id == null) return null;
    final name = json['name']?.toString() ?? '';
    return CaptureStudent(
      id: id,
      name: name,
      firstName: json['first_name']?.toString() ?? name.split(' ').first,
    );
  }
}

/// One face the scanner captured, and what became of it.
class FaceCapture {
  const FaceCapture({
    required this.id,
    required this.trackingId,
    required this.jpeg,
    required this.capturedAt,
    this.status = CaptureStatus.queued,
    this.message,
    this.student,
    this.checkinType,
    this.candidates = const [],
    this.attempts = 0,
    this.onServer = false,
  });

  /// capture_id: makes retries of this upload safe on the server.
  final String id;
  final int trackingId;
  final Uint8List jpeg;
  final DateTime capturedAt;
  final CaptureStatus status;
  final String? message;
  final CaptureStudent? student;
  final String? checkinType;

  /// AMBIGUOUS: who it might be.
  final List<CaptureStudent> candidates;
  final int attempts;

  /// The server holds a result for it, so it can be confirmed or undone.
  final bool onServer;

  bool get isPending => status == CaptureStatus.queued || status == CaptureStatus.uploading;

  /// Still needs the driver: nobody was checked in from it.
  bool get needsAnswer =>
      status == CaptureStatus.ambiguous ||
      status == CaptureStatus.unknown ||
      status == CaptureStatus.failed;

  FaceCapture copyWith({
    CaptureStatus? status,
    String? message,
    CaptureStudent? student,
    bool clearStudent = false,
    String? checkinType,
    List<CaptureStudent>? candidates,
    int? attempts,
    bool? onServer,
  }) {
    return FaceCapture(
      id: id,
      trackingId: trackingId,
      jpeg: jpeg,
      capturedAt: capturedAt,
      status: status ?? this.status,
      message: message ?? this.message,
      student: clearStudent ? null : (student ?? this.student),
      checkinType: checkinType ?? this.checkinType,
      candidates: candidates ?? this.candidates,
      attempts: attempts ?? this.attempts,
      onServer: onServer ?? this.onServer,
    );
  }
}
