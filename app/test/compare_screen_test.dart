import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/screens/compare_screen.dart';
import 'package:tuklas_lokal/services/compare_store.dart';
import 'package:tuklas_lokal/services/device_location_service.dart';
import 'package:tuklas_lokal/services/location_store.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';
import 'package:tuklas_lokal/widgets/place_photo.dart';

import 'support/favorites_fakes.dart';
import 'support/image_fakes.dart';
import 'support/location_fakes.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

String _detailsBody(
  String id, {
  String? name = 'Details name',
  String? address = 'Tagaytay, 4120 Cavite, Philippines',
  String? description = 'A place worth visiting.',
  String? openingHours = 'Daily 6 AM - 6 PM',
  String? website = 'https://example.test/place',
  String? imageUrl,
}) {
  return jsonEncode(<String, Object?>{
    'place': <String, Object?>{
      'provider_place_id': 'details-$id',
      'name': name,
      'app_category': 'nature',
      'address': address,
      'latitude': 14.12474240750571,
      'longitude': 120.99860296217632,
      'website': website,
      'opening_hours': openingHours,
      'description': description,
      'image': imageUrl == null
          ? null
          : <String, Object?>{
              'url': imageUrl,
              'attribution': '© OpenStreetMap contributors',
              'source_url': 'https://www.openstreetmap.org/copyright',
            },
    },
    'area': 'Tagaytay City',
    'attribution': <String>[
      '© OpenStreetMap contributors',
      'Powered by Geoapify',
    ],
  });
}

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
  CompareStore store,
  BackendApiClient client, {
  VoidCallback? onBrowseDiscover,
  LocationStore? locationStore,
  PlaceImageProviderBuilder? imageProviderBuilder,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: CompareScreen(
      compareStore: store,
      onBrowseDiscover: onBrowseDiscover ?? () {},
      locationStore: locationStore,
      apiClient: client,
      imageProviderBuilder: imageProviderBuilder,
    ),
  );
}

CompareStore _storeWith(List<String> ids) {
  final store = CompareStore();
  final names = <String>['Picnic Grove', 'People\'s Park', 'Sky Ranch'];
  for (var i = 0; i < ids.length; i++) {
    store.add(
      testPlace(
        providerPlaceId: ids[i],
        name: i < names.length ? names[i] : ids[i],
      ),
    );
  }
  return store;
}

