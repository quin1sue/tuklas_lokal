import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/config/map_tile_config.dart';
import 'package:tuklas_lokal/utils/map_coordinates.dart';

void main() {
  test('map key is optional at startup and whitespace means missing', () {
    expect(const MapTileConfig(apiKey: '').isConfigured, isFalse);
    expect(const MapTileConfig(apiKey: '   ').isConfigured, isFalse);
    expect(const MapTileConfig(apiKey: ' key-value ').apiKey, 'key-value');
    expect(const MapTileConfig(apiKey: 'key-value').isConfigured, isTrue);
  });

  test('uses the verified Geoapify osm-carto tile contract', () {
    expect(
      MapTileConfig.tileUrlTemplate,
      'https://maps.geoapify.com/v1/tile/osm-carto/{z}/{x}/{y}.png'
      '?apiKey={apiKey}',
    );
    expect(MapTileConfig.attributionText, contains('Powered by Geoapify'));
    expect(
      MapTileConfig.attributionText,
      contains('OpenStreetMap contributors'),
    );
    expect(MapTileConfig.missingKeyMessage, contains('GEOAPIFY_MAP_API_KEY'));
  });

  test('accepts only finite WGS84 coordinates', () {
    expect(hasValidMapCoordinates(14.124742, 120.998603), isTrue);
    expect(hasValidMapCoordinates(-90, -180), isTrue);
    expect(hasValidMapCoordinates(90, 180), isTrue);
    expect(hasValidMapCoordinates(91, 120.9), isFalse);
    expect(hasValidMapCoordinates(-91, 120.9), isFalse);
    expect(hasValidMapCoordinates(14.12, 181), isFalse);
    expect(hasValidMapCoordinates(double.nan, 120.9), isFalse);
    expect(hasValidMapCoordinates(14.12, double.infinity), isFalse);
  });
}
