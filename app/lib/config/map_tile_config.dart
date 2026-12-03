/// Configuration for the public Geoapify raster map-tile key.
///
/// This key is intentionally client-side and is therefore extractable from the app. It must be a
/// separate Geoapify project key from the private Places key used by the FastAPI backend. The app
/// never reads or logs the backend key.
///
/// Configure it at build/run time:
///
/// `flutter run --dart-define=GEOAPIFY_MAP_API_KEY=<public-map-key>`
class MapTileConfig {
  const MapTileConfig({String? apiKey})
    : _apiKey = apiKey ?? _environmentApiKey;

  static const String apiKeyName = 'GEOAPIFY_MAP_API_KEY';
  static const String _environmentApiKey = String.fromEnvironment(apiKeyName);

  /// Geoapify's OSM Carto raster style. It is available up to zoom 20 and does not use the
  /// OpenMapTiles schema, so it requires Geoapify and OpenStreetMap attribution only.
  static const String tileUrlTemplate =
      'https://maps.geoapify.com/v1/tile/osm-carto/{z}/{x}/{y}.png'
      '?apiKey={apiKey}';

  static const String attributionText =
      'Powered by Geoapify · © OpenStreetMap contributors';

  static const String missingKeyMessage =
      'Map tiles are not configured. Run the app with '
      '--dart-define=GEOAPIFY_MAP_API_KEY=<your Geoapify map key>.';

  final String? _apiKey;

  /// The trimmed public map key, or null when it was not supplied.
  ///
  /// Callers must not write this value to logs, analytics, error messages, or UI.
  String? get apiKey {
    final String? raw = _apiKey?.trim();
    return raw == null || raw.isEmpty ? null : raw;
  }

  bool get isConfigured => apiKey != null;
}
