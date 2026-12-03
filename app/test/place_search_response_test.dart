import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/models/app_category.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';

Map<String, dynamic> _responseJson() {
  return <String, dynamic>{
    'places': <Map<String, dynamic>>[
      <String, dynamic>{
        'provider_place_id': 'place-picnic-grove',
        'name': 'Picnic Grove',
        'app_category': 'nature',
        'address': 'Picnic Grove, Tagaytay, 4120 Cavite, Philippines',
        'latitude': 14.12474240750571,
        'longitude': 120.99860296217632,
        'distance_meters': null,
      },
    ],
    'count': 1,
    'area': 'Tagaytay City',
    'attribution': ['© OpenStreetMap contributors', 'Powered by Geoapify'],
  };
}

void main() {
  test('parses the app-owned Search response', () {
    final response = PlaceSearchResponse.fromJson(_responseJson());

    expect(response.count, 1);
    expect(response.area, 'Tagaytay City');
    expect(response.attribution, hasLength(2));
    expect(response.places, hasLength(1));

    final place = response.places.single;
    expect(place.providerPlaceId, 'place-picnic-grove');
    expect(place.name, 'Picnic Grove');
    expect(place.category, AppCategory.nature);
    expect(place.address, contains('Tagaytay'));
    expect(place.latitude, closeTo(14.1247, 0.0001));
    expect(place.longitude, closeTo(120.9986, 0.0001));
    expect(place.distanceMeters, isNull);
  });

  test('tolerates a null category and missing optional address', () {
    final json = _responseJson();
    final place = (json['places'] as List).single as Map<String, dynamic>;
    place['app_category'] = null;
    place.remove('address');

    final response = PlaceSearchResponse.fromJson(json);

    expect(response.places.single.category, isNull);
    expect(response.places.single.address, isNull);
  });

  test('does not expose an unknown future category', () {
    final json = _responseJson();
    final place = (json['places'] as List).single as Map<String, dynamic>;
    place['app_category'] = 'future_category';

    final response = PlaceSearchResponse.fromJson(json);

    expect(response.places.single.category, isNull);
  });

  test('rejects malformed place fields', () {
    final json = _responseJson();
    final place = (json['places'] as List).single as Map<String, dynamic>;
    place['name'] = null;

    expect(
      () => PlaceSearchResponse.fromJson(json),
      throwsA(isA<FormatException>()),
    );
  });

  test('rejects a malformed attribution shape', () {
    final json = _responseJson();
    json['attribution'] = [1, 2];

    expect(
      () => PlaceSearchResponse.fromJson(json),
      throwsA(isA<FormatException>()),
    );
  });
}
