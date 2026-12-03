import 'package:flutter/foundation.dart';

import '../models/place_search_response.dart';
import 'favorites_repository.dart';

enum FavoritesStatus { initial, loading, ready, error }

/// Shared, in-memory Favorites state backed by [FavoritesRepository].
///
/// One instance is created by `HomeShell` and passed to Discover, Identify, and Favorites, so every
/// screen observes the same list. It is a plain [ChangeNotifier]; no state-management package is
/// involved. Writes are persisted before the in-memory list changes, so a failed write cannot leave
/// the UI showing a favorite that was not saved.
class FavoritesStore extends ChangeNotifier {
  FavoritesStore(this._repository);

  final FavoritesRepository _repository;

  FavoritesStatus _status = FavoritesStatus.initial;
  List<PlaceSummary> _favorites = const <PlaceSummary>[];
  String? _errorMessage;

  FavoritesStatus get status => _status;
  List<PlaceSummary> get favorites => _favorites;
  String? get errorMessage => _errorMessage;
  bool get isLoading =>
      _status == FavoritesStatus.initial || _status == FavoritesStatus.loading;

  bool isFavorite(String providerPlaceId) {
    return _favorites.any(
      (PlaceSummary place) => place.providerPlaceId == providerPlaceId,
    );
  }

  Future<void> load() async {
    _status = FavoritesStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final List<PlaceSummary> loaded = await _repository.load();
      _favorites = List<PlaceSummary>.unmodifiable(_withoutDuplicates(loaded));
      _status = FavoritesStatus.ready;
    } catch (error) {
      debugPrint('Favorites load failed: ${error.runtimeType}');
      _status = FavoritesStatus.error;
      _errorMessage = 'Saved places could not be loaded from this device.';
    }
    notifyListeners();
  }

  /// Adds [place] unless its opaque provider id is already saved.
  Future<void> add(PlaceSummary place) async {
    if (isFavorite(place.providerPlaceId)) {
      return;
    }
    final List<PlaceSummary> next = List<PlaceSummary>.unmodifiable(
      <PlaceSummary>[place, ..._favorites],
    );
    await _persist(next);
  }

  Future<void> remove(String providerPlaceId) async {
    if (!isFavorite(providerPlaceId)) {
      return;
    }
    final List<PlaceSummary> next = List<PlaceSummary>.unmodifiable(
      _favorites.where(
        (PlaceSummary place) => place.providerPlaceId != providerPlaceId,
      ),
    );
    await _persist(next);
  }

  Future<void> toggle(PlaceSummary place) {
    return isFavorite(place.providerPlaceId)
        ? remove(place.providerPlaceId)
        : add(place);
  }

  Future<void> _persist(List<PlaceSummary> next) async {
    await _repository.save(next);
    _favorites = next;
    _status = FavoritesStatus.ready;
    _errorMessage = null;
    notifyListeners();
  }

  static List<PlaceSummary> _withoutDuplicates(Iterable<PlaceSummary> places) {
    final Set<String> seen = <String>{};
    return <PlaceSummary>[
      for (final PlaceSummary place in places)
        if (seen.add(place.providerPlaceId)) place,
    ];
  }
}
