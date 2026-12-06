import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/models/route_plan.dart';
import 'package:tuklas_lokal/utils/route_format.dart';

const _routeBody = <String, dynamic>{
  'profile': 'walking',
  'distance_meters': 4820.5,
  'duration_seconds': 915.2,
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      [120.9986, 14.1202],
      [120.9971, 14.1218],
      [120.9954, 14.1232],
    ],
  },
  'attribution': ['© OpenStreetMap contributors', 'Powered by Geoapify'],
};

void main() {
  test('serializes walking and driving requests with WGS84 coordinates', () {
    final request = RouteRequest(
      origin: const RoutePoint(latitude: 14.1380464, longitude: 120.8554205),
      destination: const RoutePoint(
        latitude: 14.1175347,
        longitude: 120.9619564,
      ),
      profile: RouteProfile.driving,
    );

    expect(request.isValid, isTrue);
    expect(request.toJson(), {
      'origin': {'latitude': 14.1380464, 'longitude': 120.8554205},
      'destination': {'latitude': 14.1175347, 'longitude': 120.9619564},
      'profile': 'driving',
    });
  });

  test('rejects non-finite or out-of-range request coordinates', () {
    final request = RouteRequest(
      origin: const RoutePoint(latitude: double.nan, longitude: 120.9),
      destination: const RoutePoint(latitude: 14.1, longitude: 120.9),
      profile: RouteProfile.walking,
    );

    expect(request.isValid, isFalse);
  });

  test('parses a normalized LineString route and preserves distance/time', () {
    final route = RoutePlan.fromJson(Map<String, dynamic>.from(_routeBody));

    expect(route.profile, RouteProfile.walking);
    expect(route.distanceMeters, 4820.5);
    expect(route.durationSeconds, 915.2);
    expect(route.points, hasLength(3));
    expect(route.points.first.latitude, closeTo(14.1202, 0.000001));
    expect(route.points.first.longitude, closeTo(120.9986, 0.000001));
    expect(route.attribution, hasLength(2));
  });

  test('parses a driving profile', () {
    final body = Map<String, dynamic>.from(_routeBody)..['profile'] = 'driving';

    final route = RoutePlan.fromJson(body);

    expect(route.profile, RouteProfile.driving);
  });

  test('rejects an unknown profile', () {
    final body = Map<String, dynamic>.from(_routeBody)..['profile'] = 'transit';

    expect(() => RoutePlan.fromJson(body), throwsFormatException);
  });

  test('rejects missing, single-point, or non-LineString geometry', () {
    final missing = Map<String, dynamic>.from(_routeBody)..remove('geometry');
    final single = Map<String, dynamic>.from(_routeBody)
      ..['geometry'] = {
        'type': 'LineString',
        'coordinates': [
          [120.99, 14.11],
        ],
      };
    final wrongType = Map<String, dynamic>.from(_routeBody)
      ..['geometry'] = {
        'type': 'MultiLineString',
        'coordinates': [
          [
            [120.99, 14.11],
            [120.991, 14.111],
          ],
        ],
      };

    expect(() => RoutePlan.fromJson(missing), throwsFormatException);
    expect(() => RoutePlan.fromJson(single), throwsFormatException);
    expect(() => RoutePlan.fromJson(wrongType), throwsFormatException);
  });

  test('rejects any invalid coordinate in the geometry', () {
    final body = Map<String, dynamic>.from(_routeBody)
      ..['geometry'] = {
        'type': 'LineString',
        'coordinates': [
          [120.99, 14.11],
          [181.0, 14.12],
        ],
      };

    expect(() => RoutePlan.fromJson(body), throwsFormatException);
  });

  test('rejects invalid distance, duration, and attribution values', () {
    final negativeDistance = Map<String, dynamic>.from(_routeBody)
      ..['distance_meters'] = -1;
    final infiniteDuration = Map<String, dynamic>.from(_routeBody)
      ..['duration_seconds'] = double.infinity;
    final badAttribution = Map<String, dynamic>.from(_routeBody)
      ..['attribution'] = [1, 2];

    expect(() => RoutePlan.fromJson(negativeDistance), throwsFormatException);
    expect(() => RoutePlan.fromJson(infiniteDuration), throwsFormatException);
    expect(() => RoutePlan.fromJson(badAttribution), throwsFormatException);
  });

  test('formats route distance distinctly from straight-line away text', () {
    expect(formatRouteDistance(4820.5), '4.8 km');
    expect(formatRouteDistance(842), '840 m');
    expect(formatRouteDistance(4), 'Under 10 m');
    expect(formatRouteDistance(double.nan), isNull);
  });

  test('formats estimated durations in minutes and hours', () {
    expect(formatRouteDuration(915.2), '15 min');
    expect(formatRouteDuration(20), 'Under 1 min');
    expect(formatRouteDuration(3600), '1 hr');
    expect(formatRouteDuration(3900), '1 hr 5 min');
    expect(formatRouteDuration(double.infinity), isNull);
  });
}
