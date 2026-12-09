import 'app_category.dart';

/// The backend source of one optional place image.
///
/// Unknown future values are treated as null rather than breaking the optional image.
enum PlaceImageProvider {
  geoapify,
  wikimediaCommons;

  static PlaceImageProvider? fromJson(Object? value) {
    return switch (value) {
      'geoapify' => PlaceImageProvider.geoapify,
      'wikimedia_commons' => PlaceImageProvider.wikimediaCommons,
      _ => null,
    };
  }
}

/// Optional single provider image, already validated as HTTPS by the backend.
///
/// The image is never synthesized locally. A malformed or unsafe optional image object is ignored
/// rather than failing the entire place: the screen can still show every other Details field.
class PlaceImage {
  const PlaceImage({
    required this.url,
    this.provider,
    this.attribution,
    this.sourceUrl,
    this.licenseName,
    this.licenseUrl,
  });

  final String url;
  final PlaceImageProvider? provider;
  final String? attribution;
  final String? sourceUrl;
  final String? licenseName;
  final String? licenseUrl;

  static PlaceImage? tryParse(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    final Object? url = value['url'];
    if (url is! String || !_isSafeHttpsUrl(url)) {
      return null;
    }
    return PlaceImage(
      url: url.trim(),
      provider: PlaceImageProvider.fromJson(value['provider']),
      attribution: _optionalString(value['attribution']),
      sourceUrl: _safeHttpsUrl(value['source_url']),
      licenseName: _optionalString(value['license_name']),
      licenseUrl: _safeHttpsUrl(value['license_url']),
    );
  }

  static bool _isSafeHttpsUrl(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty ||
        trimmed.length > 2048 ||
        trimmed.contains(RegExp(r'\s'))) {
      return false;
    }
    final Uri? uri = Uri.tryParse(trimmed);
    return uri != null &&
        uri.scheme.toLowerCase() == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  static String? _safeHttpsUrl(Object? value) {
    if (value is! String) {
      return null;
    }
    return _isSafeHttpsUrl(value) ? value.trim() : null;
  }

  static String? _optionalString(Object? value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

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
    this.image,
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
  final PlaceImage? image;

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
      image: PlaceImage.tryParse(json['image']),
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
