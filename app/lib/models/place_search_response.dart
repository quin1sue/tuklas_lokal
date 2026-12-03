import 'app_category.dart';

/// One normalized place returned by `GET /api/v1/places/search`.
class PlaceSummary {
  const PlaceSummary({
    required this.providerPlaceId,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.category,
    this.address,
    this.distanceMeters,
  });

  final String providerPlaceId;
  final String name;
  final double latitude;
  final double longitude;
  final AppCategory? category;
  final String? address;
  final double? distanceMeters;

  /// Minimal persistence form used for local Favorites.
  ///
  /// Distance is omitted because it is relative to a Search origin, not a property of the place.
  /// The provider id stays opaque and unchanged.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'provider_place_id': providerPlaceId,
      'name': name,
      'app_category': category?.value,
      'address': address,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  factory PlaceSummary.fromJson(Map<String, dynamic> json) {
    final id = json['provider_place_id'];
    final name = json['name'];
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    final address = json['address'];
    final distance = json['distance_meters'];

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
    if (address != null && address is! String) {
      throw const FormatException('address must be a string or null.');
    }
    if (distance != null && distance is! num) {
      throw const FormatException('distance_meters must be a number or null.');
    }

    return PlaceSummary(
      providerPlaceId: id,
      name: name,
      category: AppCategory.fromJson(json['app_category']),
      address: address as String?,
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      distanceMeters: (distance as num?)?.toDouble(),
    );
  }
}

/// The app-owned Search response, including the attribution the UI must display.
class PlaceSearchResponse {
  const PlaceSearchResponse({
    required this.places,
    required this.count,
    required this.area,
    required this.attribution,
  });

  final List<PlaceSummary> places;
  final int count;
  final String area;
  final List<String> attribution;

  factory PlaceSearchResponse.fromJson(Map<String, dynamic> json) {
    final places = json['places'];
    final count = json['count'];
    final area = json['area'];
    final attribution = json['attribution'];

    if (places is! List) {
      throw const FormatException('places must be a list.');
    }
    if (count is! int) {
      throw const FormatException('count must be an integer.');
    }
    if (area is! String || area.isEmpty) {
      throw const FormatException('area must be a non-empty string.');
    }
    if (attribution is! List || attribution.any((item) => item is! String)) {
      throw const FormatException('attribution must be a list of strings.');
    }

    return PlaceSearchResponse(
      places: places
          .map(
            (item) => PlaceSummary.fromJson(
              item is Map<String, dynamic>
                  ? item
                  : throw const FormatException(
                      'Each place must be an object.',
                    ),
            ),
          )
          .toList(growable: false),
      count: count,
      area: area,
      attribution: attribution.cast<String>().toList(growable: false),
    );
  }
}
