import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/place_search_response.dart';

/// Thrown when a Favorites write cannot be completed.
class FavoritesStorageException implements Exception {
  const FavoritesStorageException(this.message);

  final String message;

  @override
  String toString() => 'FavoritesStorageException: $message';
}

/// Local, device-only Favorites persistence.
abstract interface class FavoritesRepository {
  Future<List<PlaceSummary>> load();

  Future<void> save(List<PlaceSummary> places);
}

/// Stores Favorites as one JSON string in `shared_preferences`.
///
/// Only minimal display data is stored: opaque provider id, name, category, address, and place
/// coordinates. No API responses, images, distance-from-origin, or user data are persisted.
///
/// Corrupt top-level JSON becomes an empty list. Individual malformed or outdated records are
/// skipped so one bad entry cannot prevent the rest from loading. Duplicate provider ids are
/// collapsed, keeping the first occurrence.
class SharedPreferencesFavoritesRepository implements FavoritesRepository {
  static const String storageKey = 'favorites.v1';

  @override
  Future<List<PlaceSummary>> load() async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final String? raw = preferences.getString(storageKey);
    if (raw == null || raw.isEmpty) {
      return const <PlaceSummary>[];
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const <PlaceSummary>[];
    }
    if (decoded is! List) {
      return const <PlaceSummary>[];
    }

    final Set<String> seen = <String>{};
    final List<PlaceSummary> places = <PlaceSummary>[];
    for (final Object? item in decoded) {
      if (item is! Map<String, dynamic>) {
        continue;
      }
      try {
        final PlaceSummary place = PlaceSummary.fromJson(item);
        if (seen.add(place.providerPlaceId)) {
          places.add(place);
        }
      } on FormatException {
        // Skip only the unusable record.
      }
    }
    return places;
  }

  @override
  Future<void> save(List<PlaceSummary> places) async {
    final SharedPreferences preferences = await SharedPreferences.getInstance();
    final String encoded = jsonEncode(
      places.map((PlaceSummary place) => place.toJson()).toList(),
    );
    final bool saved = await preferences.setString(storageKey, encoded);
    if (!saved) {
      throw const FavoritesStorageException(
        'Saved places could not be written to device storage.',
      );
    }
  }
}
