import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/utils/geo_distance.dart';
import 'package:tuklas_lokal/utils/map_coordinates.dart';

void main() {
  group('coordinate validation', () {
    test('accepts finite WGS84 coordinates at the edges', () {
      expect(hasValidCoordinates(14.1247, 120.9986), isTrue);
      expect(hasValidCoordinates(90, 180), isTrue);
      expect(hasValidCoordinates(-90, -180), isTrue);
      expect(hasValidCoordinates(0, 0), isTrue);
    });

    test('rejects out-of-range, NaN, and infinite coordinates', () {
      expect(hasValidCoordinates(90.0001, 0), isFalse);
      expect(hasValidCoordinates(-90.0001, 0), isFalse);
      expect(hasValidCoordinates(0, 180.0001), isFalse);
      expect(hasValidCoordinates(0, -180.0001), isFalse);
      expect(hasValidCoordinates(double.nan, 0), isFalse);
      expect(hasValidCoordinates(0, double.infinity), isFalse);
    });
  });

  group('straight-line distance', () {
    test('one degree of latitude is about 111.2 km', () {
      final double? distance = straightLineDistanceMeters(
        fromLatitude: 0,
        fromLongitude: 0,
        toLatitude: 1,
        toLongitude: 0,
      );

      expect(distance, isNotNull);
      expect(distance!, closeTo(111195, 100));
    });

    test('returns zero for the same valid point', () {
      final double? distance = straightLineDistanceMeters(
        fromLatitude: 14.1247424,
        fromLongitude: 120.998603,
        toLatitude: 14.1247424,
        toLongitude: 120.998603,
      );

      expect(distance, closeTo(0, 0.001));
      expect(formatDistanceAway(distance), 'Under 10 m away');
    });

    test('a short offset is around 500 meters', () {
      final double? distance = straightLineDistanceMeters(
        fromLatitude: 14.12,
        fromLongitude: 120.99,
        toLatitude: 14.1244966,
        toLongitude: 120.99,
      );

      expect(distance, isNotNull);
      expect(distance!, closeTo(500, 10));
      expect(formatDistanceAway(distance), '500 m away');
    });

    test('returns null when either destination coordinate is invalid', () {
      expect(
        straightLineDistanceMeters(
          fromLatitude: 14.12,
          fromLongitude: 120.99,
          toLatitude: 91,
          toLongitude: 120.99,
        ),
        isNull,
      );
      expect(
        straightLineDistanceMeters(
          fromLatitude: 14.12,
          fromLongitude: 120.99,
          toLatitude: 14.12,
          toLongitude: 181,
        ),
        isNull,
      );
      expect(
        straightLineDistanceMeters(
          fromLatitude: 14.12,
          fromLongitude: 120.99,
          toLatitude: double.nan,
          toLongitude: 120.99,
        ),
        isNull,
      );
      expect(
        straightLineDistanceMeters(
          fromLatitude: 14.12,
          fromLongitude: 120.99,
          toLatitude: null,
          toLongitude: 120.99,
        ),
        isNull,
      );
    });

    test('returns null when the device coordinate is invalid', () {
      expect(
        straightLineDistanceMeters(
          fromLatitude: double.infinity,
          fromLongitude: 120.99,
          toLatitude: 14.12,
          toLongitude: 120.99,
        ),
        isNull,
      );
    });
  });

  group('distance formatting', () {
    test('uses meters below one kilometer', () {
      expect(formatDistanceAway(500), '500 m away');
      expect(formatDistanceAway(850), '850 m away');
      expect(formatDistanceAway(12), '10 m away');
      expect(formatDistanceAway(994), '990 m away');
      expect(formatDistanceAway(995), '990 m away');
      expect(formatDistanceAway(999.9), '990 m away');
    });

    test('avoids a misleading zero for very short distances', () {
      expect(formatDistanceAway(0), 'Under 10 m away');
      expect(formatDistanceAway(4.9), 'Under 10 m away');
    });

    test('uses one decimal for kilometers below 10 km', () {
      expect(formatDistanceAway(1000), '1.0 km away');
      expect(formatDistanceAway(1200), '1.2 km away');
      expect(formatDistanceAway(1499), '1.5 km away');
    });

    test('rounds to whole kilometers at 10 km and above', () {
      expect(formatDistanceAway(10000), '10 km away');
      expect(formatDistanceAway(12345), '12 km away');
    });

    test('returns null for invalid distances', () {
      expect(formatDistanceAway(null), isNull);
      expect(formatDistanceAway(-1), isNull);
      expect(formatDistanceAway(double.nan), isNull);
      expect(formatDistanceAway(double.infinity), isNull);
    });
  });
}
