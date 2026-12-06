import '../utils/map_coordinates.dart';

/// The two travel profiles explicitly supported by the backend.
enum RouteProfile {
  walking('walking', 'Walking'),
  driving('driving', 'Driving');

  const RouteProfile(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static RouteProfile fromApi(Object? value) {
    for (final RouteProfile profile in values) {
      if (profile.apiValue == value) {
        return profile;
      }
    }
    throw const FormatException('Unknown travel profile.');
  }
}

/// One WGS84 point in a route. Coordinates are validated before a request or map use.
class RoutePoint {
  const RoutePoint({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  bool get isValid => hasValidCoordinates(latitude, longitude);
}

/// The typed body for `POST /api/v1/routes`.
class RouteRequest {
  const RouteRequest({
    required this.origin,
    required this.destination,
    required this.profile,
  });

  final RoutePoint origin;
  final RoutePoint destination;
  final RouteProfile profile;

  bool get isValid => origin.isValid && destination.isValid;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'origin': <String, dynamic>{
        'latitude': origin.latitude,
        'longitude': origin.longitude,
      },
      'destination': <String, dynamic>{
        'latitude': destination.latitude,
        'longitude': destination.longitude,
      },
      'profile': profile.apiValue,
    };
  }
}

/// One normalized provider-calculated route.
class RoutePlan {
  const RoutePlan({
    required this.profile,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.points,
    required this.attribution,
  });

  final RouteProfile profile;
  final double distanceMeters;
  final double durationSeconds;

  /// Ordered route positions. These are real provider geometry, never a straight line.
  final List<RoutePoint> points;
  final List<String> attribution;

  factory RoutePlan.fromJson(Map<String, dynamic> json) {
    final Object? profile = json['profile'];
    final Object? distance = json['distance_meters'];
    final Object? duration = json['duration_seconds'];
    final Object? geometry = json['geometry'];
    final Object? attribution = json['attribution'];

    if (distance is! num || !distance.isFinite || distance.toDouble() < 0) {
      throw const FormatException(
        'distance_meters must be a non-negative number.',
      );
    }
    if (duration is! num || !duration.isFinite || duration.toDouble() < 0) {
      throw const FormatException(
        'duration_seconds must be a non-negative number.',
      );
    }
    if (geometry is! Map<String, dynamic> || geometry['type'] != 'LineString') {
      throw const FormatException('geometry must be a LineString.');
    }
    final Object? coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) {
      throw const FormatException('Route geometry needs at least two points.');
    }
    if (attribution is! List || attribution.any((item) => item is! String)) {
      throw const FormatException('attribution must be a list of strings.');
    }

    final List<RoutePoint> points = <RoutePoint>[];
    for (final Object? position in coordinates) {
      if (position is! List || position.length != 2) {
        throw const FormatException('Each route position must be a pair.');
      }
      final Object? longitude = position[0];
      final Object? latitude = position[1];
      if (longitude is! num || latitude is! num) {
        throw const FormatException('Route positions must be numbers.');
      }
      final double lon = longitude.toDouble();
      final double lat = latitude.toDouble();
      if (!hasValidCoordinates(lat, lon)) {
        throw const FormatException(
          'Route geometry contains an invalid position.',
        );
      }
      points.add(RoutePoint(latitude: lat, longitude: lon));
    }

    return RoutePlan(
      profile: RouteProfile.fromApi(profile),
      distanceMeters: distance.toDouble(),
      durationSeconds: duration.toDouble(),
      points: List<RoutePoint>.unmodifiable(points),
      attribution: attribution.cast<String>().toList(growable: false),
    );
  }
}
