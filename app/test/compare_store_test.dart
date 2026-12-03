import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/models/place_details.dart';
import 'package:tuklas_lokal/services/compare_store.dart';

import 'support/favorites_fakes.dart';

PlaceDetail _detail(String id, {String? description}) {
  return PlaceDetail(
    providerPlaceId: 'details-$id',
    name: 'Details $id',
    latitude: 14.12,
    longitude: 120.99,
    description: description,
  );
}

void main() {
  late CompareStore store;

  setUp(() {
    store = CompareStore();
  });

  tearDown(() {
    store.dispose();
  });

  test('starts empty', () {
    expect(store.isEmpty, isTrue);
    expect(store.count, 0);
    expect(store.selected, isEmpty);
    expect(store.isFull, isFalse);
  });

  test('adds places in selection order and reports selected state', () {
    final first = testPlace(providerPlaceId: 'a', name: 'Alpha');
    final second = testPlace(providerPlaceId: 'b', name: 'Beta');

    expect(store.add(first), CompareAddResult.added);
    expect(store.add(second), CompareAddResult.added);

    expect(store.count, 2);
    expect(store.selected.map((place) => place.name), <String>[
      'Alpha',
      'Beta',
    ]);
    expect(store.isSelected('a'), isTrue);
    expect(store.isSelected('missing'), isFalse);
  });

  test('does not add the same provider id twice', () {
    final place = testPlace(providerPlaceId: 'a', name: 'Alpha');

    expect(store.add(place), CompareAddResult.added);
    expect(
      store.add(testPlace(providerPlaceId: 'a', name: 'Alpha renamed')),
      CompareAddResult.duplicate,
    );

    expect(store.count, 1);
    expect(store.selected.single.name, 'Alpha');
  });

  test('allows exactly three places and rejects a fourth', () {
    for (final String id in <String>['a', 'b', 'c']) {
      expect(
        store.add(testPlace(providerPlaceId: id, name: id)),
        CompareAddResult.added,
      );
    }

    expect(store.count, CompareStore.maxPlaces);
    expect(store.isFull, isTrue);
    expect(
      store.add(testPlace(providerPlaceId: 'd', name: 'Delta')),
      CompareAddResult.limitReached,
    );
    expect(store.count, 3);
    expect(store.isSelected('d'), isFalse);
  });

  test('removes one place and notifies only when something changed', () {
    store.add(testPlace(providerPlaceId: 'a', name: 'Alpha'));
    store.add(testPlace(providerPlaceId: 'b', name: 'Beta'));
    var notifications = 0;
    store.addListener(() => notifications++);

    store.remove('a');
    store.remove('a');

    expect(store.count, 1);
    expect(store.isSelected('b'), isTrue);
    expect(notifications, 1);
  });

  test('clears every selection and frees capacity', () {
    for (final String id in <String>['a', 'b', 'c']) {
      store.add(testPlace(providerPlaceId: id, name: id));
    }
    var notifications = 0;
    store.addListener(() => notifications++);

    store.clear();
    store.clear();

    expect(store.isEmpty, isTrue);
    expect(store.isFull, isFalse);
    expect(notifications, 1);
    expect(
      store.add(testPlace(providerPlaceId: 'd', name: 'Delta')),
      CompareAddResult.added,
    );
  });

  test('selected list cannot be mutated by callers', () {
    store.add(testPlace(providerPlaceId: 'a', name: 'Alpha'));

    expect(() => store.selected.clear(), throwsUnsupportedError);
    expect(store.count, 1);
  });

  test('loads Details once and caches the result', () async {
    store.add(testPlace(providerPlaceId: 'a'));
    var calls = 0;

    Future<PlaceDetail> fetch(String id) async {
      calls++;
      return _detail(id, description: 'Loaded once.');
    }

    await store.loadDetails('a', fetch);

    expect(calls, 1);
    expect(store.detailFor('a')?.description, 'Loaded once.');
    expect(store.isDetailLoading('a'), isFalse);
    expect(store.detailErrorFor('a'), isNull);

    await store.loadDetails('a', fetch);
    expect(calls, 1);
  });

  test('deduplicates a Details request already in flight', () async {
    store.add(testPlace(providerPlaceId: 'a'));
    final pending = Completer<PlaceDetail>();
    var calls = 0;

    final first = store.loadDetails('a', (String id) {
      calls++;
      return pending.future;
    });
    await store.loadDetails('a', (String id) async {
      calls++;
      return _detail(id);
    });

    expect(calls, 1);
    expect(store.isDetailLoading('a'), isTrue);

    pending.complete(_detail('a'));
    await first;
    expect(store.detailFor('a'), isNotNull);
    expect(store.isDetailLoading('a'), isFalse);
  });

  test('keeps an error until an explicit retry succeeds', () async {
    store.add(testPlace(providerPlaceId: 'a'));
    var attempts = 0;

    Future<PlaceDetail> fetch(String id) async {
      attempts++;
      if (attempts == 1) {
        throw const ApiException(
          code: 'provider_error',
          message: 'Place details are temporarily unavailable.',
        );
      }
      return _detail(id, description: 'Recovered.');
    }

    await store.loadDetails('a', fetch);

    expect(store.detailErrorFor('a'), contains('temporarily unavailable'));
    expect(store.detailFor('a'), isNull);

    await store.loadDetails('a', fetch);
    expect(attempts, 1);

    await store.loadDetails('a', fetch, retry: true);
    expect(attempts, 2);
    expect(store.detailErrorFor('a'), isNull);
    expect(store.detailFor('a')?.description, 'Recovered.');
  });

  test('one failed Details request does not block another place', () async {
    store.add(testPlace(providerPlaceId: 'a'));
    store.add(testPlace(providerPlaceId: 'b'));

    await Future.wait(<Future<void>>[
      store.loadDetails('a', (String id) async {
        throw const ApiException(
          code: 'provider_error',
          message: 'First place failed.',
        );
      }),
      store.loadDetails(
        'b',
        (String id) async => _detail(id, description: 'Second place.'),
      ),
    ]);

    expect(store.detailErrorFor('a'), contains('First place failed'));
    expect(store.detailFor('a'), isNull);
    expect(store.detailErrorFor('b'), isNull);
    expect(store.detailFor('b')?.description, 'Second place.');
  });

  test('discards an in-flight Details result after removal', () async {
    store.add(testPlace(providerPlaceId: 'a'));
    final pending = Completer<PlaceDetail>();

    final load = store.loadDetails('a', (String id) => pending.future);
    expect(store.isDetailLoading('a'), isTrue);

    store.remove('a');
    pending.complete(_detail('a', description: 'Stale.'));
    await load;

    expect(store.detailFor('a'), isNull);
    expect(store.isDetailLoading('a'), isFalse);
    expect(store.isEmpty, isTrue);
  });

  test('does not load Details for a place that is not selected', () async {
    var calls = 0;

    await store.loadDetails('a', (String id) async {
      calls++;
      return _detail(id);
    });

    expect(calls, 0);
    expect(store.isDetailLoading('a'), isFalse);
  });
}
