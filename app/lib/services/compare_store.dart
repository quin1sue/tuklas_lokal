import 'package:flutter/foundation.dart';

import '../api/backend_api_client.dart';
import '../models/place_details.dart';
import '../models/place_search_response.dart';

/// Result of trying to add a place to the comparison selection.
enum CompareAddResult { added, duplicate, limitReached }

/// Loads one Details record using the opaque Search id. Injected so the store remains testable and
/// does not construct HTTP clients itself.
typedef CompareDetailsFetcher = Future<PlaceDetail> Function(
  String providerPlaceId,
);

/// Shared in-memory Compare selection and Details state.
///
/// One instance is created by `HomeShell` and passed to Discover, Identify, Favorites, and Compare.
/// Selection is deliberately not persisted: it resets when the app process ends. The opaque
/// provider id from Search is the identity key, and at most three places can be selected.
///
/// Details are owned here rather than by the Compare screen so loading survives screen rebuilds and
/// tab changes. Only currently selected places are fetched and cached; removing a place discards its
/// cached Details so the cache stays bounded to the three-place selection.
class CompareStore extends ChangeNotifier {
  static const int maxPlaces = 3;

  final List<PlaceSummary> _selected = <PlaceSummary>[];
  final Map<String, PlaceDetail> _details = <String, PlaceDetail>{};
  final Map<String, String> _detailErrors = <String, String>{};
  final Set<String> _loadingDetails = <String>{};

  /// Incremented whenever a place is removed or cleared. An in-flight request may only write its
  /// result if its starting generation is still current, so stale responses cannot restore state.
  final Map<String, int> _detailGenerations = <String, int>{};
  bool _disposed = false;

  List<PlaceSummary> get selected => List<PlaceSummary>.unmodifiable(_selected);
  int get count => _selected.length;
  bool get isEmpty => _selected.isEmpty;
  bool get isFull => _selected.length >= maxPlaces;

  bool isSelected(String providerPlaceId) {
    return _selected.any(
      (PlaceSummary place) => place.providerPlaceId == providerPlaceId,
    );
  }

  PlaceDetail? detailFor(String providerPlaceId) => _details[providerPlaceId];

  String? detailErrorFor(String providerPlaceId) =>
      _detailErrors[providerPlaceId];

  bool isDetailLoading(String providerPlaceId) =>
      _loadingDetails.contains(providerPlaceId);

  CompareAddResult add(PlaceSummary place) {
    if (isSelected(place.providerPlaceId)) {
      return CompareAddResult.duplicate;
    }
    if (isFull) {
      return CompareAddResult.limitReached;
    }
    _selected.add(place);
    _notify();
    return CompareAddResult.added;
  }

  void remove(String providerPlaceId) {
    final int before = _selected.length;
    _selected.removeWhere(
      (PlaceSummary place) => place.providerPlaceId == providerPlaceId,
    );
    if (_selected.length == before) {
      return;
    }
    _invalidateDetails(providerPlaceId);
    _notify();
  }

  void clear() {
    if (_selected.isEmpty) {
      return;
    }
    for (final PlaceSummary place in _selected) {
      _invalidateDetails(place.providerPlaceId);
    }
    _selected.clear();
    _notify();
  }

  /// Fetches Details once for a selected place and caches the result.
  ///
  /// A cached value or an in-flight request is reused. An error is not retried automatically; pass
  /// [retry] from the explicit retry action. Each place has independent loading/error state, so one
  /// failed request never blocks another place.
  Future<void> loadDetails(
    String providerPlaceId,
    CompareDetailsFetcher fetch, {
    bool retry = false,
  }) async {
    if (_disposed ||
        !isSelected(providerPlaceId) ||
        _details.containsKey(providerPlaceId) ||
        _loadingDetails.contains(providerPlaceId) ||
        (!retry && _detailErrors.containsKey(providerPlaceId))) {
      return;
    }

    final int generation = _detailGenerations[providerPlaceId] ?? 0;
    _loadingDetails.add(providerPlaceId);
    _detailErrors.remove(providerPlaceId);
    _notify();

    try {
      final PlaceDetail detail = await fetch(providerPlaceId);
      if (!_isCurrent(providerPlaceId, generation)) {
        return;
      }
      _details[providerPlaceId] = detail;
    } on ApiException catch (error) {
      if (!_isCurrent(providerPlaceId, generation)) {
        return;
      }
      _detailErrors[providerPlaceId] = error.userMessage;
    } catch (error) {
      if (!_isCurrent(providerPlaceId, generation)) {
        return;
      }
      debugPrint('Compare details failed: ${error.runtimeType}');
      _detailErrors[providerPlaceId] =
          'Details for this place could not be loaded.';
    } finally {
      if (_isCurrent(providerPlaceId, generation)) {
        _loadingDetails.remove(providerPlaceId);
        _notify();
      }
    }
  }

  bool _isCurrent(String providerPlaceId, int generation) {
    return !_disposed &&
        isSelected(providerPlaceId) &&
        (_detailGenerations[providerPlaceId] ?? 0) == generation;
  }

  void _invalidateDetails(String providerPlaceId) {
    _detailGenerations[providerPlaceId] =
        (_detailGenerations[providerPlaceId] ?? 0) + 1;
    _details.remove(providerPlaceId);
    _detailErrors.remove(providerPlaceId);
    _loadingDetails.remove(providerPlaceId);
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
