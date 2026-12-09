import 'dart:async';
import 'dart:convert';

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
import 'package:tuklas_lokal/widgets/place_map.dart';
import 'package:tuklas_lokal/widgets/place_photo.dart';

import 'support/image_fakes.dart';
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

const _imageBody = '''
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
    "description": "A hillside park with views of Taal Lake.",
    "image": {
      "url": "https://upload.wikimedia.org/wikipedia/commons/picnic-grove.jpg",
      "provider": "wikimedia_commons",
      "attribution": "Jane Doe",
      "source_url": "https://commons.wikimedia.org/wiki/File:Picnic_Grove.jpg",
      "license_name": "CC BY-SA 4.0",
      "license_url": "https://creativecommons.org/licenses/by-sa/4.0/"
    }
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

const _routeBody = '''
{
  "profile": "walking",
  "distance_meters": 4820.5,
  "duration_seconds": 915.2,
  "geometry": {
    "type": "LineString",
    "coordinates": [
      [120.9986, 14.1202],
      [120.9971, 14.1218],
      [120.998603, 14.124742]
    ]
  },
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _noRouteBody = '''
{"error":{"code":"no_results","message":"No route could be found for this travel profile."}}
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
  MapTileConfig mapConfig = const MapTileConfig(apiKey: 'test-map-key'),
  LocationStore? locationStore,
  PlaceImageProviderBuilder? imageProviderBuilder,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: PlaceDetailsScreen(
      providerPlaceId: 'place-picnic-grove',
      apiClient: client,
      locationStore: locationStore,
      mapConfig: mapConfig,
      mapTileProvider: TestTileProvider(),
      imageProviderBuilder: imageProviderBuilder,
    ),
  );
}

PlaceImageProviderBuilder _successImageProvider() {
  return (_) => MemoryImage(transparentImageBytes);
}

Future<void> _chooseRoute(
  WidgetTester tester,
  Key profileKey, {
  bool settle = true,
}) async {
  final Finder action = find.byKey(const Key('details-route-action'));
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pumpAndSettle();
  expect(find.byKey(profileKey), findsOneWidget);
  await tester.tap(find.byKey(profileKey));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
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
    expect(find.textContaining('OpenStreetMap'), findsWidgets);
    expect(find.textContaining('Powered by Geoapify'), findsWidgets);
    expect(find.text('Not available'), findsNothing);
    expect(find.byKey(PlacePhoto.placeholderKey), findsOneWidget);
    expect(find.byKey(PlacePhoto.imageKey), findsNothing);
  });

  testWidgets('shows a provider image with visible attribution and source', (
    tester,
  ) async {
    final client = _client(
      (_) async => http.Response(_imageBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(
      _app(client, imageProviderBuilder: _successImageProvider()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(PlacePhoto.imageKey), findsOneWidget);
    expect(find.byKey(PlacePhoto.placeholderKey), findsNothing);
    expect(find.byKey(PlacePhoto.attributionKey), findsOneWidget);
    expect(
      find.text('Image source: Wikimedia Commons · Jane Doe'),
      findsOneWidget,
    );
    expect(find.byKey(PlacePhoto.licenseKey), findsOneWidget);
    expect(find.text('License: CC BY-SA 4.0'), findsOneWidget);
    expect(find.byKey(PlacePhoto.licenseUrlKey), findsOneWidget);
    expect(
      find.textContaining('https://creativecommons.org/licenses/by-sa/4.0/'),
      findsOneWidget,
    );
    expect(find.byKey(PlacePhoto.sourceKey), findsOneWidget);
    expect(
      find.textContaining('https://commons.wikimedia.org/wiki/File:Picnic_Grove.jpg'),
      findsOneWidget,
    );
  });

  testWidgets('shows an image loading state, then a failure fallback', (
    tester,
  ) async {
    final details = Completer<http.Response>();
    final client = _client((_) => details.future);

    await tester.pumpWidget(
      _app(client, imageProviderBuilder: (_) => PendingImageProvider()),
    );
    details.complete(http.Response(_imageBody, 200, headers: _jsonHeaders));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(PlacePhoto.loadingKey), findsOneWidget);
    expect(find.text('Loading photo...'), findsOneWidget);

    await tester.pumpWidget(
      _app(
        _client(
          (_) async => http.Response(_imageBody, 200, headers: _jsonHeaders),
        ),
        imageProviderBuilder: (_) => FailingTestImageProvider(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(PlacePhoto.errorKey), findsOneWidget);
    expect(find.text('Photo unavailable'), findsOneWidget);
  });

  testWidgets('keeps the existing Details layout with an image', (
    tester,
  ) async {
    final client = _client(
      (_) async => http.Response(_imageBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(
      _app(client, imageProviderBuilder: _successImageProvider()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.byKey(const Key('details-map')), findsOneWidget);
    expect(find.text('Mo-Su 08:00-17:00'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsWidgets);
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
    expect(find.textContaining('OpenStreetMap'), findsWidgets);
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

    expect(find.text('Straight-line distance'), findsOneWidget);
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

  testWidgets('does not request location or a route until explicitly chosen', (
    tester,
  ) async {
    final service = FakeDeviceLocationService();
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    var routeCalls = 0;
    final client = _client((request) async {
      if (request.method == 'POST') {
        routeCalls++;
        return http.Response(_routeBody, 200, headers: _jsonHeaders);
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();

    expect(routeCalls, 0);
    expect(service.serviceChecks, 0);
    expect(service.permissionChecks, 0);
    expect(service.positionRequests, 0);

    await _chooseRoute(tester, const Key('route-profile-walking'));

    expect(routeCalls, 1);
    expect(service.positionRequests, 1);
    expect(find.byKey(const Key('route-profile-label')), findsOneWidget);
    expect(find.text('Walking route'), findsOneWidget);
    expect(find.text('4.8 km'), findsOneWidget);
    expect(find.text('15 min'), findsOneWidget);
    final PlaceMap mapWidget = tester.widget<PlaceMap>(
      find.byKey(const Key('details-map')),
    );
    expect(mapWidget.routePoints, hasLength(3));
    expect(mapWidget.routeOrigin, isNotNull);
    await tester.ensureVisible(find.byKey(const Key('details-map')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('route-origin-marker')), findsOneWidget);
    expect(find.byKey(const Key('route-destination-marker')), findsOneWidget);
    expect(find.byType(PolylineLayer<Object>), findsOneWidget);
  });

  testWidgets('uses the selected driving profile in the route request', (
    tester,
  ) async {
    final service = FakeDeviceLocationService();
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    Map<String, dynamic>? requestBody;
    final client = _client((request) async {
      if (request.method == 'POST') {
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          _routeBody.replaceFirst('"walking"', '"driving"'),
          200,
          headers: _jsonHeaders,
        );
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-driving'));

    expect(requestBody?['profile'], 'driving');
    expect(requestBody?['origin'], isA<Map<String, dynamic>>());
    expect(requestBody?['destination'], isA<Map<String, dynamic>>());
    expect(find.text('Driving route'), findsOneWidget);
  });

  testWidgets('shows route loading and ignores a cancelled stale response', (
    tester,
  ) async {
    final service = FakeDeviceLocationService();
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    final pendingRoute = Completer<http.Response>();
    var routeCalls = 0;
    final client = _client((request) async {
      if (request.method == 'POST') {
        routeCalls++;
        return pendingRoute.future;
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(
      tester,
      const Key('route-profile-walking'),
      settle: false,
    );

    expect(find.byKey(const Key('route-loading')), findsOneWidget);
    expect(find.text('Loading walking route...'), findsOneWidget);
    expect(routeCalls, 1);
    expect(find.byKey(const Key('details-route-action')), findsNothing);

    await tester.tap(find.byKey(const Key('route-cancel')));
    await tester.pump();
    pendingRoute.complete(
      http.Response(_routeBody, 200, headers: _jsonHeaders),
    );
    await tester.pumpAndSettle();

    expect(routeCalls, 1);
    expect(find.byKey(const Key('route-profile-label')), findsNothing);
    expect(find.byKey(const Key('route-error')), findsNothing);
    expect(find.byType(PolylineLayer<Object>), findsNothing);
    expect(find.byKey(const Key('details-route-action')), findsOneWidget);
  });

  testWidgets(
    'handles denied location permission without calling the backend',
    (tester) async {
      final service = FakeDeviceLocationService()
        ..permission = DeviceLocationPermission.denied
        ..requestResult = DeviceLocationPermission.denied;
      final locationStore = LocationStore(service);
      addTearDown(locationStore.dispose);
      var routeCalls = 0;
      final client = _client((request) async {
        if (request.method == 'POST') {
          routeCalls++;
        }
        return http.Response(_fullBody, 200, headers: _jsonHeaders);
      });

      await tester.pumpWidget(_app(client, locationStore: locationStore));
      await tester.pumpAndSettle();
      await _chooseRoute(tester, const Key('route-profile-walking'));

      expect(routeCalls, 0);
      expect(
        find.textContaining('Location permission is needed'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('route-retry')), findsOneWidget);
      expect(find.byType(PolylineLayer<Object>), findsNothing);
    },
  );

  testWidgets(
    'offers app settings when location permission is permanently denied',
    (tester) async {
      final service = FakeDeviceLocationService()
        ..permission = DeviceLocationPermission.permanentlyDenied;
      final locationStore = LocationStore(service);
      addTearDown(locationStore.dispose);
      final client = _client((request) async {
        if (request.method == 'POST') {
          fail('A route request must not be sent without permission.');
        }
        return http.Response(_fullBody, 200, headers: _jsonHeaders);
      });

      await tester.pumpWidget(_app(client, locationStore: locationStore));
      await tester.pumpAndSettle();
      await _chooseRoute(tester, const Key('route-profile-walking'));

      final Finder settings = find.byKey(const Key('route-open-app-settings'));
      expect(settings, findsOneWidget);
      await tester.ensureVisible(settings);
      await tester.pumpAndSettle();
      await tester.tap(settings);
      await tester.pumpAndSettle();

      expect(service.appSettingsOpens, 1);
      expect(find.byType(PolylineLayer<Object>), findsNothing);
    },
  );

  testWidgets('handles disabled location services with a settings action', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()..serviceEnabled = false;
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    final client = _client((request) async {
      if (request.method == 'POST') {
        fail('A route request must not be sent without a location.');
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-walking'));

    expect(
      find.textContaining('Location services are turned off'),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('route-open-location-settings')),
      findsOneWidget,
    );
    expect(service.locationSettingsOpens, 0);
  });

  testWidgets('handles an invalid current position without a route call', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()
      ..position = const DeviceLocation(latitude: 91, longitude: 120.9);
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    var routeCalls = 0;
    final client = _client((request) async {
      if (request.method == 'POST') {
        routeCalls++;
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-walking'));

    expect(routeCalls, 0);
    expect(
      find.textContaining('current location is not available'),
      findsOneWidget,
    );
    expect(find.byType(PolylineLayer<Object>), findsNothing);
  });

  testWidgets('shows no-route, then retries successfully', (tester) async {
    final service = FakeDeviceLocationService();
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    var routeCalls = 0;
    final client = _client((request) async {
      if (request.method == 'POST') {
        routeCalls++;
        return http.Response(
          routeCalls == 1 ? _noRouteBody : _routeBody,
          routeCalls == 1 ? 404 : 200,
          headers: _jsonHeaders,
        );
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-walking'));

    expect(find.textContaining('No walking route was found'), findsOneWidget);
    expect(find.byKey(const Key('route-retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('route-retry')));
    await tester.pumpAndSettle();

    expect(routeCalls, 2);
    expect(find.text('Walking route'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('details-map')));
    await tester.pumpAndSettle();
    expect(find.byType(PolylineLayer<Object>), findsOneWidget);
  });

  testWidgets('shows a recoverable route provider error, then retries', (
    tester,
  ) async {
    final service = FakeDeviceLocationService();
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    var routeCalls = 0;
    final client = _client((request) async {
      if (request.method == 'POST') {
        routeCalls++;
        if (routeCalls == 1) {
          return http.Response(
            '{"error":{"code":"provider_error",'
            '"message":"Route calculation is temporarily unavailable."}}',
            502,
            headers: _jsonHeaders,
          );
        }
        return http.Response(_routeBody, 200, headers: _jsonHeaders);
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-walking'));

    expect(find.byKey(const Key('route-error')), findsOneWidget);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('route-retry')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('route-retry')));
    await tester.pumpAndSettle();

    expect(routeCalls, 2);
    expect(find.text('Walking route'), findsOneWidget);
    expect(find.byKey(const Key('route-error')), findsNothing);
  });

  testWidgets('keeps route and straight-line distances distinct', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()
      ..position = const DeviceLocation(
        latitude: 14.1202458,
        longitude: 120.99860296217632,
      );
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    final client = _client((request) async {
      if (request.method == 'POST') {
        return http.Response(_routeBody, 200, headers: _jsonHeaders);
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-walking'));

    expect(find.text('Straight-line distance'), findsOneWidget);
    expect(find.text('500 m away'), findsOneWidget);
    expect(find.text('Route distance'), findsOneWidget);
    expect(find.text('4.8 km'), findsOneWidget);
    expect(find.text('Estimated time'), findsOneWidget);
    expect(find.text('15 min'), findsOneWidget);
    expect(
      find.textContaining('not the straight-line distance'),
      findsOneWidget,
    );
  });

  testWidgets('clears a route and its map overlay', (tester) async {
    final service = FakeDeviceLocationService();
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    final client = _client((request) async {
      if (request.method == 'POST') {
        return http.Response(_routeBody, 200, headers: _jsonHeaders);
      }
      return http.Response(_fullBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.pumpAndSettle();
    await _chooseRoute(tester, const Key('route-profile-walking'));
    await tester.ensureVisible(find.byKey(const Key('details-map')));
    await tester.pumpAndSettle();
    expect(find.byType(PolylineLayer<Object>), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('route-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('route-clear')));
    await tester.pumpAndSettle();

    expect(find.byType(PolylineLayer<Object>), findsNothing);
    expect(find.byKey(const Key('details-route-action')), findsOneWidget);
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
