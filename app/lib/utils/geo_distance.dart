import 'dart:math' as math;

import 'map_coordinates.dart';

/// Mean Earth radius in meters (IUGG), used by the haversine formula.
const double earthRadiusMeters = 6371008.8;

/// Straight-line great-circle distance between two WGS84 coordinates, in meters.
///
/// Returns `null` when either coordinate is missing, non-finite, or outside WGS84 ranges. This is
/// a geographic distance only; it is never a walking, driving, or route distance.
double? straightLineDistanceMeters({
  required double? fromLatitude,
  required double? fromLongitude,
  required double? toLatitude,
  required double? toLongitude,
}) {
  if (fromLatitude == null ||
      fromLongitude == null ||
      toLatitude == null ||
      toLongitude == null ||
      !hasValidCoordinates(fromLatitude, fromLongitude) ||
      !hasValidCoordinates(toLatitude, toLongitude)) {
    return null;
  }

  final double lat1 = _radians(fromLatitude);
  final double lat2 = _radians(toLatitude);
  final double deltaLat = _radians(toLatitude - fromLatitude);
  final double deltaLon = _radians(toLongitude - fromLongitude);

  final double sinLat = math.sin(deltaLat / 2);
  final double sinLon = math.sin(deltaLon / 2);
  final double a =
      sinLat * sinLat + math.cos(lat1) * math.cos(lat2) * sinLon * sinLon;
  final double clamped = a.clamp(0.0, 1.0).toDouble();
  final double c = 2 * math.atan2(math.sqrt(clamped), math.sqrt(1 - clamped));
  return earthRadiusMeters * c;
}

/// Formats a straight-line distance for display.
///
/// Meters are rounded to 10 m below 1 km. Distances under 10 m avoid a misleading zero. Kilometers
/// use one decimal below 10 km and whole kilometers above that. Returns `null` for an invalid
/// distance so callers can show an honest unavailable state.
String? formatDistanceAway(double? meters) {
  if (meters == null || !meters.isFinite || meters < 0) {
    return null;
  }
  if (meters < 10) {
    return 'Under 10 m away';
  }
  // A centimeter tolerance keeps a computed 999.999… m (an exact 1 km fixture) in kilometers
  // despite floating-point error, while genuine sub-kilometer values still use meters.
  if (meters < 999.99) {
    // Rounding 995 m would produce 1000 m; cap it so the meter format never displays 1 km.
    final int rounded = math.min((meters / 10).round() * 10, 990);
    return '$rounded m away';
  }

  final double kilometers = meters / 1000;
  if (kilometers < 10) {
    return '${kilometers.toStringAsFixed(1)} km away';
  }
  return '${kilometers.round()} km away';
}

double _radians(double degrees) => degrees * math.pi / 180;
