import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/config/map_tile_config.dart';
import 'package:tuklas_lokal/screens/discover_screen.dart';
import 'package:tuklas_lokal/services/compare_store.dart';
import 'package:tuklas_lokal/services/favorites_store.dart';
import 'package:tuklas_lokal/services/location_store.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';

import 'support/favorites_fakes.dart';
import 'support/location_fakes.dart';
import 'support/map_fakes.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

const _searchBody = '''
{
  "places": [
    {
      "provider_place_id": "place-one",
      "name": "Picnic Grove",
      "app_category": "nature",
      "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
      "latitude": 14.12474240750571,
      "longitude": 120.99860296217632,
      "distance_meters": null
    },
    {
      "provider_place_id": "place-two",
      "name": "People's Park in the Sky",
      "app_category": "attractions",
      "address": "Tagaytay, Cavite, Philippines",
      "latitude": 14.142310,
      "longitude": 120.939270,
      "distance_meters": null
    },
    {
      "provider_place_id": "place-invalid",
      "name": "Invalid coordinates",
      "app_category": null,
      "address": null,
      "latitude": 91.0,
      "longitude": 120.9,
      "distance_meters": null
    }
  ],
  "count": 3,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _allInvalidBody = '''
{
  "places": [
    {
      "provider_place_id": "place-invalid",
      "name": "Invalid coordinates",
      "app_category": null,
      "address": null,
      "latitude": 91.0,
      "longitude": 120.9,
      "distance_meters": null
    }
  ],
  "count": 1,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _cafesBody = '''
{
  "places": [
    {
      "provider_place_id": "place-cafe",
      "name": "Cafe Tagaytay",
      "app_category": "cafes",
      "address": "Tagaytay, Cavite, Philippines",
      "latitude": 14.115,
      "longitude": 120.962,
      "distance_meters": null
    }
  ],
  "count": 1,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _detailsBody = '''
{
  "place": {
    "provider_place_id": "details-place-two",
    "name": "People's Park in the Sky",
    "app_category": "attractions",
    "address": "Tagaytay, Cavite, Philippines",
    "latitude": 14.142310,
    "longitude": 120.939270,
    "website": null,
    "opening_hours": null,
    "description": null
  },
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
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

BackendApiClient _searchClient({
  String body = _searchBody,
  Future<http.Response> Function(http.Request request)? onDetails,
}) {
  return _client((request) async {
    if (request.url.path == '/api/v1/places/search') {
      return http.Response(body, 200, headers: _jsonHeaders);
    }
    if (onDetails != null) {
      return onDetails(request);
    }
    return http.Response('{}', 404, headers: _jsonHeaders);
  });
}

Widget _app(
  BackendApiClient client, {
  MapTileConfig mapConfig = const MapTileConfig(apiKey: 'test-map-key'),
  FavoritesStore? favoritesStore,
  CompareStore? compareStore,
  LocationStore? locationStore,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: DiscoverScreen(
      apiClient: client,
      favoritesStore:
          favoritesStore ?? FavoritesStore(InMemoryFavoritesRepository()),
      compareStore: compareStore ?? CompareStore(),
      locationStore:
          locationStore ?? LocationStore(FakeDeviceLocationService()),
      mapConfig: mapConfig,
      mapTileProvider: TestTileProvider(),
    ),
  );
}

Future<void> _search(WidgetTester tester, String query) async {
  await tester.enterText(find.byKey(const Key('search-field')), query);
  await tester.pump();
  await tester.tap(find.byKey(const Key('search-submit')));
  await tester.pumpAndSettle();
}

Future<void> _showMap(WidgetTester tester) async {
  final Finder toggle = find.byKey(const Key('discover-view-map'));
  await tester.ensureVisible(toggle);
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('switches between list and map without losing search state', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_searchClient()));
    await _search(tester, 'Tagaytay');

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Picnic Grove'), findsOneWidget);

    await _showMap(tester);

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byKey(const Key('map-marker-place-one')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-place-two')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-place-invalid')), findsNothing);
    expect(find.byKey(const Key('map-selected-place')), findsOneWidget);
    expect(find.textContaining('1 result cannot'), findsOneWidget);
    expect(find.byKey(const Key('map-attribution')), findsOneWidget);

    await tester.tap(find.byKey(const Key('discover-view-list')));
    await tester.pumpAndSettle();

    expect(find.byType(FlutterMap), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('search-field')))
          .controller
          ?.text,
      'Tagaytay',
    );
    expect(find.text('Picnic Grove'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('People\'s Park in the Sky'), findsOneWidget);
  });

  testWidgets('a category updates both list and map without extra requests', (
    tester,
  ) async {
    var searchRequests = 0;
    Uri? lastSearch;
    final client = _client((request) async {
      if (request.url.path == '/api/v1/places/search') {
        searchRequests++;
        lastSearch = request.url;
        final bool cafes = request.url.queryParameters['category'] == 'cafes';
        return http.Response(
          cafes ? _cafesBody : _searchBody,
          200,
          headers: _jsonHeaders,
        );
      }
      return http.Response('{}', 404, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Tagaytay');
    await _showMap(tester);

    expect(find.byKey(const Key('map-marker-place-one')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-place-two')), findsOneWidget);
    expect(searchRequests, 1);

    await tester.tap(find.byKey(const Key('category-cafes')));
    await tester.pumpAndSettle();

    expect(searchRequests, 2);
    expect(lastSearch?.queryParameters, {
      'name': 'Tagaytay',
      'category': 'cafes',
      'limit': '20',
    });
    expect(find.byKey(const Key('map-marker-place-cafe')), findsOneWidget);
    expect(find.byKey(const Key('map-marker-place-one')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const Key('map-selected-place')),
        matching: find.text('Cafe Tagaytay'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('discover-view-list')));
    await tester.pumpAndSettle();
    expect(searchRequests, 2);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Cafe Tagaytay'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsNothing);
  });

  testWidgets('tapping a marker selects its compact place card', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_searchClient()));
    await _search(tester, 'Tagaytay');
    await _showMap(tester);

    final Finder card = find.byKey(const Key('map-selected-place'));
    expect(
      find.descendant(of: card, matching: find.text('Picnic Grove')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('map-marker-place-two')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: card,
        matching: find.text('People\'s Park in the Sky'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('Picnic Grove')),
      findsNothing,
    );
  });

  testWidgets('opens Details for the selected marker and preserves map state', (
    tester,
  ) async {
    String? requestedDetailsPath;
    await tester.pumpWidget(
      _app(
        _searchClient(
          onDetails: (request) async {
            requestedDetailsPath = request.url.path;
            return http.Response(_detailsBody, 200, headers: _jsonHeaders);
          },
        ),
      ),
    );
    await _search(tester, 'Tagaytay');
    await _showMap(tester);

    await tester.tap(find.byKey(const Key('map-marker-place-two')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('map-open-details')));
    await tester.pumpAndSettle();

    expect(find.text('Place details'), findsOneWidget);
    expect(find.text('People\'s Park in the Sky'), findsOneWidget);
    expect(find.byKey(const Key('details-map')), findsOneWidget);
    expect(requestedDetailsPath, '/api/v1/places/place-two');

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byType(FlutterMap), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('map-selected-place')),
        matching: find.text('People\'s Park in the Sky'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('map mode lays out on a small Android phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(_searchClient()));
    await _search(tester, 'Tagaytay');
    await _showMap(tester);

    expect(tester.takeException(), isNull);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byKey(const Key('map-selected-place')), findsOneWidget);
  });

  testWidgets('shows an honest empty map state when no coordinates are valid', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_searchClient(body: _allInvalidBody)));
    await _search(tester, 'Tagaytay');
    await _showMap(tester);

    expect(find.text('No mappable places'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);

    await tester.tap(find.text('Show list'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid coordinates'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('explains a missing map key without exposing a key', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_searchClient(), mapConfig: const MapTileConfig(apiKey: '')),
    );
    await _search(tester, 'Tagaytay');
    await _showMap(tester);

    expect(find.byKey(const Key('map-key-missing')), findsOneWidget);
    expect(find.text('Map not configured'), findsOneWidget);
    expect(find.textContaining('GEOAPIFY_MAP_API_KEY'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
  });

  testWidgets('Favorites and Compare still work after returning to the list', (
    tester,
  ) async {
    final FavoritesStore favorites = FavoritesStore(
      InMemoryFavoritesRepository(),
    );
    addTearDown(favorites.dispose);
    await favorites.load();
    final CompareStore compare = CompareStore();
    addTearDown(compare.dispose);

    await tester.pumpWidget(
      _app(_searchClient(), favoritesStore: favorites, compareStore: compare),
    );
    await _search(tester, 'Tagaytay');
    await _showMap(tester);
    await tester.tap(find.byKey(const Key('discover-view-list')));
    await tester.pumpAndSettle();

    final Finder favorite = find.byKey(const Key('favorite-toggle-place-one'));
    await tester.ensureVisible(favorite);
    await tester.pumpAndSettle();
    await tester.tap(favorite);
    await tester.pumpAndSettle();
    expect(favorites.isFavorite('place-one'), isTrue);

    final Finder compareToggle = find.byKey(
      const Key('compare-toggle-place-one'),
    );
    await tester.ensureVisible(compareToggle);
    await tester.pumpAndSettle();
    await tester.tap(compareToggle);
    await tester.pumpAndSettle();
    expect(compare.isSelected('place-one'), isTrue);
  });
}
