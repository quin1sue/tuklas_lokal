import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/screens/favorites_screen.dart';
import 'package:tuklas_lokal/services/compare_store.dart';
import 'package:tuklas_lokal/services/favorites_store.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';

import 'support/favorites_fakes.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

const _detailsBody = '''
{
  "place": {
    "provider_place_id": "details-id-different",
    "name": "Picnic Grove Details",
    "app_category": "nature",
    "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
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
  FavoritesStore store,
  BackendApiClient client, {
  CompareStore? compareStore,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: FavoritesScreen(
      favoritesStore: store,
      compareStore: compareStore ?? CompareStore(),
      apiClient: client,
    ),
  );
}

void main() {
  testWidgets('shows loading before storage initializes', (tester) async {
    final store = FavoritesStore(InMemoryFavoritesRepository());
    addTearDown(store.dispose);

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    expect(find.text('Loading saved places...'), findsOneWidget);
  });

  testWidgets('shows the empty state and device-only note', (tester) async {
    final store = FavoritesStore(InMemoryFavoritesRepository());
    addTearDown(store.dispose);
    await store.load();

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    expect(find.text('No saved places yet'), findsOneWidget);
    expect(
      find.textContaining('Save a place from Discover results'),
      findsOneWidget,
    );
    expect(find.textContaining('only on this device'), findsOneWidget);
  });

  testWidgets('shows a persistence error and retries', (tester) async {
    final repository = InMemoryFavoritesRepository(failOnLoad: true);
    final store = FavoritesStore(repository);
    addTearDown(store.dispose);
    await store.load();

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    expect(find.text('Favorites unavailable'), findsOneWidget);
    expect(find.byKey(const Key('favorites-retry')), findsOneWidget);

    repository.failOnLoad = false;
    await tester.tap(find.byKey(const Key('favorites-retry')));
    await tester.pumpAndSettle();

    expect(find.text('No saved places yet'), findsOneWidget);
    expect(find.text('Favorites unavailable'), findsNothing);
  });

  testWidgets('lists saved places with attribution', (tester) async {
    final store = FavoritesStore(
      InMemoryFavoritesRepository(initial: <PlaceSummary>[testPlace()]),
    );
    addTearDown(store.dispose);
    await store.load();

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    expect(find.text('1 saved place'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text('Nature'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    expect(find.textContaining('do not synchronize'), findsOneWidget);
  });

  testWidgets('removing a favorite updates the list and storage', (
    tester,
  ) async {
    final repository = InMemoryFavoritesRepository(
      initial: <PlaceSummary>[testPlace()],
    );
    final store = FavoritesStore(repository);
    addTearDown(store.dispose);
    await store.load();

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    await tester.tap(
      find.byKey(const Key('favorite-toggle-place-picnic-grove')),
    );
    await tester.pumpAndSettle();

    expect(find.text('No saved places yet'), findsOneWidget);
    expect(repository.stored, isEmpty);
    expect(repository.saveCalls, 1);
    expect(store.isFavorite('place-picnic-grove'), isFalse);
  });

  testWidgets('a failed removal leaves the place saved and explains', (
    tester,
  ) async {
    final repository = InMemoryFavoritesRepository(
      initial: <PlaceSummary>[testPlace()],
      failOnSave: true,
    );
    final store = FavoritesStore(repository);
    addTearDown(store.dispose);
    await store.load();

    await tester.pumpWidget(
      _app(store, _client((_) async => http.Response('', 500))),
    );

    await tester.tap(
      find.byKey(const Key('favorite-toggle-place-picnic-grove')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.textContaining('Could not update favorites'), findsOneWidget);
    expect(store.isFavorite('place-picnic-grove'), isTrue);
  });

  testWidgets('reflects and toggles the shared Compare selection', (
    tester,
  ) async {
    final store = FavoritesStore(
      InMemoryFavoritesRepository(initial: <PlaceSummary>[testPlace()]),
    );
    addTearDown(store.dispose);
    await store.load();
    final compareStore = CompareStore();
    addTearDown(compareStore.dispose);

    await tester.pumpWidget(
      _app(
        store,
        _client((_) async => http.Response('', 500)),
        compareStore: compareStore,
      ),
    );

    expect(find.text('In compare'), findsNothing);

    await tester.tap(
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );
    await tester.pumpAndSettle();

    expect(compareStore.isSelected('place-picnic-grove'), isTrue);
    expect(find.text('In compare'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('compare-toggle-place-picnic-grove')),
    );
    await tester.pumpAndSettle();

    expect(compareStore.isEmpty, isTrue);
    expect(find.text('In compare'), findsNothing);
  });

  testWidgets('opens saved place Details and preserves the list on return', (
    tester,
  ) async {
    final store = FavoritesStore(
      InMemoryFavoritesRepository(initial: <PlaceSummary>[testPlace()]),
    );
    addTearDown(store.dispose);
    await store.load();
    final List<String> paths = <String>[];
    final client = _client((request) async {
      paths.add(request.url.path);
      return http.Response(_detailsBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(store, client));

    await tester.tap(find.byKey(const Key('place-card-place-picnic-grove')));
    await tester.pumpAndSettle();

    expect(find.text('Place details'), findsOneWidget);
    expect(find.text('Picnic Grove Details'), findsOneWidget);
    expect(paths, <String>['/api/v1/places/place-picnic-grove']);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('1 saved place'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(store.isFavorite('place-picnic-grove'), isTrue);
  });
}
