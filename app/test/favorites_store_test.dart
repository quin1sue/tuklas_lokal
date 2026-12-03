import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/services/favorites_repository.dart';
import 'package:tuklas_lokal/services/favorites_store.dart';

import 'support/favorites_fakes.dart';

void main() {
  late InMemoryFavoritesRepository repository;
  late FavoritesStore store;

  setUp(() {
    repository = InMemoryFavoritesRepository();
    store = FavoritesStore(repository);
  });

  tearDown(() {
    store.dispose();
  });

  test('loads saved places and becomes ready', () async {
    repository = InMemoryFavoritesRepository(
      initial: <PlaceSummary>[testPlace()],
    );
    store.dispose();
    store = FavoritesStore(repository);

    await store.load();

    expect(store.status, FavoritesStatus.ready);
    expect(store.favorites, hasLength(1));
    expect(store.isFavorite('place-picnic-grove'), isTrue);
  });

  test('adds a favorite and prevents duplicates', () async {
    await store.load();
    final place = testPlace();

    await store.add(place);
    expect(store.favorites, hasLength(1));
    expect(store.isFavorite(place.providerPlaceId), isTrue);
    expect(repository.saveCalls, 1);

    await store.add(place);
    expect(store.favorites, hasLength(1));
    expect(repository.saveCalls, 1);
  });

  test('removes a favorite and persists the change', () async {
    await store.load();
    final place = testPlace();
    await store.add(place);

    await store.remove(place.providerPlaceId);

    expect(store.favorites, isEmpty);
    expect(store.isFavorite(place.providerPlaceId), isFalse);
    expect(repository.stored, isEmpty);
    expect(repository.saveCalls, 2);
  });

  test('toggle adds and removes the same opaque id', () async {
    await store.load();
    final place = testPlace();

    await store.toggle(place);
    expect(store.isFavorite(place.providerPlaceId), isTrue);

    await store.toggle(place);
    expect(store.isFavorite(place.providerPlaceId), isFalse);
  });

  test('persists favorites across store reinitialization', () async {
    await store.load();
    await store.add(testPlace());

    final second = FavoritesStore(repository);
    await second.load();

    expect(second.isFavorite('place-picnic-grove'), isTrue);
    expect(second.favorites.single.name, 'Picnic Grove');
    second.dispose();
  });

  test('deduplicates records returned by storage', () async {
    final place = testPlace();
    repository = InMemoryFavoritesRepository(
      initial: <PlaceSummary>[place, place],
    );
    store.dispose();
    store = FavoritesStore(repository);

    await store.load();

    expect(store.favorites, hasLength(1));
  });

  test('load failure exposes an error and retry can recover', () async {
    repository.failOnLoad = true;

    await store.load();

    expect(store.status, FavoritesStatus.error);
    expect(store.errorMessage, isNotNull);
    expect(store.favorites, isEmpty);

    repository.failOnLoad = false;
    await store.load();

    expect(store.status, FavoritesStatus.ready);
    expect(store.errorMessage, isNull);
  });

  test('save failure propagates without changing in-memory state', () async {
    await store.load();
    repository.failOnSave = true;

    await expectLater(
      store.add(testPlace()),
      throwsA(isA<FavoritesStorageException>()),
    );

    expect(store.favorites, isEmpty);
    expect(store.isFavorite('place-picnic-grove'), isFalse);
  });
}
