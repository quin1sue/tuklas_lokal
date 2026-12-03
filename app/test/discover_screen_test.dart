import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/models/app_category.dart';
import 'package:tuklas_lokal/screens/discover_screen.dart';
import 'package:tuklas_lokal/services/compare_store.dart';
import 'package:tuklas_lokal/services/device_location_service.dart';
import 'package:tuklas_lokal/services/favorites_store.dart';
import 'package:tuklas_lokal/services/location_store.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';

import 'support/favorites_fakes.dart';
import 'support/location_fakes.dart';

const _searchBody = '''
{
  "places": [
    {
      "provider_place_id": "place-picnic-grove",
      "name": "Picnic Grove",
      "app_category": "nature",
      "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
      "latitude": 14.12474240750571,
      "longitude": 120.99860296217632,
      "distance_meters": null
    }
  ],
  "count": 1,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _emptyBody = '''
{
  "places": [],
  "count": 0,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _errorBody = '''
{"error":{"code":"provider_error","message":"Place search is temporarily unavailable. Please try again."}}
''';

const _cafesBody = '''
{
  "places": [
    {
      "provider_place_id": "place-cafe-tagaytay",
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

const _foodBody = '''
{
  "places": [
    {
      "provider_place_id": "place-food-tagaytay",
      "name": "Tagaytay Food Hall",
      "app_category": "food",
      "address": "Tagaytay, Cavite, Philippines",
      "latitude": 14.116,
      "longitude": 120.963,
      "distance_meters": null
    }
  ],
  "count": 1,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

Widget _app(
  BackendApiClient client, {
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
    ),
  );
}

Finder _resultName(String name) {
  return find.descendant(of: find.byType(Card), matching: find.text(name));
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

Future<void> _search(WidgetTester tester, String query) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 1000));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('search-field')), query);
  await tester.pump();
  await tester.tap(find.byKey(const Key('search-submit')));
}

Future<void> _scrollDown(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
  await tester.pumpAndSettle();
}

Future<void> _scrollUp(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 1000));
  await tester.pumpAndSettle();
}

