import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';

/// Road routing for the driver app.
///
/// Prefers the Google Routes API (`GOOGLE_MAPS_API_KEY` dart-define) and falls
/// back to Mapbox Directions when no Google key is configured, so existing
/// Mapbox builds keep working during the migration.
class RoutingService {
  static const String _mapboxBaseUrl = 'https://api.mapbox.com/directions/v5';
  static const String _profile = 'driving';
  static const String _googleRoutesUrl =
      'https://routes.googleapis.com/directions/v2:computeRoutes';

  static bool get _useGoogle => AppConfig.googleMapsApiKey.isNotEmpty;

  /// Get route coordinates between two points.
  static Future<List<Map<String, double>>?> getRouteCoordinates({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) async {
    final info = await getRouteInfo(
      startLat: startLat,
      startLng: startLng,
      endLat: endLat,
      endLng: endLng,
    );
    return info?.coordinates;
  }

  /// Get route with distance (meters) and duration (seconds).
  static Future<RouteInfo?> getRouteInfo({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) async {
    if (_useGoogle) {
      final google = await getMultiStopRouteInfo(
        points: [
          {'latitude': startLat, 'longitude': startLng},
          {'latitude': endLat, 'longitude': endLng},
        ],
      );
      if (google != null) return google;
      // fall through to Mapbox on Google failure
    }
    return _getRouteInfoMapbox(
      startLat: startLat,
      startLng: startLng,
      endLat: endLat,
      endLng: endLng,
    );
  }

  /// Route through an ordered list of points (start, stops..., end) in a
  /// single request. Google Routes API supports intermediates natively;
  /// the Mapbox fallback chains per-leg requests.
  static Future<RouteInfo?> getMultiStopRouteInfo({
    required List<Map<String, double>> points,
  }) async {
    if (points.length < 2) return null;

    if (_useGoogle) {
      final info = await _getMultiStopRouteGoogle(points);
      if (info != null) return info;
    }

    // Mapbox fallback: chain legs.
    final coordinates = <Map<String, double>>[];
    double distance = 0;
    double duration = 0;
    for (var i = 0; i < points.length - 1; i++) {
      final leg = await _getRouteInfoMapbox(
        startLat: points[i]['latitude']!,
        startLng: points[i]['longitude']!,
        endLat: points[i + 1]['latitude']!,
        endLng: points[i + 1]['longitude']!,
      );
      if (leg == null) return null;
      coordinates.addAll(leg.coordinates);
      distance += leg.distance;
      duration += leg.duration;
    }
    return RouteInfo(
      coordinates: coordinates,
      distance: distance,
      duration: duration,
    );
  }

  // ---------------- Google Routes API ----------------

  static Map<String, dynamic> _latLngWaypoint(Map<String, double> p) => {
        'location': {
          'latLng': {
            'latitude': p['latitude'],
            'longitude': p['longitude'],
          },
        },
      };

  static Future<RouteInfo?> _getMultiStopRouteGoogle(
    List<Map<String, double>> points,
  ) async {
    try {
      final body = <String, dynamic>{
        'origin': _latLngWaypoint(points.first),
        'destination': _latLngWaypoint(points.last),
        if (points.length > 2)
          'intermediates':
              points.sublist(1, points.length - 1).map(_latLngWaypoint).toList(),
        'travelMode': 'DRIVE',
        'routingPreference': 'TRAFFIC_AWARE',
        'polylineQuality': 'OVERVIEW',
      };

      final response = await http
          .post(
            Uri.parse(_googleRoutesUrl),
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': AppConfig.googleMapsApiKey,
              'X-Goog-FieldMask':
                  'routes.polyline.encodedPolyline,routes.distanceMeters,routes.duration',
            },
            body: json.encode(body),
          )
          .timeout(AppConfig.apiTimeout);

      if (response.statusCode != 200) {
        print('❌ Google Routes: HTTP ${response.statusCode} ${response.body}');
        return null;
      }

      final data = json.decode(response.body);
      final routes = data['routes'];
      if (routes is! List || routes.isEmpty) {
        print('⚠️ Google Routes: no routes in response');
        return null;
      }
      final route = routes.first;
      final encoded = route['polyline']?['encodedPolyline'];
      if (encoded is! String || encoded.isEmpty) return null;

      final durationRaw = route['duration']?.toString() ?? '0s';
      final duration =
          double.tryParse(durationRaw.replaceAll('s', '')) ?? 0.0;

      return RouteInfo(
        coordinates: decodePolyline(encoded),
        distance: (route['distanceMeters'] as num?)?.toDouble() ?? 0.0,
        duration: duration,
      );
    } catch (e) {
      print('❌ Google Routes: $e');
      return null;
    }
  }

  // ---------------- Mapbox fallback ----------------

  static Future<RouteInfo?> _getRouteInfoMapbox({
    required double startLat,
    required double startLng,
    required double endLat,
    required double endLng,
  }) async {
    try {
      final coordinates = '$startLng,$startLat;$endLng,$endLat';
      final url =
          '$_mapboxBaseUrl/mapbox/$_profile/$coordinates?access_token=${AppConfig.mapboxToken}&geometries=polyline&overview=full';

      final response = await http.get(Uri.parse(url));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final route = data['routes'][0];
          final geometry = route['geometry'];

          if (geometry != null) {
            return RouteInfo(
              coordinates: decodePolyline(geometry),
              distance: route['distance']?.toDouble() ?? 0.0,
              duration: route['duration']?.toDouble() ?? 0.0,
            );
          }
        }
        print('⚠️ Routing Service: No route found in response');
        return null;
      }
      print(
        '❌ Routing Service: API request failed with status ${response.statusCode}',
      );
      return null;
    } catch (e) {
      print('❌ Routing Service: Error getting route info: $e');
      return null;
    }
  }

  /// Decode an encoded polyline (Google + Mapbox share the 1e-5 format).
  static List<Map<String, double>> decodePolyline(String encoded) {
    final List<Map<String, double>> coordinates = [];

    try {
      int index = 0;
      int lat = 0;
      int lng = 0;

      while (index < encoded.length) {
        int b, shift = 0, result = 0;
        do {
          b = encoded.codeUnitAt(index++) - 63;
          result |= (b & 0x1f) << shift;
          shift += 5;
        } while (b >= 0x20);
        int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
        lat += dlat;

        shift = 0;
        result = 0;
        do {
          b = encoded.codeUnitAt(index++) - 63;
          result |= (b & 0x1f) << shift;
          shift += 5;
        } while (b >= 0x20);
        int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
        lng += dlng;

        coordinates.add({'latitude': lat / 1e5, 'longitude': lng / 1e5});
      }
    } catch (e) {
      print('❌ Routing Service: Error decoding polyline: $e');
    }

    return coordinates;
  }
}

class RouteInfo {
  final List<Map<String, double>> coordinates;
  final double distance; // in meters
  final double duration; // in seconds

  RouteInfo({
    required this.coordinates,
    required this.distance,
    required this.duration,
  });
}
