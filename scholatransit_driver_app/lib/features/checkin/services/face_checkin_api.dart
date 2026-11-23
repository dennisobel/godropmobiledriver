import 'package:dio/dio.dart';

import '../../../core/config/app_config.dart';
import '../../../core/services/api_service.dart';
import '../../../core/services/storage_service.dart';
import '../models/face_capture.dart';

/// Check-in endpoints used by the stop check-in screen.
class FaceCheckinApi {
  static const _uploadTimeout = Duration(seconds: 20);

  /// POST /checkin/face/identify/ — multipart, so request logging never
  /// prints the photo. Always 200 for a recognition result; the outcome is
  /// in the body.
  static Future<ApiResponse<Map<String, dynamic>>> identify({
    required FaceCapture capture,
    required String tripId,
    required int tripStopId,
    required String mode,
  }) {
    final form = FormData.fromMap({
      'image': MultipartFile.fromBytes(
        capture.jpeg,
        filename: 'face.jpg',
        contentType: DioMediaType('image', 'jpeg'),
      ),
      'capture_id': capture.id,
      'trip_id': tripId,
      'trip_stop_id': tripStopId.toString(),
      'checkin_type': mode,
      'captured_at': capture.capturedAt.toUtc().toIso8601String(),
    });
    return ApiService.post<Map<String, dynamic>>(
      '/checkin/face/identify/',
      data: form,
      options: Options(sendTimeout: _uploadTimeout, receiveTimeout: _uploadTimeout),
    );
  }

  /// The driver's answer to a capture: who it was, or undo.
  static Future<ApiResponse<Map<String, dynamic>>> resolve(
    String captureId, {
    int? studentId,
    bool undo = false,
  }) {
    return ApiService.post<Map<String, dynamic>>(
      '/checkin/face/captures/$captureId/resolve/',
      data: undo ? {'action': 'undo'} : {'action': 'assign', 'student_id': studentId},
    );
  }

  /// Roster tap. Idempotent per trip: a repeat answers "already recorded".
  static Future<ApiResponse<Map<String, dynamic>>> manualCheckin({
    required int studentId,
    required String checkinType,
    required String tripId,
    int? vehicleId,
    int? routeId,
    int? stopId,
  }) {
    return ApiService.post<Map<String, dynamic>>(
      AppConfig.checkinVerifyManualEndpoint,
      data: {
        'student_id': studentId,
        'checkin_type': checkinType,
        'trip_id': tripId,
        if (vehicleId != null) 'vehicle_id': vehicleId,
        if (routeId != null) 'route_id': routeId,
        if (stopId != null) 'stop_id': stopId,
      },
    );
  }

  static Future<ApiResponse<dynamic>> cancelSession(int sessionId) {
    return ApiService.post<dynamic>(
      '/checkin/sessions/$sessionId/cancel/',
      data: {'reason': 'Undone by driver from stop check-in'},
    );
  }

  /// Reference photo of an enrolled student. Visible only to the driver of a
  /// running trip on their route; never cached to disk (see StudentAvatar).
  static String photoUrl(int studentId) =>
      '${AppConfig.apiBaseUrl}/checkin/face/students/$studentId/photo/';

  static Map<String, String> authHeaders() {
    final token = StorageService.getAuthToken();
    return {if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token'};
  }
}