void main() {
  testWidgets('shows an empty explanation when nothing is selected', (
    tester,
  ) async {
    final store = CompareStore();
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    expect(find.text('Nothing to compare yet'), findsOneWidget);
    expect(
      find.textContaining('Select places from Discover results'),
      findsOneWidget,
    );
    expect(find.textContaining('two or three places'), findsOneWidget);
    expect(find.byKey(const Key('compare-browse-discover')), findsOneWidget);
  });

  testWidgets('empty state opens Discover through its action', (tester) async {
    final store = CompareStore();
    addTearDown(store.dispose);
    var openedDiscover = 0;

    await tester.pumpWidget(
      _app(
        store,
        _client((_) async => http.Response('', 500)),
        onBrowseDiscover: () => openedDiscover++,
      ),
    );

    await tester.tap(find.byKey(const Key('compare-browse-discover')));

    expect(openedDiscover, 1);
  });

  testWidgets(
    'shows one selected place and asks for another without fetching',
    (tester) async {
      final store = _storeWith(<String>['place-1']);
      addTearDown(store.dispose);
      var requests = 0;

      await tester.pumpWidget(
        _app(
          store,
          _client((_) async {
            requests++;
            return http.Response('', 500);
          }),
        ),
      );

      expect(find.text('Compare (1/3)'), findsOneWidget);
      expect(find.text('1 place selected'), findsOneWidget);
      expect(find.text('Picnic Grove'), findsOneWidget);
      expect(find.text('One more place needed'), findsOneWidget);
      expect(find.textContaining('at least one more place'), findsOneWidget);
      expect(requests, 0);
    },
  );

  testWidgets('compares two places with cached Details and honest gaps', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);
    final paths = <String>[];

    await tester.pumpWidget(
      _app(
        store,
        _client((request) async {
          paths.add(request.url.path);
          final id = request.url.pathSegments.last;
          if (id == 'place-2') {
            return http.Response(
              _detailsBody(
                id,
                name: 'People\'s Park',
                description: null,
                openingHours: null,
                website: null,
              ),
              200,
              headers: _jsonHeaders,
            );
          }
          return http.Response(
            _detailsBody(
              id,
              description: 'A hillside park with Taal Lake views.',
              openingHours: 'Daily 6 AM - 6 PM',
              website: 'https://example.test/picnic',
            ),
            200,
            headers: _jsonHeaders,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Compare (2/3)'), findsOneWidget);
    expect(find.text('2 places selected'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text("People's Park"), findsOneWidget);
    expect(find.text('ADDRESS'), findsNWidgets(2));
    expect(find.text('DESCRIPTION'), findsNWidgets(2));
    expect(find.text('OPENING HOURS'), findsNWidgets(2));
    expect(find.text('WEBSITE'), findsNWidgets(2));
    expect(find.text('COORDINATES'), findsNWidgets(2));
    expect(find.text('A hillside park with Taal Lake views.'), findsOneWidget);
    expect(find.text('Daily 6 AM - 6 PM'), findsOneWidget);
    expect(find.text('https://example.test/picnic'), findsOneWidget);
    expect(find.text('Not available'), findsNWidgets(3));
    expect(paths, <String>['/api/v1/places/place-1', '/api/v1/places/place-2']);
  });

  testWidgets('compares three places and keeps each original provider id', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2', 'place-3']);
    addTearDown(store.dispose);
    final paths = <String>[];

    await tester.pumpWidget(
      _app(
        store,
        _client((request) async {
          paths.add(request.url.path);
          return http.Response(
            _detailsBody(request.url.pathSegments.last),
            200,
            headers: _jsonHeaders,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Compare (3/3)'), findsOneWidget);
    expect(find.text('3 places selected'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text("People's Park"), findsOneWidget);
    expect(find.text('Sky Ranch'), findsOneWidget);
    expect(paths.toSet(), <String>{
      '/api/v1/places/place-1',
      '/api/v1/places/place-2',
      '/api/v1/places/place-3',
    });
    expect(paths.length, 3);
  });

  testWidgets('shows each column image and an honest placeholder', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client((request) async {
          final id = request.url.pathSegments.last;
          return http.Response(
            _detailsBody(
              id,
              imageUrl: id == 'place-1'
                  ? 'https://upload.wikimedia.org/wikipedia/commons/place.jpg'
                  : null,
            ),
            200,
            headers: _jsonHeaders,
          );
        }),
        imageProviderBuilder: (_) => MemoryImage(transparentImageBytes),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(PlacePhoto.imageKey), findsOneWidget);
    expect(find.byKey(PlacePhoto.placeholderKey), findsOneWidget);
    expect(find.byKey(PlacePhoto.attributionKey), findsOneWidget);
    expect(
      find.text('Image source: © OpenStreetMap contributors'),
      findsOneWidget,
    );
    expect(find.byKey(PlacePhoto.sourceKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a Compare image fallback without breaking the columns', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client(
          (request) async => http.Response(
            _detailsBody(
              request.url.pathSegments.last,
              imageUrl: 'https://example.test/place.jpg',
            ),
            200,
            headers: _jsonHeaders,
          ),
        ),
        imageProviderBuilder: (_) => FailingTestImageProvider(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(PlacePhoto.errorKey), findsNWidgets(2));
    expect(find.text('Photo unavailable'), findsNWidgets(2));
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text("People's Park"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows Details loading and then the loaded values', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);
    final pending = Completer<http.Response>();

    await tester.pumpWidget(
      _app(
        store,
        _client((request) {
          if (request.url.path.endsWith('place-1')) {
            return pending.future;
          }
          return Future<http.Response>.value(
            http.Response(
              _detailsBody(request.url.pathSegments.last),
              200,
              headers: _jsonHeaders,
            ),
          );
        }),
      ),
    );
    await tester.pump();

    expect(find.text('Loading details...'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Loading...'), findsNWidgets(3));

    pending.complete(
      http.Response(
        _detailsBody('place-1', description: 'Loaded after waiting.'),
        200,
        headers: _jsonHeaders,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Loading details...'), findsNothing);
    expect(find.text('Loaded after waiting.'), findsOneWidget);
  });

  testWidgets('shows a Details error and retries only that place', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1']);
    addTearDown(store.dispose);
    var attempts = 0;

    await tester.pumpWidget(
      _app(
        store,
        _client((request) async {
          attempts++;
          if (request.url.path.endsWith('place-1') && attempts == 1) {
            return http.Response(
              jsonEncode(<String, Object?>{
                'error': <String, Object?>{
                  'code': 'provider_error',
                  'message': 'Place details are temporarily unavailable.',
                },
              }),
              502,
              headers: _jsonHeaders,
            );
          }
          return http.Response(
            _detailsBody(
              request.url.pathSegments.last,
              description: request.url.path.endsWith('place-1')
                  ? 'Recovered details.'
                  : 'Second details.',
            ),
            200,
            headers: _jsonHeaders,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    // A single place does not fetch Details, so add a second to trigger loading.
    final second = testPlace(providerPlaceId: 'place-2', name: 'Second');
    store.add(second);
    await tester.pumpAndSettle();

    expect(find.text('Details unavailable'), findsOneWidget);
    expect(find.text('Unavailable'), findsNWidgets(3));
    expect(find.text('Second details.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('compare-retry-place-1')));
    await tester.pumpAndSettle();

    expect(find.text('Details unavailable'), findsNothing);
    expect(find.text('Recovered details.'), findsOneWidget);
    expect(attempts, 3);
  });

  testWidgets('removing a place updates the shared selection', (tester) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client(
          (request) async => http.Response(
            _detailsBody(request.url.pathSegments.last),
            200,
            headers: _jsonHeaders,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('compare-remove-place-1')));
    await tester.pumpAndSettle();

    expect(store.count, 1);
    expect(store.isSelected('place-1'), isFalse);
    expect(find.text('1 place selected'), findsOneWidget);
    expect(find.text('One more place needed'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsNothing);
  });

  testWidgets('clear all returns to the empty state', (tester) async {
    final store = _storeWith(<String>['place-1', 'place-2', 'place-3']);
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client(
          (request) async => http.Response(
            _detailsBody(request.url.pathSegments.last),
            200,
            headers: _jsonHeaders,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('compare-clear-all')));
    await tester.pumpAndSettle();

    expect(store.isEmpty, isTrue);
    expect(find.text('Nothing to compare yet'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsNothing);
  });

  testWidgets('three-place comparison lays out without overflow on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = _storeWith(<String>['place-1', 'place-2', 'place-3']);
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client(
          (request) async => http.Response(
            _detailsBody(
              request.url.pathSegments.last,
              imageUrl: 'https://example.test/place.jpg',
            ),
            200,
            headers: _jsonHeaders,
          ),
        ),
        imageProviderBuilder: (_) => MemoryImage(transparentImageBytes),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(tester.takeException(), isNull);
    expect(find.text('3 places selected'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.byKey(PlacePhoto.imageKey), findsNWidgets(3));
  });

  testWidgets('shows the same straight-line distance for each place', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);
    final service = FakeDeviceLocationService()
      ..position = const DeviceLocation(
        latitude: 14.1202458,
        longitude: 120.99860296217632,
      );
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    await locationStore.requestLocation();
    final paths = <String>[];

    await tester.pumpWidget(
      _app(
        store,
        _client((request) async {
          paths.add(request.url.path);
          return http.Response(
            _detailsBody(request.url.pathSegments.last),
            200,
            headers: _jsonHeaders,
          );
        }),
        locationStore: locationStore,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('DISTANCE'), findsNWidgets(2));
    expect(find.text('500 m away'), findsNWidgets(2));
    expect(paths.length, 2);

    service.position = const DeviceLocation(
      latitude: 14.1337356,
      longitude: 120.99860296217632,
    );
    await locationStore.requestLocation();
    await tester.pumpAndSettle();

    expect(find.text('500 m away'), findsNothing);
    expect(find.text('1.0 km away'), findsNWidgets(2));
    expect(paths.length, 2);
  });

  testWidgets('shows Location unavailable when no location is available', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);
    final locationStore = LocationStore(FakeDeviceLocationService());
    addTearDown(locationStore.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client(
          (request) async => http.Response(
            _detailsBody(request.url.pathSegments.last),
            200,
            headers: _jsonHeaders,
          ),
        ),
        locationStore: locationStore,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Location unavailable'), findsNWidgets(2));
  });

  testWidgets('opens Place Details with the saved id and keeps the selection', (
    tester,
  ) async {
    final store = _storeWith(<String>['place-1', 'place-2']);
    addTearDown(store.dispose);
    final paths = <String>[];

    await tester.pumpWidget(
      _app(
        store,
        _client((request) async {
          paths.add(request.url.path);
          return http.Response(
            _detailsBody(request.url.pathSegments.last),
            200,
            headers: _jsonHeaders,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('compare-details-place-1')));
    await tester.pumpAndSettle();

    expect(find.text('Place details'), findsOneWidget);
    expect(paths.last, '/api/v1/places/place-1');

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('2 places selected'), findsOneWidget);
    expect(store.count, 2);
    expect(find.text('Picnic Grove'), findsOneWidget);
    // One Compare fetch plus one Details-screen fetch; returning does not refetch Compare data.
    expect(
      paths.where((String path) => path == '/api/v1/places/place-1').length,
      2,
    );
  });
}
