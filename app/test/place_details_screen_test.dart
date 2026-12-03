import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/config/map_tile_config.dart';
import 'package:tuklas_lokal/screens/place_details_screen.dart';
import 'package:tuklas_lokal/services/device_location_service.dart';
import 'package:tuklas_lokal/services/location_store.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';

import 'support/location_fakes.dart';
import 'support/map_fakes.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

const _fullBody = '''
{
  "place": {
    "provider_place_id": "details-id-different",
    "name": "Picnic Grove",
    "app_category": "nature",
    "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
    "latitude": 14.12474240750571,
    "longitude": 120.99860296217632,
    "website": "https://example.com/picnic-grove",
    "opening_hours": "Mo-Su 08:00-17:00",
    "description": "A hillside park with views of Taal Lake."
  },
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _nullFieldsBody = '''
{
  "place": {
    "provider_place_id": "details-id-different",
    "name": "Picnic Grove",
    "app_category": null,
    "address": null,
    "latitude": 14.12474240750571,
    "longitude": 120.99860296217632,
    "website": null,
    "opening_hours": null,
    "description": null
  },
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _errorBody = '''
{"error":{"code":"provider_error","message":"Place details are temporarily unavailable. Please try again."}}
''';

BackendApiClient _client(
  Future<http.Response> Function(http.Request request) handler,
) {
  return BackendApiClient(
    httpClient: MockClient(handler),
    baseUri: Uri.parse('http://backend.test'),
    timeout: const Duration(seconds: 1),
  );
}

Widget _app(
  BackendApiClient client, {
  MapTileConfig mapConfig = const MapTileConfig(),
  LocationStore? locationStore,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: PlaceDetailsScreen(
      providerPlaceId: 'place-picnic-grove',
      apiClient: client,
      locationStore: locationStore,
      mapConfig: mapConfig,
      mapTileProvider: TestTileProvider(),
    ),
  );
}

void main() {
  testWidgets('shows loading, then the full details response', (tester) async {
    final completer = Completer<http.Response>();
    final client = _client((_) => completer.future);

    await tester.pumpWidget(_app(client));
    await tester.pump();

    expect(find.text('Loading place details...'), findsOneWidget);

    completer.complete(http.Response(_fullBody, 200, headers: _jsonHeaders));
    await tester.pumpAndSettle();

    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text('Nature'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(
      find.text('A hillside park with views of Taal Lake.'),
      findsOneWidget,
    );
    expect(
      find.text('Picnic Grove, Tagaytay, 4120 Cavite, Philippines'),
      findsOneWidget,
    );
    expect(find.text('Mo-Su 08:00-17:00'), findsOneWidget);
    expect(find.text('https://example.com/picnic-grove'), findsOneWidget);
    expect(find.text('14.124742, 120.998603'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    expect(find.textContaining('Powered by Geoapify'), findsOneWidget);
    expect(find.text('Not available'), findsNothing);
  });

  testWidgets('treats missing optional fields as a success', (tester) async {
    final client = _client(
      (_) async => http.Response(_nullFieldsBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();

    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text('About'), findsNothing);
    expect(find.text('Not available'), findsNWidgets(3));
    expect(find.text('Could not load this place'), findsNothing);
    expect(find.byKey(const Key('details-retry')), findsNothing);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
  });

  testWidgets('shows a provider error, then retries successfully', (
    tester,
  ) async {
    var calls = 0;
    final client = _client((_) async {
      calls++;
      if (calls == 1) {
        return http.Response(_errorBody, 502, headers: _jsonHeaders);
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();

    expect(find.text('Could not load this place'), findsOneWidget);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(find.byKey(const Key('details-retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('details-retry')));
    await tester.pumpAndSettle();

    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text('Could not load this place'), findsNothing);
    expect(calls, 2);
  });

  testWidgets('centers the Details map on the provider coordinates', (
    tester,
  ) async {
    final client = _client(
      (_) async => http.Response(_fullBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(
      _app(client, mapConfig: const MapTileConfig(apiKey: 'test-map-key')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('details-map')), findsOneWidget);
    expect(
      find.byKey(const Key('map-marker-details-id-different')),
      findsOneWidget,
    );

    final FlutterMap map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final FitCoordinates fit = map.options.initialCameraFit! as FitCoordinates;
    expect(fit.coordinates, hasLength(1));
    expect(
      fit.coordinates.single.latitude,
      closeTo(14.12474240750571, 0.000001),
    );
    expect(
      fit.coordinates.single.longitude,
      closeTo(120.99860296217632, 0.000001),
    );
    expect(fit.maxZoom, 16);
    expect(find.byKey(const Key('map-attribution')), findsOneWidget);
  });

  testWidgets('shows an unavailable map for invalid provider coordinates', (
    tester,
  ) async {
    const invalidBody = '''
{
  "place": {
    "provider_place_id": "details-invalid",
    "name": "Invalid place",
    "app_category": null,
    "address": null,
    "latitude": 91.0,
    "longitude": 120.99860296217632,
    "website": null,
    "opening_hours": null,
    "description": null
  },
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';
    final client = _client(
      (_) async => http.Response(invalidBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(
      _app(client, mapConfig: const MapTileConfig(apiKey: 'test-map-key')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('map-no-coordinates')), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('shows a straight-line distance from the shared location', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()
      ..position = const DeviceLocation(
        latitude: 14.1202458,
        longitude: 120.99860296217632,
      );
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    await locationStore.requestLocation();

    await tester.pumpWidget(
      _app(
        _client(
          (_) async => http.Response(_fullBody, 200, headers: _jsonHeaders),
        ),
        locationStore: locationStore,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Distance'), findsOneWidget);
    expect(find.text('500 m away'), findsOneWidget);
  });

  testWidgets('updates the distance when the shared location changes', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()
      ..position = const DeviceLocation(
        latitude: 14.1202458,
        longitude: 120.99860296217632,
      );
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    await locationStore.requestLocation();

    await tester.pumpWidget(
      _app(
        _client(
          (_) async => http.Response(_fullBody, 200, headers: _jsonHeaders),
        ),
        locationStore: locationStore,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('500 m away'), findsOneWidget);

    service.position = const DeviceLocation(
      latitude: 14.1337356,
      longitude: 120.99860296217632,
    );
    await locationStore.requestLocation();
    await tester.pumpAndSettle();

    expect(find.text('500 m away'), findsNothing);
    expect(find.text('1.0 km away'), findsOneWidget);
  });

  testWidgets('shows a safe error for a malformed success response', (
    tester,
  ) async {
    final client = _client(
      (_) async => http.Response('not json', 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client));
    await tester.pumpAndSettle();

    expect(find.text('Could not load this place'), findsOneWidget);
    expect(find.textContaining('unexpected response'), findsOneWidget);
    expect(find.byKey(const Key('details-retry')), findsOneWidget);
  });
}
