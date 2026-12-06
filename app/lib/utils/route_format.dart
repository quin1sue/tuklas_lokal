import 'dart:math' as math;

/// Formats a provider-calculated route distance.
///
/// This is deliberately separate from [formatDistanceAway]: a route distance is not a straight-line
/// "away" estimate and must never be presented as one. Invalid values return `null`.
String? formatRouteDistance(double? meters) {
  if (meters == null || !meters.isFinite || meters < 0) {
    return null;
  }
  if (meters < 10) {
    return 'Under 10 m';
  }
  if (meters < 999.99) {
    final int rounded = math.min((meters / 10).round() * 10, 990);
    return '$rounded m';
  }

  final double kilometers = meters / 1000;
  if (kilometers < 10) {
    return '${kilometers.toStringAsFixed(1)} km';
  }
  return '${kilometers.round()} km';
}

/// Formats a provider-calculated route duration in seconds.
String? formatRouteDuration(double? seconds) {
  if (seconds == null || !seconds.isFinite || seconds < 0) {
    return null;
  }
  final int minutes = (seconds / 60).round();
  if (minutes < 1) {
    return 'Under 1 min';
  }
  if (minutes < 60) {
    return '$minutes min';
  }
  final int hours = minutes ~/ 60;
  final int remaining = minutes % 60;
  return remaining == 0 ? '$hours hr' : '$hours hr $remaining min';
}
