import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/screens/discover_screen.dart';
import 'package:tuklas_lokal/services/compare_store.dart';
import 'package:tuklas_lokal/services/favorites_store.dart';
import 'package:tuklas_lokal/services/location_store.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';

import 'support/favorites_fakes.dart';
import 'support/location_fakes.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

String _searchBody(int count) {
  final places = List<Map<String, Object?>>.generate(count, (index) {
    return <String, Object?>{
      'provider_place_id': 'place-$index',
      'name': 'Place $index',
      'app_category': 'nature',
      'address': 'Tagaytay, Cavite',
      'latitude': 14.12 + index / 1000,
      'longitude': 120.99 + index / 1000,
      'distance_meters': null,
    };
  });
  return jsonEncode(<String, Object?>{
    'places': places,
    'count': count,
    'area': 'Tagaytay City',
    'attribution': <String>[
      '© OpenStreetMap contributors',
      'Powered by Geoapify',
    ],
  });
}

String _detailsBody(String providerPlaceId) {
  return jsonEncode(<String, Object?>{
    'place': <String, Object?>{
      'provider_place_id': 'details-id-for-$providerPlaceId',
      'name': 'Details result',
      'app_category': 'nature',
      'address': 'Picnic Grove, Tagaytay, 4120 Cavite, Philippines',
      'latitude': 14.12474240750571,
      'longitude': 120.99860296217632,
      'website': 'https://example.com/picnic-grove',
      'opening_hours': 'Mo-Su 08:00-17:00',
      'description': 'A hillside park with views of Taal Lake.',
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

Future<void> _search(WidgetTester tester, String query) async {
  await tester.drag(find.byType(CustomScrollView), const Offset(0, 1000));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(const Key('search-field')), query);
  await tester.pump();
  await tester.tap(find.byKey(const Key('search-submit')));
  await tester.pumpAndSettle();
  await tester.drag(find.byType(CustomScrollView), const Offset(0, -350));
  await tester.pumpAndSettle();
}

Finder _card(String providerPlaceId) {
  return find.byKey(Key('place-card-$providerPlaceId'));
}

double _discoverScrollOffset(WidgetTester tester) {
  final scrollable = find.descendant(
    of: find.byType(CustomScrollView),
    matching: find.byType(Scrollable),
  );
  return tester.state<ScrollableState>(scrollable.first).position.pixels;
}

void main() {
  testWidgets(
    'tapping a result opens Details with the Search id and goes back',
    (tester) async {
      final List<String> detailPaths = <String>[];
      final client = _client((request) async {
        if (request.url.path == '/api/v1/places/search') {
          return http.Response(_searchBody(1), 200, headers: _jsonHeaders);
        }
        detailPaths.add(request.url.path);
        final id = request.url.pathSegments.last;
        return http.Response(_detailsBody(id), 200, headers: _jsonHeaders);
      });

      await tester.pumpWidget(_app(client));
      await _search(tester, 'Picnic Grove');

      expect(detailPaths, isEmpty);

      await tester.tap(_card('place-0'));
      await tester.pumpAndSettle();

      expect(detailPaths, <String>['/api/v1/places/place-0']);
      expect(find.text('Place details'), findsOneWidget);
      expect(find.text('Details result'), findsOneWidget);
      expect(find.textContaining('hillside park'), findsOneWidget);
      expect(find.text('Mo-Su 08:00-17:00'), findsOneWidget);
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Place details'), findsNothing);
      expect(find.text('Place 0'), findsOneWidget);
      expect(find.text('1 place in Tagaytay City'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('search-field')))
            .controller
            ?.text,
        'Picnic Grove',
      );
    },
  );

  testWidgets('repeated taps open only one Details route and request', (
    tester,
  ) async {
    var detailsCalls = 0;
    final client = _client((request) async {
      if (request.url.path == '/api/v1/places/search') {
        return http.Response(_searchBody(1), 200, headers: _jsonHeaders);
      }
      detailsCalls++;
      return http.Response(
        _detailsBody(request.url.pathSegments.last),
        200,
        headers: _jsonHeaders,
      );
    });

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Picnic Grove');

    // Invoke the card callback twice in the same frame: the second call must be ignored while the
    // first Details route is open.
    final InkWell card = tester.widget<InkWell>(_card('place-0'));
    card.onTap!();
    card.onTap!();
    await tester.pumpAndSettle();

    expect(detailsCalls, 1);
    expect(find.text('Place details'), findsOneWidget);
  });

  testWidgets('shows the Details loading state during navigation', (
    tester,
  ) async {
    final details = Completer<http.Response>();
    final client = _client((request) async {
      if (request.url.path == '/api/v1/places/search') {
        return http.Response(_searchBody(1), 200, headers: _jsonHeaders);
      }
      return details.future;
    });

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Picnic Grove');

    await tester.tap(_card('place-0'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Loading place details...'), findsOneWidget);
    expect(find.text('Place details'), findsOneWidget);

    details.complete(
      http.Response(_detailsBody('place-0'), 200, headers: _jsonHeaders),
    );
    await tester.pumpAndSettle();

    expect(find.text('Details result'), findsOneWidget);
    expect(find.text('Loading place details...'), findsNothing);
  });

  testWidgets('restores the Discover scroll position after back navigation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _client((request) async {
      if (request.url.path == '/api/v1/places/search') {
        return http.Response(_searchBody(12), 200, headers: _jsonHeaders);
      }
      return http.Response(
        _detailsBody(request.url.pathSegments.last),
        200,
        headers: _jsonHeaders,
      );
    });

    await tester.pumpWidget(_app(client));
    await _search(tester, 'Place');

    final scrollable = find
        .descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        )
        .first;
    final target = _card('place-5');
    await tester.scrollUntilVisible(target, 250, scrollable: scrollable);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    final offsetBefore = _discoverScrollOffset(tester);
    expect(offsetBefore, greaterThan(0));

    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(find.text('Details result'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(_discoverScrollOffset(tester), closeTo(offsetBefore, 0.5));
    expect(find.text('Place 5'), findsOneWidget);
  });
}
