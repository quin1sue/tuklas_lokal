import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/screens/home_shell.dart';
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

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

BackendApiClient _client() {
  return BackendApiClient(
    httpClient: MockClient(
      (http.Request request) async =>
          http.Response(_searchBody, 200, headers: _jsonHeaders),
    ),
    baseUri: Uri.parse('http://backend.test'),
    timeout: const Duration(seconds: 1),
  );
}

Widget _app({
  BackendApiClient? client,
  FavoritesStore? favoritesStore,
  CompareStore? compareStore,
  LocationStore? locationStore,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: HomeShell(
      apiClient: client ?? _client(),
      favoritesStore:
          favoritesStore ?? FavoritesStore(InMemoryFavoritesRepository()),
      compareStore: compareStore,
      locationStore: locationStore,
    ),
  );
}

Finder _navLabel(String label) {
  return find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
}

Finder _resultName(String name) {
  return find.descendant(of: find.byType(Card), matching: find.text(name));
}

Future<void> _searchAndReveal(WidgetTester tester) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 1000));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('search-field')), 'Picnic Grove');
  await tester.pump();
  await tester.tap(find.byKey(const Key('search-submit')));
  await tester.pumpAndSettle();
  await tester.drag(find.byType(CustomScrollView), const Offset(0, -350));
  await tester.pumpAndSettle();
}

Future<void> _ensureVisibleTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

int _selectedIndex(WidgetTester tester) {
  return tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
}