Future<void> _selectCategory(
  WidgetTester tester,
  AppCategory category, {
  bool settle = true,
}) async {
  if (settle) {
    await _scrollUp(tester);
  }
  await tester.tap(find.byKey(Key('category-${category.value}')));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  testWidgets('shows the initial search state and Tagaytay scope', (
    tester,
  ) async {
    final client = _client(
      (_) async =>
          throw StateError('No request expected in the initial state.'),
    );

    await tester.pumpWidget(_app(client));

    expect(find.text('Tuklas Lokal'), findsOneWidget);
    expect(find.text('Find your next stop'), findsOneWidget);
    expect(find.text('Explore Tagaytay City'), findsOneWidget);
    expect(find.textContaining('restricted to Tagaytay City'), findsOneWidget);
  });

  testWidgets('rejects empty input without calling the API', (tester) async {
    var called = false;
    final client = _client((_) async {
      called = true;
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await tester.tap(find.byKey(const Key('search-submit')));
    await tester.pump();

    expect(
      find.text('Enter a place name or choose a category.'),
      findsOneWidget,
    );
    expect(called, isFalse);
  });

  testWidgets('shows loading, then results and attribution', (tester) async {
    final completer = Completer<http.Response>();
    final client = _client((_) => completer.future);

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Picnic Grove');
    await tester.pump();

    expect(find.text('Searching Tagaytay City...'), findsOneWidget);

    completer.complete(http.Response(_searchBody, 200, headers: _jsonHeaders));
    await tester.pumpAndSettle();

    expect(_resultName('Picnic Grove'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(Card), matching: find.text('Nature')),
      findsOneWidget,
    );
    expect(
      find.text('Picnic Grove, Tagaytay, 4120 Cavite, Philippines'),
      findsOneWidget,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    expect(find.textContaining('Powered by Geoapify'), findsOneWidget);
  });

  testWidgets('shows the empty result state', (tester) async {
    final client = _client(
      (_) async => http.Response(_emptyBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Nowhere');
    await tester.pumpAndSettle();

    expect(find.text('No places found'), findsOneWidget);
    expect(find.textContaining('No results for "Nowhere"'), findsOneWidget);
    expect(find.text('Clear search'), findsOneWidget);
  });

  testWidgets('shows an error and retries the same query', (tester) async {
    var calls = 0;
    final client = _client((_) async {
      calls++;
      if (calls == 1) {
        return http.Response(_errorBody, 502, headers: _jsonHeaders);
      }
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Picnic Grove');
    await tester.pumpAndSettle();

    expect(find.text('Search unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.ensureVisible(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(_resultName('Picnic Grove'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets('clear resets the input and results', (tester) async {
    final client = _client(
      (_) async => http.Response(_searchBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Picnic Grove');
    await tester.pumpAndSettle();

    expect(_resultName('Picnic Grove'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();

    expect(find.text('Explore Tagaytay City'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('search-field')))
          .controller
          ?.text,
      isEmpty,
    );
  });

  testWidgets('All is selected by default with every supported category', (
    tester,
  ) async {
    final client = _client(
      (_) async =>
          throw StateError('No request expected in the initial state.'),
    );

    await tester.pumpWidget(_app(client));

    expect(find.text('All'), findsOneWidget);
    expect(
      find.byType(ChoiceChip),
      findsNWidgets(AppCategory.values.length + 1),
    );
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('category-all'))).selected,
      isTrue,
    );
    for (final AppCategory category in AppCategory.values) {
      expect(find.text(category.label), findsOneWidget);
    }
  });

  testWidgets('a category searches without text and keeps all search states', (
    tester,
  ) async {
    late Uri requestUri;
    final client = _client((request) async {
      requestUri = request.url;
      return http.Response(_cafesBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await _selectCategory(tester, AppCategory.cafes);

    expect(requestUri.queryParameters, {'category': 'cafes', 'limit': '20'});
    await _scrollDown(tester);
    expect(_resultName('Cafe Tagaytay'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
  });

  testWidgets('category and text combine, and clearing keeps the category', (
    tester,
  ) async {
    final requests = <Uri>[];
    final client = _client((request) async {
      requests.add(request.url);
      return http.Response(_cafesBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await _selectCategory(tester, AppCategory.cafes);
    await _search(tester, 'Cafe');
    await tester.pumpAndSettle();

    expect(requests.length, 2);
    expect(requests.last.queryParameters, {
      'name': 'Cafe',
      'category': 'cafes',
      'limit': '20',
    });

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();

    expect(requests.length, 3);
    expect(requests.last.queryParameters, {'category': 'cafes', 'limit': '20'});
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('search-field')))
          .controller
          ?.text,
      isEmpty,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('category-cafes')))
          .selected,
      isTrue,
    );
  });

  testWidgets('selecting All removes the category but keeps the text query', (
    tester,
  ) async {
    final requests = <Uri>[];
    final client = _client((request) async {
      requests.add(request.url);
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await _selectCategory(tester, AppCategory.cafes);
    await _search(tester, 'Picnic Grove');
    await tester.pumpAndSettle();

    await _scrollUp(tester);
    await tester.tap(find.byKey(const Key('category-all')));
    await tester.pumpAndSettle();

    expect(requests.last.queryParameters, {
      'name': 'Picnic Grove',
      'limit': '20',
    });
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('category-all'))).selected,
      isTrue,
    );
  });

  testWidgets('ignores a stale category response', (tester) async {
    final food = Completer<http.Response>();
    final cafes = Completer<http.Response>();
    final client = _client((request) {
      return request.url.queryParameters['category'] == 'food'
          ? food.future
          : cafes.future;
    });

    await tester.pumpWidget(_app(client));
    await _selectCategory(tester, AppCategory.food, settle: false);
    await _selectCategory(tester, AppCategory.cafes, settle: false);

    cafes.complete(http.Response(_cafesBody, 200, headers: _jsonHeaders));
    await tester.pumpAndSettle();
    await _scrollDown(tester);
    expect(_resultName('Cafe Tagaytay'), findsOneWidget);

    food.complete(http.Response(_foodBody, 200, headers: _jsonHeaders));
    await tester.pumpAndSettle();

    expect(_resultName('Cafe Tagaytay'), findsOneWidget);
    expect(_resultName('Tagaytay Food Hall'), findsNothing);
  });

  testWidgets('shows an error when a category search fails', (tester) async {
    final client = _client(
      (_) async => http.Response(_errorBody, 502, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client));
    await _selectCategory(tester, AppCategory.cafes);

    expect(find.text('Search unavailable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('empty category results offer a way back to All', (tester) async {
    final requests = <Uri>[];
    final client = _client((request) async {
      requests.add(request.url);
      return http.Response(_emptyBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client));
    await _selectCategory(tester, AppCategory.cafes);

    expect(find.text('No places found'), findsOneWidget);
    expect(find.textContaining('No Cafes places found'), findsOneWidget);
    expect(find.text('Show all places'), findsOneWidget);

    await tester.ensureVisible(find.text('Show all places'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show all places'));
    await tester.pumpAndSettle();

    expect(requests.length, 1);
    expect(find.text('Explore Tagaytay City'), findsOneWidget);
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('category-all'))).selected,
      isTrue,
    );
  });

  testWidgets(
    'does not request location on launch and shows distances on demand',
    (tester) async {
      final service = FakeDeviceLocationService()
        ..position = const DeviceLocation(
          latitude: 14.1202458,
          longitude: 120.99860296217632,
        );
      final locationStore = LocationStore(service);
      addTearDown(locationStore.dispose);
      final client = _client(
        (_) async => http.Response(_searchBody, 200, headers: _jsonHeaders),
      );

      await tester.pumpWidget(_app(client, locationStore: locationStore));

      expect(service.positionRequests, 0);
      expect(service.permissionRequests, 0);
      expect(find.byKey(const Key('discover-location-enable')), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('discover-location-enable')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discover-location-enable')));
      await tester.pumpAndSettle();

      expect(locationStore.status, LocationStatus.available);

      await _search(tester, 'Picnic Grove');
      await tester.pumpAndSettle();
      await _scrollDown(tester);

      expect(_resultName('Picnic Grove'), findsOneWidget);
      expect(find.text('500 m away'), findsOneWidget);
    },
  );

  testWidgets('denied location keeps search working and can be retried', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()
      ..permission = DeviceLocationPermission.denied
      ..requestResult = DeviceLocationPermission.denied;
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    final client = _client(
      (_) async => http.Response(_searchBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client, locationStore: locationStore));
    await tester.ensureVisible(
      find.byKey(const Key('discover-location-enable')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discover-location-enable')));
    await tester.pumpAndSettle();

    expect(locationStore.status, LocationStatus.permissionDenied);
    expect(find.textContaining('permission was denied'), findsOneWidget);
    expect(find.byKey(const Key('discover-location-retry')), findsOneWidget);

    await _search(tester, 'Picnic Grove');
    await tester.pumpAndSettle();
    await _scrollDown(tester);
    expect(_resultName('Picnic Grove'), findsOneWidget);

    service.permission = DeviceLocationPermission.granted;
    service.requestResult = DeviceLocationPermission.granted;
    await tester.ensureVisible(
      find.byKey(const Key('discover-location-retry')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discover-location-retry')));
    await tester.pumpAndSettle();

    expect(locationStore.status, LocationStatus.available);
    expect(service.permissionRequests, 1);
    expect(service.positionRequests, 1);
  });

  testWidgets('permanent denial offers Android app settings', (tester) async {
    final service = FakeDeviceLocationService()
      ..permission = DeviceLocationPermission.permanentlyDenied;
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);

    await tester.pumpWidget(
      _app(
        _client(
          (_) async => http.Response(_searchBody, 200, headers: _jsonHeaders),
        ),
        locationStore: locationStore,
      ),
    );
    await tester.ensureVisible(
      find.byKey(const Key('discover-location-enable')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discover-location-enable')));
    await tester.pumpAndSettle();

    expect(service.permissionRequests, 0);
    expect(locationStore.status, LocationStatus.permissionPermanentlyDenied);
    expect(find.textContaining('permanently denied'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('discover-location-open-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discover-location-open-settings')));
    await tester.pumpAndSettle();

    expect(service.appSettingsOpens, 1);
  });

  testWidgets('favorite action saves without opening Details', (tester) async {
    final store = FavoritesStore(InMemoryFavoritesRepository());
    addTearDown(store.dispose);
    await store.load();
    var detailsRequests = 0;
    final client = _client((request) async {
      if (request.url.path == '/api/v1/places/search') {
        return http.Response(_searchBody, 200, headers: _jsonHeaders);
      }
      detailsRequests++;
      return http.Response('{}', 500);
    });

    await tester.pumpWidget(_app(client, favoritesStore: store));
    await _search(tester, 'Picnic Grove');
    await tester.pumpAndSettle();

    final Finder toggle = find.byKey(
      const Key('favorite-toggle-place-picnic-grove'),
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: toggle, matching: find.byIcon(Icons.favorite_border)),
      findsOneWidget,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(store.isFavorite('place-picnic-grove'), isTrue);
    expect(detailsRequests, 0);
    expect(find.text('Place details'), findsNothing);
    expect(
      find.descendant(of: toggle, matching: find.byIcon(Icons.favorite)),
      findsOneWidget,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.isFavorite('place-picnic-grove'), isFalse);
  });
}
