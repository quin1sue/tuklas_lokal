import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:tuklas_lokal/config/map_tile_config.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';
import 'package:tuklas_lokal/widgets/place_map.dart';

import 'support/map_fakes.dart';

const MapTileConfig _config = MapTileConfig(apiKey: 'test-map-key');

PlaceSummary _place(
  String id,
  double latitude,
  double longitude, {
  String? name,
}) {
  return PlaceSummary(
    providerPlaceId: id,
    name: name ?? 'Place $id',
    latitude: latitude,
    longitude: longitude,
  );
}

Widget _app(PlaceMap map) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: Scaffold(body: SizedBox(height: 500, width: 400, child: map)),
  );
}

void main() {
  testWidgets('shows a clear configuration error when the map key is absent', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[_place('one', 14.12, 120.99)],
          config: const MapTileConfig(apiKey: '   '),
        ),
      ),
    );

    expect(find.byKey(const Key('map-key-missing')), findsOneWidget);
    expect(find.text('Map not configured'), findsOneWidget);
    expect(find.textContaining('GEOAPIFY_MAP_API_KEY'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('creates markers only for valid coordinates', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[
            _place('one', 14.124742, 120.998603),
            _place('two', 14.117534, 120.961956),
            _place('NaN', double.nan, 120.961956),
            _place('latitude-too-high', 91, 120.961956),
            _place('longitude-too-low', 14.12, -181),
          ],
          config: _config,
          tileProvider: TestTileProvider(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('map-marker-one')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-two')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-NaN')), findsNothing);
    expect(find.byKey(const Key('map-marker-latitude-too-high')), findsNothing);
    expect(find.byKey(const Key('map-marker-longitude-too-low')), findsNothing);

    final FlutterMap map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final FitCoordinates fit = map.options.initialCameraFit! as FitCoordinates;
    expect(fit.coordinates, hasLength(2));
    expect(fit.coordinates.first.latitude, closeTo(14.124742, 0.000001));
    expect(fit.coordinates.first.longitude, closeTo(120.998603, 0.000001));
    expect(fit.maxZoom, 16);
  });

  testWidgets('selects a place by tapping its marker', (tester) async {
    PlaceSummary? selected;
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[
            _place('one', 14.124742, 120.998603),
            _place('two', 14.117534, 120.961956),
          ],
          config: _config,
          selectedPlaceId: 'one',
          onPlaceSelected: (place) => selected = place,
          tileProvider: TestTileProvider(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const Key('map-marker-one')),
              matching: find.byType(Icon),
            ),
          )
          .size,
      46,
    );

    await tester.tap(find.byKey(const Key('map-marker-two')));
    await tester.pump();

    expect(selected?.providerPlaceId, 'two');
  });

  testWidgets('shows missing coordinates honestly without a map', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[
            _place('bad-latitude', 91, 120.99),
            _place('bad-longitude', 14.12, double.infinity),
          ],
          config: _config,
          tileProvider: TestTileProvider(),
        ),
      ),
    );

    expect(find.byKey(const Key('map-no-coordinates')), findsOneWidget);
    expect(find.text('No mappable places'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('reports detectable tile loading errors', (tester) async {
    // The failure is deliberately injected; the UI assertion is the behavior under test.
    final FlutterExceptionHandler? originalOnError = FlutterError.onError;
    FlutterError.onError = (_) {};
    addTearDown(() => FlutterError.onError = originalOnError);

    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[_place('one', 14.124742, 120.998603)],
          config: _config,
          tileProvider: FailingTileProvider(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('map-tile-error')), findsOneWidget);
    expect(find.textContaining('could not load'), findsOneWidget);
  });

  testWidgets('draws a real route with origin and destination markers', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[_place('one', 14.124742, 120.998603)],
          config: _config,
          selectedPlaceId: 'one',
          tileProvider: TestTileProvider(),
          routeOrigin: const LatLng(14.1202, 120.9986),
          routePoints: const <LatLng>[
            LatLng(14.1202, 120.9986),
            LatLng(14.1218, 120.9971),
            LatLng(14.124742, 120.998603),
          ],
          routeRevision: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('route-origin-marker')), findsOneWidget);
    expect(find.byKey(const Key('route-destination-marker')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-one')), findsNothing);
    final PolylineLayer<Object> layer = tester.widget<PolylineLayer<Object>>(
      find.byType(PolylineLayer<Object>),
    );
    expect(layer.polylines, hasLength(1));
    expect(layer.polylines.single.points, hasLength(3));

    final FlutterMap map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final FitCoordinates fit = map.options.initialCameraFit! as FitCoordinates;
    expect(fit.coordinates, hasLength(5));
  });

  testWidgets('ignores malformed route points rather than drawing a line', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[_place('one', 14.124742, 120.998603)],
          config: _config,
          tileProvider: TestTileProvider(),
          routePoints: const <LatLng>[
            LatLng(14.1202, 120.9986),
            LatLng(91, 120.9971),
          ],
          routeRevision: 1,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PolylineLayer<Object>), findsNothing);
    expect(find.byKey(const Key('map-marker-one')), findsOneWidget);
  });

  testWidgets('shows map and data-source attribution', (tester) async {
    await tester.pumpWidget(
      _app(
        PlaceMap(
          places: <PlaceSummary>[_place('one', 14.124742, 120.998603)],
          config: _config,
          tileProvider: TestTileProvider(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('map-attribution')), findsOneWidget);
    expect(find.textContaining('Powered by Geoapify'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap contributors'), findsOneWidget);
    expect(find.textContaining('test-map-key'), findsNothing);
  });
}
