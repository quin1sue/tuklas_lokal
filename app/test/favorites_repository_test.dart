import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tuklas_lokal/models/app_category.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/services/favorites_repository.dart';

import 'support/favorites_fakes.dart';

void main() {
  late SharedPreferencesFavoritesRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    repository = SharedPreferencesFavoritesRepository();
  });

  test('loads an empty list when nothing is stored', () async {
    expect(await repository.load(), isEmpty);
  });

  test('round-trips only the minimal place fields', () async {
    final place = testPlace();

    await repository.save(<PlaceSummary>[place]);

    final loaded = await repository.load();
    expect(loaded, hasLength(1));
    final saved = loaded.single;
    expect(saved.providerPlaceId, place.providerPlaceId);
    expect(saved.name, place.name);
    expect(saved.category, AppCategory.nature);
    expect(saved.address, place.address);
    expect(saved.latitude, place.latitude);
    expect(saved.longitude, place.longitude);
    expect(saved.distanceMeters, isNull);

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(
      SharedPreferencesFavoritesRepository.storageKey,
    );
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!) as List<dynamic>;
    final record = decoded.single as Map<String, dynamic>;
    expect(record.keys, isNot(contains('distance_meters')));
    expect(record['provider_place_id'], place.providerPlaceId);
    expect(record['name'], place.name);
  });

  test('persists across repository reinitialization', () async {
    await repository.save(<PlaceSummary>[testPlace()]);

    final second = SharedPreferencesFavoritesRepository();
    final loaded = await second.load();

    expect(loaded.single.providerPlaceId, 'place-picnic-grove');
  });

  test('deduplicates stored provider ids on load', () async {
    final place = testPlace();
    SharedPreferences.setMockInitialValues(<String, Object>{
      SharedPreferencesFavoritesRepository.storageKey: jsonEncode(
        <Map<String, dynamic>>[place.toJson(), place.toJson()],
      ),
    });

    final loaded = await SharedPreferencesFavoritesRepository().load();

    expect(loaded, hasLength(1));
  });

  test('malformed stored data falls back to an empty list', () async {
    for (final raw in <String>[
      'not json',
      '{"provider_place_id":"x"}',
      '"a string"',
      '[null, 42, {"unexpected": true}]',
    ]) {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SharedPreferencesFavoritesRepository.storageKey: raw,
      });

      expect(
        await SharedPreferencesFavoritesRepository().load(),
        isEmpty,
        reason: raw,
      );
    }
  });

  test('skips an invalid record but keeps valid ones', () async {
    final valid = testPlace();
    final second = testPlace(
      providerPlaceId: 'place-second',
      name: 'Second Place',
      category: null,
      address: null,
    );
    SharedPreferences.setMockInitialValues(<String, Object>{
      SharedPreferencesFavoritesRepository.storageKey: jsonEncode(<Object>[
        valid.toJson(),
        <String, dynamic>{'provider_place_id': '', 'name': 'Broken'},
        <String, dynamic>{'provider_place_id': 'no-coordinates', 'name': 'x'},
        second.toJson(),
      ]),
    });

    final loaded = await SharedPreferencesFavoritesRepository().load();

    expect(loaded.map((place) => place.providerPlaceId), <String>[
      'place-picnic-grove',
      'place-second',
    ]);
    expect(loaded.last.category, isNull);
    expect(loaded.last.address, isNull);
  });
}