void main() {
  testWidgets('starts on Discover with four labelled destinations', (
    tester,
  ) async {
    await tester.pumpWidget(_app());

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final String label in <String>[
      'Discover',
      'Identify',
      'Favorites',
      'Compare',
    ]) {
      expect(_navLabel(label), findsOneWidget);
    }

    expect(_selectedIndex(tester), 0);
    expect(find.text('Tuklas Lokal'), findsOneWidget);
    expect(find.byKey(const Key('category-all')), findsOneWidget);
  });

  testWidgets('switches between all four destinations and tracks selection', (
    tester,
  ) async {
    await tester.pumpWidget(_app());

    await tester.tap(_navLabel('Identify'));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 1);
    expect(find.text('Identify a Tagaytay place'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);

    await tester.tap(_navLabel('Favorites'));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 2);
    expect(find.text('No saved places yet'), findsOneWidget);

    await tester.tap(_navLabel('Compare'));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 3);
    expect(find.text('Nothing to compare yet'), findsOneWidget);

    await tester.tap(_navLabel('Discover'));
    await tester.pumpAndSettle();
    expect(_selectedIndex(tester), 0);
    expect(find.text('Find your next stop'), findsOneWidget);
  });

  testWidgets('identify offers camera and gallery actions', (tester) async {
    await tester.pumpWidget(_app());

    await tester.tap(_navLabel('Identify'));
    await tester.pumpAndSettle();

    expect(find.text('Identify a Tagaytay place'), findsOneWidget);
    expect(find.byKey(const Key('identify-camera')), findsOneWidget);
    expect(find.byKey(const Key('identify-gallery')), findsOneWidget);
    expect(find.textContaining('Tagaytay City'), findsWidgets);
  });

  testWidgets('favorites empty state explains local saving', (tester) async {
    await tester.pumpWidget(_app());

    await tester.tap(_navLabel('Favorites'));
    await tester.pumpAndSettle();

    expect(find.text('No saved places yet'), findsOneWidget);
    expect(
      find.textContaining('Save a place from Discover results'),
      findsOneWidget,
    );
    expect(find.textContaining('only on this device'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
  });

  testWidgets('Compare explains how to start a comparison', (tester) async {
    await tester.pumpWidget(_app());

    await tester.tap(_navLabel('Compare'));
    await tester.pumpAndSettle();

    expect(find.text('Nothing to compare yet'), findsOneWidget);
    expect(
      find.textContaining('Select places from Discover results'),
      findsOneWidget,
    );
    expect(find.text('Coming soon'), findsNothing);
    expect(find.byKey(const Key('compare-browse-discover')), findsOneWidget);

    await tester.tap(find.byKey(const Key('compare-browse-discover')));
    await tester.pumpAndSettle();

    expect(_selectedIndex(tester), 0);
    expect(find.text('Find your next stop'), findsOneWidget);
  });

  testWidgets('search works inside the shell', (tester) async {
    await tester.pumpWidget(_app());

    await _searchAndReveal(tester);

    expect(find.text('1 place in Tagaytay City'), findsOneWidget);
    expect(_resultName('Picnic Grove'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
  });

  testWidgets('lays out without overflow on a small Android phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    for (final String label in <String>['Identify', 'Favorites', 'Compare']) {
      await tester.tap(_navLabel(label));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Discover keeps its query and results across tab switches', (
    tester,
  ) async {
    await tester.pumpWidget(_app());

    await _searchAndReveal(tester);
    expect(_resultName('Picnic Grove'), findsOneWidget);

    await tester.tap(_navLabel('Favorites'));
    await tester.pumpAndSettle();
    expect(find.text('Picnic Grove'), findsNothing);

    await tester.tap(_navLabel('Discover'));
    await tester.pumpAndSettle();

    expect(_selectedIndex(tester), 0);
    expect(_resultName('Picnic Grove'), findsOneWidget);
    final TextField field = tester.widget<TextField>(
      find.byKey(const Key('search-field')),
    );
    expect(field.controller?.text, 'Picnic Grove');
  });

  testWidgets('Discover keeps its category across tab switches', (
    tester,
  ) async {
    await tester.pumpWidget(_app());

    await tester.tap(find.byKey(const Key('category-food')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('category-food')))
          .selected,
      isTrue,
    );

    await tester.tap(_navLabel('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(_navLabel('Discover'));
    await tester.pumpAndSettle();

    expect(_selectedIndex(tester), 0);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('category-food')))
          .selected,
      isTrue,
    );
    expect(
      tester.widget<ChoiceChip>(find.byKey(const Key('category-all'))).selected,
      isFalse,
    );
  });

  testWidgets('a Discover favorite appears in Favorites and can be removed', (
    tester,
  ) async {
    final store = FavoritesStore(InMemoryFavoritesRepository());
    addTearDown(store.dispose);

    await tester.pumpWidget(_app(favoritesStore: store));

    await _searchAndReveal(tester);

    await _ensureVisibleTap(
      tester,
      find.byKey(const Key('favorite-toggle-place-picnic-grove')),
    );
    expect(store.isFavorite('place-picnic-grove'), isTrue);

    await tester.tap(_navLabel('Favorites'));
    await tester.pumpAndSettle();

    expect(find.text('1 saved place'), findsOneWidget);
    expect(_resultName('Picnic Grove'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('favorite-toggle-place-picnic-grove')),
    );
    await tester.pumpAndSettle();

    expect(store.isFavorite('place-picnic-grove'), isFalse);
    expect(find.text('No saved places yet'), findsOneWidget);
  });

  testWidgets('a Discover compare selection appears in Compare and removes', (
    tester,
  ) async {
    final compareStore = CompareStore();
    addTearDown(compareStore.dispose);

    await tester.pumpWidget(_app(compareStore: compareStore));

    await _searchAndReveal(tester);

    await _ensureVisibleTap(
      tester,
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );
    expect(compareStore.count, 1);
    expect(find.text('In compare'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('Place details'), findsNothing);

    await tester.tap(_navLabel('Compare'));
    await tester.pumpAndSettle();

    expect(find.text('Compare (1/3)'), findsOneWidget);
    expect(find.text('1 place selected'), findsOneWidget);
    expect(_resultName('Picnic Grove'), findsOneWidget);

    await _ensureVisibleTap(
      tester,
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );

    expect(compareStore.isEmpty, isTrue);
    expect(find.text('Nothing to compare yet'), findsOneWidget);
  });

  testWidgets('location enabled in Discover is shared with Compare', (
    tester,
  ) async {
    final service = FakeDeviceLocationService()
      ..position = const DeviceLocation(
        latitude: 14.1202458,
        longitude: 120.99860296217632,
      );
    final locationStore = LocationStore(service);
    addTearDown(locationStore.dispose);
    final compareStore = CompareStore();
    addTearDown(compareStore.dispose);

    await tester.pumpWidget(
      _app(compareStore: compareStore, locationStore: locationStore),
    );

    await tester.ensureVisible(
      find.byKey(const Key('discover-location-enable')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('discover-location-enable')));
    await tester.pumpAndSettle();

    await _searchAndReveal(tester);

    await _ensureVisibleTap(
      tester,
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );
    await tester.tap(_navLabel('Compare'));
    await tester.pumpAndSettle();

    expect(find.text('500 m away'), findsOneWidget);
  });

  testWidgets('a Favorites selection is reflected in Discover and Compare', (
    tester,
  ) async {
    final favoritesStore = FavoritesStore(
      InMemoryFavoritesRepository(initial: <PlaceSummary>[testPlace()]),
    );
    addTearDown(favoritesStore.dispose);
    await favoritesStore.load();
    final compareStore = CompareStore();
    addTearDown(compareStore.dispose);

    await tester.pumpWidget(
      _app(favoritesStore: favoritesStore, compareStore: compareStore),
    );

    await tester.tap(_navLabel('Favorites'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );
    await tester.pumpAndSettle();

    expect(compareStore.isSelected('place-picnic-grove'), isTrue);
    expect(find.text('1/3'), findsOneWidget);

    await tester.tap(_navLabel('Discover'));
    await tester.pumpAndSettle();
    await _searchAndReveal(tester);

    expect(find.text('In compare'), findsOneWidget);
    expect(
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
      findsOneWidget,
    );

    await tester.tap(_navLabel('Compare'));
    await tester.pumpAndSettle();

    expect(find.text('Compare (1/3)'), findsOneWidget);
    expect(find.text('1 place selected'), findsOneWidget);
  });

  testWidgets('a fourth compare selection is rejected with a message', (
    tester,
  ) async {
    final compareStore = CompareStore();
    addTearDown(compareStore.dispose);
    for (final String id in <String>['a', 'b', 'c']) {
      compareStore.add(testPlace(providerPlaceId: id, name: id));
    }

    await tester.pumpWidget(_app(compareStore: compareStore));

    await _searchAndReveal(tester);

    await _ensureVisibleTap(
      tester,
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );

    expect(compareStore.count, 3);
    expect(find.text('3/3'), findsOneWidget);
    expect(
      find.textContaining('You can compare up to 3 places'),
      findsOneWidget,
    );
  });
}
