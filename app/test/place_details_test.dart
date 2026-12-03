import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/models/place_details.dart';

Map<String, dynamic> _responseWith(Map<String, dynamic> place) {
  return <String, dynamic>{
    'place': place,
    'area': 'Tagaytay City',
    'attribution': <String>[
      '© OpenStreetMap contributors',
      'Powered by Geoapify',
    ],
  };
}

Map<String, dynamic> _fullPlace() {
  return <String, dynamic>{
    'provider_place_id': 'search-id-123',
    'name': 'Picnic Grove',
    'app_category': 'nature',
    'address': 'Picnic Grove, Tagaytay, 4120 Cavite, Philippines',
    'latitude': 14.12474240750571,
    'longitude': 120.99860296217632,
    'website': 'https://example.com/picnic-grove',
    'opening_hours': 'Mo-Su 08:00-17:00',
    'description': 'A hillside park with views of Taal Lake.',
  };
}

void main() {
  test('parses a complete Details response', () {
    final response = PlaceDetailResponse.fromJson(
      jsonDecode(jsonEncode(_responseWith(_fullPlace())))
          as Map<String, dynamic>,
    );

    expect(response.area, 'Tagaytay City');
    expect(response.attribution, <String>[
      '© OpenStreetMap contributors',
      'Powered by Geoapify',
    ]);

    final place = response.place;
    expect(place.providerPlaceId, 'search-id-123');
    expect(place.name, 'Picnic Grove');
    expect(place.category?.value, 'nature');
    expect(place.address, 'Picnic Grove, Tagaytay, 4120 Cavite, Philippines');
    expect(place.latitude, 14.12474240750571);
    expect(place.longitude, 120.99860296217632);
    expect(place.website, 'https://example.com/picnic-grove');
    expect(place.openingHours, 'Mo-Su 08:00-17:00');
    expect(place.description, 'A hillside park with views of Taal Lake.');
  });

  test('keeps missing optional fields null instead of failing', () {
    final place = _fullPlace()
      ..['app_category'] = null
      ..['address'] = null
      ..['website'] = null
      ..['opening_hours'] = null
      ..['description'] = null;

    final response = PlaceDetailResponse.fromJson(_responseWith(place));

    expect(response.place.category, isNull);
    expect(response.place.address, isNull);
    expect(response.place.website, isNull);
    expect(response.place.openingHours, isNull);
    expect(response.place.description, isNull);
  });

  test('tolerates optional keys being omitted entirely', () {
    final place = _fullPlace()
      ..remove('address')
      ..remove('website')
      ..remove('opening_hours')
      ..remove('description')
      ..remove('app_category');

    final response = PlaceDetailResponse.fromJson(_responseWith(place));

    expect(response.place.address, isNull);
    expect(response.place.website, isNull);
    expect(response.place.openingHours, isNull);
    expect(response.place.description, isNull);
    expect(response.place.category, isNull);
  });

  test('maps an unknown category to null rather than crashing', () {
    final place = _fullPlace()..['app_category'] = 'future_category';

    final response = PlaceDetailResponse.fromJson(_responseWith(place));

    expect(response.place.category, isNull);
  });

  test(
    'preserves opaque provider ids exactly, including a different details id',
    () {
      final place = _fullPlace()
        ..['provider_place_id'] = 'Details-ID.abc~123_different';

      final response = PlaceDetailResponse.fromJson(_responseWith(place));

      expect(response.place.providerPlaceId, 'Details-ID.abc~123_different');
    },
  );

  test('rejects malformed payloads', () {
    final List<Map<String, dynamic>> invalidBodies = <Map<String, dynamic>>[
      <String, dynamic>{},
      _responseWith(<String, dynamic>{}),
      _responseWith(_fullPlace()..['provider_place_id'] = ''),
      _responseWith(_fullPlace()..['provider_place_id'] = 42),
      _responseWith(_fullPlace()..['name'] = null),
      _responseWith(_fullPlace()..['latitude'] = '14.1'),
      _responseWith(_fullPlace()..['longitude'] = null),
      _responseWith(_fullPlace()..['website'] = 12),
      _responseWith(_fullPlace()..['opening_hours'] = true),
      _responseWith(_fullPlace()..['description'] = <String>[]),
      <String, dynamic>{
        'place': _fullPlace(),
        'area': '',
        'attribution': <String>[],
      },
      <String, dynamic>{
        'place': _fullPlace(),
        'area': 'Tagaytay City',
        'attribution': 'not a list',
      },
      <String, dynamic>{
        'place': _fullPlace(),
        'area': 'Tagaytay City',
        'attribution': <Object>[1, 2],
      },
    ];

    for (final body in invalidBodies) {
      expect(
        () => PlaceDetailResponse.fromJson(body),
        throwsFormatException,
        reason: 'Expected ${jsonEncode(body)} to be rejected',
      );
    }
  });
}
