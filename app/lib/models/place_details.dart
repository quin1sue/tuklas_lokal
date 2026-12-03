import 'app_category.dart';

/// One normalized place returned by `GET /api/v1/places/{provider_place_id}`.
///
/// The provider id is opaque: this class preserves whichever value the backend returned instead of
/// parsing or rewriting it. Callers must keep using the Search result id to request details; the
/// Details response id is not guaranteed to be the same string, even for the same listing.
class PlaceDetail {
  const PlaceDetail({
    required this.providerPlaceId,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.category,
    this.address,
    this.website,
    this.openingHours,
    this.description,
  });

  final String providerPlaceId;
  final String name;
  final double latitude;
  final double longitude;
  final AppCategory? category;
  final String? address;
  final String? website;
  final String? openingHours;
  final String? description;

  factory PlaceDetail.fromJson(Map<String, dynamic> json) {
    final Object? id = json['provider_place_id'];
    final Object? name = json['name'];
    final Object? latitude = json['latitude'];
    final Object? longitude = json['longitude'];
    final Object? address = json['address'];
    final Object? website = json['website'];
    final Object? openingHours = json['opening_hours'];
    final Object? description = json['description'];

    if (id is! String || id.isEmpty) {
      throw const FormatException(
        'provider_place_id must be a non-empty string.',
      );
    }
    if (name is! String || name.isEmpty) {
      throw const FormatException('name must be a non-empty string.');
    }
    if (latitude is! num || longitude is! num) {
      throw const FormatException('latitude and longitude must be numbers.');
    }

    return PlaceDetail(
      providerPlaceId: id,
      name: name,
      category: AppCategory.fromJson(json['app_category']),
      address: _optionalString(address, 'address'),
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      website: _optionalString(website, 'website'),
      openingHours: _optionalString(openingHours, 'opening_hours'),
      description: _optionalString(description, 'description'),
    );
  }

  static String? _optionalString(Object? value, String fieldName) {
    if (value == null) {
      return null;
    }
    if (value is! String) {
      throw FormatException('$fieldName must be a string or null.');
    }
    return value;
  }
}

/// The app-owned Details response, including the area and attribution the UI must display.
class PlaceDetailResponse {
  const PlaceDetailResponse({
    required this.place,
    required this.area,
    required this.attribution,
  });

  final PlaceDetail place;
  final String area;
  final List<String> attribution;

  factory PlaceDetailResponse.fromJson(Map<String, dynamic> json) {
    final Object? place = json['place'];
    final Object? area = json['area'];
    final Object? attribution = json['attribution'];

    if (place is! Map<String, dynamic>) {
      throw const FormatException('place must be a JSON object.');
    }
    if (area is! String || area.isEmpty) {
      throw const FormatException('area must be a non-empty string.');
    }
    if (attribution is! List || attribution.any((item) => item is! String)) {
      throw const FormatException('attribution must be a list of strings.');
    }

    return PlaceDetailResponse(
      place: PlaceDetail.fromJson(place),
      area: area,
      attribution: attribution.cast<String>().toList(growable: false),
    );
  }
}
