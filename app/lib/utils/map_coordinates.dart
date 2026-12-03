/// Whether a WGS84 coordinate is finite and within valid latitude/longitude ranges.
///
/// This is a client-side guard only. It does not replace the backend's Tagaytay scope check and it
/// never changes or estimates a provider or device coordinate.
bool hasValidCoordinates(double latitude, double longitude) {
  return latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;
}

/// Whether a WGS84 coordinate can be placed safely on a map.
///
/// Kept as the map-specific name used by the existing map code; validation is shared with device
/// location and distance calculations.
bool hasValidMapCoordinates(double latitude, double longitude) {
  return hasValidCoordinates(latitude, longitude);
}
