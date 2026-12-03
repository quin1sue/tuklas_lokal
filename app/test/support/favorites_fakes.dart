import 'package:tuklas_lokal/models/app_category.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/services/favorites_repository.dart';

/// Deterministic, device-free Favorites persistence for tests.
class InMemoryFavoritesRepository implements FavoritesRepository {
  InMemoryFavoritesRepository({
    List<PlaceSummary>? initial,
    this.failOnLoad = false,
    this.failOnSave = false,
  }) : _stored = List<PlaceSummary>.of(initial ?? const <PlaceSummary>[]);

  List<PlaceSummary> _stored;
  bool failOnLoad;
  bool failOnSave;
  int loadCalls = 0;
  int saveCalls = 0;

  List<PlaceSummary> get stored => List<PlaceSummary>.unmodifiable(_stored);

  @override
  Future<List<PlaceSummary>> load() async {
    loadCalls++;
    if (failOnLoad) {
      throw const FavoritesStorageException('Simulated read failure.');
    }
    return List<PlaceSummary>.of(_stored);
  }

  @override
  Future<void> save(List<PlaceSummary> places) async {
    saveCalls++;
    if (failOnSave) {
      throw const FavoritesStorageException('Simulated write failure.');
    }
    _stored = List<PlaceSummary>.of(places);
  }
}

PlaceSummary testPlace({
  String providerPlaceId = 'place-picnic-grove',
  String name = 'Picnic Grove',
  AppCategory? category = AppCategory.nature,
  String? address = 'Picnic Grove, Tagaytay, 4120 Cavite, Philippines',
  double latitude = 14.12474240750571,
  double longitude = 120.99860296217632,
}) {
  return PlaceSummary(
    providerPlaceId: providerPlaceId,
    name: name,
    category: category,
    address: address,
    latitude: latitude,
    longitude: longitude,
    distanceMeters: 1234,
  );
}
