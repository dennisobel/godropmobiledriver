/// Per-trip stop with live progression state, mirroring
/// GET /tracking/trips/{trip_id}/stops/ and the `next_stop` payloads.
class TripStopStudent {
  final int id;
  final String? studentCode;
  final String name;
  final String? grade;
  final bool checked;

  /// Which phase this stop is for this student: 'pickup' (boarding) or
  /// 'dropoff' (alighting/checkout) — e.g. on a pickup trip, the school stop
  /// is a 'dropoff' action even though the trip itself is a pickup trip.
  final String action;

  /// Enrolled for face check-in: the scanner can recognise them, and the
  /// roster can show their reference photo.
  final bool faceEnrolled;

  const TripStopStudent({
    required this.id,
    required this.name,
    this.studentCode,
    this.grade,
    this.checked = false,
    this.action = 'pickup',
    this.faceEnrolled = false,
  });

  bool get isPickup => action != 'dropoff';

  factory TripStopStudent.fromJson(Map<String, dynamic> json) {
    return TripStopStudent(
      id: json['id'] ?? 0,
      studentCode: json['student_id']?.toString(),
      name: json['name'] ?? '',
      grade: json['grade']?.toString(),
      checked: json['checked'] == true,
      action: json['action']?.toString() ?? 'pickup',
      faceEnrolled: json['face_enrolled'] == true,
    );
  }
}

enum TripStopStatus { pending, arrived, departed, skipped }

class TripStop {
  final int tripStopId;
  final int sequence;
  final TripStopStatus status;
  final bool autoArrived;
  final DateTime? arrivedAt;
  final DateTime? departedAt;
  final int stopId;
  final String name;
  final String? address;
  final String? stopType;
  final double? latitude;
  final double? longitude;
  final int? geofenceRadius;
  final String? estimatedArrivalTime;
  final List<TripStopStudent> students;

  /// Present on `next_stop` payloads (live distance/ETA from last GPS post).
  final double? distanceM;
  final int? etaSeconds;
  final int? totalStops;

  const TripStop({
    required this.tripStopId,
    required this.sequence,
    required this.status,
    required this.stopId,
    required this.name,
    this.autoArrived = false,
    this.arrivedAt,
    this.departedAt,
    this.address,
    this.stopType,
    this.latitude,
    this.longitude,
    this.geofenceRadius,
    this.estimatedArrivalTime,
    this.students = const [],
    this.distanceM,
    this.etaSeconds,
    this.totalStops,
  });

  bool get isPending => status == TripStopStatus.pending;
  bool get isArrived => status == TripStopStatus.arrived;
  bool get isDone =>
      status == TripStopStatus.departed || status == TripStopStatus.skipped;

  int get uncheckedStudentCount => students.where((s) => !s.checked).length;

  /// Whether this stop's roster is a boarding (pickup) stop or a
  /// checkout (dropoff) stop — a stop can only be one or the other for a
  /// given trip direction (see TripStopStudent.action), so the first
  /// student's action stands in for the whole stop.
  bool get isPickupPhase => students.isEmpty || students.first.isPickup;

  String get formattedDistance {
    final d = distanceM;
    if (d == null) return '--';
    if (d < 1000) return '${d.round()} m';
    return '${(d / 1000).toStringAsFixed(1)} km';
  }

  String get formattedEta {
    final s = etaSeconds;
    if (s == null) return '--';
    final min = (s / 60).ceil();
    if (min < 60) return '$min min';
    return '${min ~/ 60}h ${min % 60}m';
  }

  static TripStopStatus _parseStatus(dynamic raw) {
    switch (raw?.toString().toLowerCase()) {
      case 'arrived':
        return TripStopStatus.arrived;
      case 'departed':
        return TripStopStatus.departed;
      case 'skipped':
        return TripStopStatus.skipped;
      default:
        return TripStopStatus.pending;
    }
  }

  factory TripStop.fromJson(Map<String, dynamic> json) {
    return TripStop(
      tripStopId: json['trip_stop_id'] ?? json['id'] ?? 0,
      sequence: json['sequence'] ?? 0,
      status: _parseStatus(json['status']),
      autoArrived: json['auto_arrived'] == true || json['auto'] == true,
      arrivedAt: json['arrived_at'] != null
          ? DateTime.tryParse(json['arrived_at'].toString())
          : null,
      departedAt: json['departed_at'] != null
          ? DateTime.tryParse(json['departed_at'].toString())
          : null,
      stopId: json['stop_id'] ?? 0,
      name: json['name'] ?? 'Stop',
      address: json['address']?.toString(),
      stopType: json['stop_type']?.toString(),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      geofenceRadius: (json['geofence_radius'] as num?)?.toInt(),
      estimatedArrivalTime: json['estimated_arrival_time']?.toString(),
      students: (json['students'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((s) => TripStopStudent.fromJson(Map<String, dynamic>.from(s)))
          .toList(),
      distanceM: (json['distance_m'] as num?)?.toDouble(),
      etaSeconds: (json['eta_seconds'] as num?)?.toInt(),
      totalStops: (json['total_stops'] as num?)?.toInt(),
    );
  }
}
