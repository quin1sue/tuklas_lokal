import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/models/app_category.dart';
import 'package:tuklas_lokal/models/identify_response.dart';
import 'package:tuklas_lokal/models/route_plan.dart';

const _baseUrl = 'http://backend.test';
const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

const _searchBody = '''
{
  "places": [
    {
      "provider_place_id": "place-picnic-grove",
      "name": "Picnic Grove",
      "app_category": "nature",
      "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
      "latitude": 14.12474240750571,
      "longitude": 120.99860296217632,
      "distance_meters": null
    }
  ],
  "count": 1,
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _detailsBody = '''
{
  "place": {
    "provider_place_id": "details-id-different",
    "name": "Picnic Grove",
    "app_category": "nature",
    "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
    "latitude": 14.12474240750571,
    "longitude": 120.99860296217632,
    "website": "https://example.com/picnic-grove",
    "opening_hours": "Mo-Su 08:00-17:00",
    "description": "A hillside park with views of Taal Lake.",
    "image": {
      "url": "https://upload.wikimedia.org/wikipedia/commons/example.jpg",
      "attribution": "© OpenStreetMap contributors",
      "source_url": "https://www.openstreetmap.org/copyright"
    }
  },
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _routeBody = '''
{
  "profile": "walking",
  "distance_meters": 4820.5,
  "duration_seconds": 915.2,
  "geometry": {
    "type": "LineString",
    "coordinates": [[120.9986, 14.1202], [120.9971, 14.1218]]
  },
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _identifyBody = '''
{
  "outcome": "matched",
  "matches": [
    {
      "place": {
        "provider_place_id": "identify-place-1",
        "name": "Picnic Grove",
        "app_category": "nature",
        "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
        "latitude": 14.12474240750571,
        "longitude": 120.99860296217632,
        "distance_meters": null
      },
      "match_reasons": ["Visible name matches the provider place name."]
    }
  ],
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

Future<File> _tempImage() async {
  final Directory directory = await Directory.systemTemp.createTemp(
    'tuklas-identify-client',
  );
  final File file = File('${directory.path}/photo.png');
  await file.writeAsString('fake-image-bytes');
  return file;
}

BackendApiClient _client(
  Future<http.Response> Function(http.Request request) handler, {
  Duration timeout = const Duration(seconds: 2),
}) {
  return BackendApiClient(
    httpClient: MockClient(handler),
    baseUri: Uri.parse(_baseUrl),
    timeout: timeout,
  );
}

void main() {
  test('search sends the expected request and parses the response', () async {
    late Uri requestedUri;
    late String? acceptHeader;
    final client = _client((request) async {
      requestedUri = request.url;
      acceptHeader = request.headers['Accept'];
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    final response = await client.searchPlaces(
      name: ' Picnic Grove ',
      limit: 3,
    );

    expect(requestedUri.path, '/api/v1/places/search');
    expect(requestedUri.queryParameters, {
      'name': 'Picnic Grove',
      'limit': '3',
    });
    expect(acceptHeader, 'application/json');
    expect(response.places.single.name, 'Picnic Grove');
    expect(response.places.single.category?.value, 'nature');
  });

  test('search sends a category-only request without an empty name', () async {
    late Uri requestedUri;
    final client = _client((request) async {
      requestedUri = request.url;
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    await client.searchPlaces(category: AppCategory.cafes, limit: 5);

    expect(requestedUri.queryParameters, {'category': 'cafes', 'limit': '5'});
    expect(requestedUri.queryParameters.containsKey('name'), isFalse);
  });

  test('search sends a trimmed name together with a category', () async {
    late Uri requestedUri;
    final client = _client((request) async {
      requestedUri = request.url;
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    await client.searchPlaces(
      name: '  Picnic Grove  ',
      category: AppCategory.nature,
    );

    expect(requestedUri.queryParameters, {
      'name': 'Picnic Grove',
      'category': 'nature',
      'limit': '20',
    });
  });

  test('search rejects a request with neither a name nor a category', () async {
    var requested = false;
    final client = _client((_) async {
      requested = true;
      return http.Response(_searchBody, 200, headers: _jsonHeaders);
    });

    await expectLater(
      client.searchPlaces(name: '   '),
      throwsA(isA<ArgumentError>()),
    );
    expect(requested, isFalse);
  });

  test('preserves the backend error code and user-safe message', () async {
    final client = _client(
      (_) async => http.Response(
        '{"error":{"code":"provider_error",'
        '"message":"Place search is temporarily unavailable. Please try again."}}',
        502,
      ),
    );

    await expectLater(
      client.searchPlaces(name: 'Picnic Grove'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.code, 'code', 'provider_error')
            .having((error) => error.statusCode, 'statusCode', 502)
            .having(
              (error) => error.userMessage,
              'userMessage',
              contains('temporarily unavailable'),
            ),
      ),
    );
  });

  test('maps a malformed success response to invalid_response', () async {
    final client = _client((_) async => http.Response('not json', 200));

    await expectLater(
      client.searchPlaces(name: 'Picnic Grove'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'invalid_response',
        ),
      ),
    );
  });

  test('maps a transport failure to network_error', () async {
    final client = _client((_) async => throw http.ClientException('offline'));

    await expectLater(
      client.searchPlaces(name: 'Picnic Grove'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'network_error',
        ),
      ),
    );
  });

  test('maps a slow request to timeout', () async {
    final never = Completer<http.Response>();
    final client = _client(
      (_) => never.future,
      timeout: const Duration(milliseconds: 5),
    );

    await expectLater(
      client.searchPlaces(name: 'Picnic Grove'),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
      ),
    );
  });

  test(
    'details sends the exact opaque search id and parses the response',
    () async {
      late Uri requestedUri;
      final client = _client((request) async {
        requestedUri = request.url;
        return http.Response(_detailsBody, 200, headers: _jsonHeaders);
      });

      final response = await client.fetchPlaceDetails('A1b2-C3_d.4~5');

      expect(requestedUri.path, '/api/v1/places/A1b2-C3_d.4~5');
      expect(requestedUri.queryParameters, isEmpty);
      expect(response.place.name, 'Picnic Grove');
      expect(response.place.website, 'https://example.com/picnic-grove');
      expect(response.place.openingHours, 'Mo-Su 08:00-17:00');
      expect(
        response.place.image?.url,
        'https://upload.wikimedia.org/wikipedia/commons/example.jpg',
      );
      expect(response.place.image?.attribution, '© OpenStreetMap contributors');
      // The response id is preserved as returned; it is not assumed to match the request id.
      expect(response.place.providerPlaceId, 'details-id-different');
    },
  );

  test('details preserves the backend no_results code and message', () async {
    final client = _client(
      (_) async => http.Response(
        '{"error":{"code":"no_results",'
        '"message":"That place is not available."}}',
        404,
      ),
    );

    await expectLater(
      client.fetchPlaceDetails('missing-place'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.code, 'code', 'no_results')
            .having((error) => error.statusCode, 'statusCode', 404)
            .having(
              (error) => error.userMessage,
              'userMessage',
              'That place is not available.',
            ),
      ),
    );
  });

  test('details maps a malformed success body to invalid_response', () async {
    final client = _client((_) async => http.Response('{"place": []}', 200));

    await expectLater(
      client.fetchPlaceDetails('place-picnic-grove'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.code, 'code', 'invalid_response')
            .having(
              (error) => error.userMessage.contains('unexpected'),
              'userMessage',
              isTrue,
            ),
      ),
    );
  });

  test('details maps a transport failure to network_error', () async {
    final client = _client((_) async => throw http.ClientException('offline'));

    await expectLater(
      client.fetchPlaceDetails('place-picnic-grove'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'network_error',
        ),
      ),
    );
  });

  test('details maps a slow request to timeout', () async {
    final never = Completer<http.Response>();
    final client = _client(
      (_) => never.future,
      timeout: const Duration(milliseconds: 5),
    );

    await expectLater(
      client.fetchPlaceDetails('place-picnic-grove'),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
      ),
    );
  });

  test('details rejects an empty id before making a request', () async {
    var requested = false;
    final client = _client((_) async {
      requested = true;
      return http.Response(_detailsBody, 200, headers: _jsonHeaders);
    });

    await expectLater(
      client.fetchPlaceDetails(''),
      throwsA(isA<ArgumentError>()),
    );
    expect(requested, isFalse);
  });

  test(
    'route posts typed coordinates and profile and parses the route',
    () async {
      late http.Request captured;
      final client = _client((request) async {
        captured = request;
        return http.Response(_routeBody, 200, headers: _jsonHeaders);
      });

      final route = await client.fetchRoute(
        const RouteRequest(
          origin: RoutePoint(latitude: 14.1380464, longitude: 120.8554205),
          destination: RoutePoint(latitude: 14.1175347, longitude: 120.9619564),
          profile: RouteProfile.walking,
        ),
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/v1/routes');
      expect(captured.url.query, isEmpty);
      expect(captured.headers['Accept'], 'application/json');
      expect(captured.headers['content-type'], contains('application/json'));
      expect(jsonDecode(captured.body), {
        'origin': {'latitude': 14.1380464, 'longitude': 120.8554205},
        'destination': {'latitude': 14.1175347, 'longitude': 120.9619564},
        'profile': 'walking',
      });
      expect(route.profile, RouteProfile.walking);
      expect(route.distanceMeters, 4820.5);
      expect(route.points, hasLength(2));
    },
  );

  test(
    'route rejects invalid origin coordinates before making a request',
    () async {
      var requested = false;
      final client = _client((_) async {
        requested = true;
        return http.Response(_routeBody, 200, headers: _jsonHeaders);
      });

      await expectLater(
        client.fetchRoute(
          const RouteRequest(
            origin: RoutePoint(latitude: 91, longitude: 120.9),
            destination: RoutePoint(latitude: 14.1, longitude: 120.9),
            profile: RouteProfile.driving,
          ),
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(requested, isFalse);
    },
  );

  test('route preserves no_results and maps malformed geometry', () async {
    final noRoute = _client(
      (_) async => http.Response(
        '{"error":{"code":"no_results",'
        '"message":"No route could be found for this travel profile."}}',
        404,
      ),
    );
    final malformed = _client(
      (_) async => http.Response(
        '{"profile":"walking","distance_meters":1,'
        '"duration_seconds":1,"geometry":{"type":"LineString",'
        '"coordinates":[]},"attribution":[]}',
        200,
      ),
    );

    await expectLater(
      noRoute.fetchRoute(
        const RouteRequest(
          origin: RoutePoint(latitude: 14.1, longitude: 120.9),
          destination: RoutePoint(latitude: 14.11, longitude: 120.91),
          profile: RouteProfile.walking,
        ),
      ),
      throwsA(
        isA<ApiException>()
            .having((error) => error.code, 'code', 'no_results')
            .having((error) => error.statusCode, 'statusCode', 404),
      ),
    );
    await expectLater(
      malformed.fetchRoute(
        const RouteRequest(
          origin: RoutePoint(latitude: 14.1, longitude: 120.9),
          destination: RoutePoint(latitude: 14.11, longitude: 120.91),
          profile: RouteProfile.walking,
        ),
      ),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'invalid_response',
        ),
      ),
    );
  });

  test('route maps transport failure and timeout', () async {
    final offline = _client((_) async => throw http.ClientException('offline'));
    final never = Completer<http.Response>();
    final slow = _client(
      (_) => never.future,
      timeout: const Duration(milliseconds: 5),
    );
    const request = RouteRequest(
      origin: RoutePoint(latitude: 14.1, longitude: 120.9),
      destination: RoutePoint(latitude: 14.11, longitude: 120.91),
      profile: RouteProfile.walking,
    );

    await expectLater(
      offline.fetchRoute(request),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'network_error',
        ),
      ),
    );
    await expectLater(
      slow.fetchRoute(request),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
      ),
    );
  });

  test('identify posts the image as multipart field image', () async {
    final File file = await _tempImage();
    addTearDown(() => file.parent.delete(recursive: true));
    late http.Request captured;
    final client = _client((request) async {
      captured = request;
      return http.Response(_identifyBody, 200, headers: _jsonHeaders);
    });

    final response = await client.identifyPlace(
      imagePath: file.path,
      contentType: 'image/png',
    );

    expect(captured.method, 'POST');
    expect(captured.url.path, '/api/v1/identify');
    expect(captured.headers['accept'], 'application/json');
    expect(
      captured.headers['content-type'],
      startsWith('multipart/form-data; boundary='),
    );

    final String body = utf8.decode(captured.bodyBytes);
    expect(body, contains('name="image"'));
    expect(body, contains('filename="photo.png"'));
    expect(body, contains('content-type: image/png'));
    expect(body, contains('fake-image-bytes'));

    expect(response.outcome, IdentifyOutcome.matched);
    expect(response.matches.single.place.providerPlaceId, 'identify-place-1');
    expect(response.matches.single.matchReasons, hasLength(1));
  });

  test('identify preserves a backend invalid_image error', () async {
    final File file = await _tempImage();
    addTearDown(() => file.parent.delete(recursive: true));
    final client = _client(
      (_) async => http.Response(
        '{"error":{"code":"invalid_image",'
        '"message":"Upload a clear JPEG, PNG, or WebP image smaller than '
        'the allowed size."}}',
        422,
      ),
    );

    await expectLater(
      client.identifyPlace(imagePath: file.path, contentType: 'image/png'),
      throwsA(
        isA<ApiException>()
            .having((error) => error.code, 'code', 'invalid_image')
            .having((error) => error.statusCode, 'statusCode', 422)
            .having(
              (error) => error.userMessage,
              'userMessage',
              contains('JPEG, PNG, or WebP'),
            ),
      ),
    );
  });

  test('identify maps malformed JSON to invalid_response', () async {
    final File file = await _tempImage();
    addTearDown(() => file.parent.delete(recursive: true));
    final client = _client((_) async => http.Response('not json', 200));

    await expectLater(
      client.identifyPlace(imagePath: file.path, contentType: 'image/png'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'invalid_response',
        ),
      ),
    );
  });

  test('identify maps transport failure to network_error', () async {
    final File file = await _tempImage();
    addTearDown(() => file.parent.delete(recursive: true));
    final client = _client((_) async => throw http.ClientException('offline'));

    await expectLater(
      client.identifyPlace(imagePath: file.path, contentType: 'image/png'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'network_error',
        ),
      ),
    );
  });

  test('identify maps a slow request to timeout', () async {
    final File file = await _tempImage();
    addTearDown(() => file.parent.delete(recursive: true));
    final never = Completer<http.Response>();
    final client = _client(
      (_) => never.future,
      timeout: const Duration(milliseconds: 5),
    );

    await expectLater(
      client.identifyPlace(imagePath: file.path, contentType: 'image/png'),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
      ),
    );
  });

  test('identify rejects an empty path before making a request', () async {
    var requested = false;
    final client = _client((_) async {
      requested = true;
      return http.Response(_identifyBody, 200, headers: _jsonHeaders);
    });

    await expectLater(
      client.identifyPlace(imagePath: '', contentType: 'image/png'),
      throwsA(isA<ArgumentError>()),
    );
    expect(requested, isFalse);
  });

  test('uses dedicated longer default timeout for identify than other endpoints', () {
    final client = BackendApiClient(
      httpClient: MockClient((_) async => http.Response('{}', 200)),
      baseUri: Uri.parse(_baseUrl),
    );
    addTearDown(client.close);

    expect(client.timeout, const Duration(seconds: 15));
    expect(client.identifyTimeout, const Duration(seconds: 50));
    expect(client.identifyTimeout, greaterThan(client.timeout));
  });

  test(
    'identify succeeds within dedicated timeout while other endpoints keep shorter timeout',
    () async {
      final File file = await _tempImage();
      addTearDown(() => file.parent.delete(recursive: true));

      final client = BackendApiClient(
        httpClient: MockClient((request) async {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          if (request.url.path.endsWith('/identify')) {
            return http.Response(_identifyBody, 200, headers: _jsonHeaders);
          }
          if (request.url.path.endsWith('/routes')) {
            return http.Response(_routeBody, 200, headers: _jsonHeaders);
          }
          if (request.url.path.contains('/places/search')) {
            return http.Response(_searchBody, 200, headers: _jsonHeaders);
          }
          return http.Response(_detailsBody, 200, headers: _jsonHeaders);
        }),
        baseUri: Uri.parse(_baseUrl),
        timeout: const Duration(milliseconds: 20),
        identifyTimeout: const Duration(milliseconds: 200),
      );
      addTearDown(client.close);

      final identifyResponse = await client.identifyPlace(
        imagePath: file.path,
        contentType: 'image/png',
      );
      expect(identifyResponse.outcome, IdentifyOutcome.matched);

      await expectLater(
        client.searchPlaces(name: 'Picnic Grove'),
        throwsA(
          isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
        ),
      );
      await expectLater(
        client.fetchPlaceDetails('place-picnic-grove'),
        throwsA(
          isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
        ),
      );
      await expectLater(
        client.fetchRoute(
          const RouteRequest(
            origin: RoutePoint(latitude: 14.1, longitude: 120.9),
            destination: RoutePoint(latitude: 14.11, longitude: 120.91),
            profile: RouteProfile.walking,
          ),
        ),
        throwsA(
          isA<ApiException>().having((error) => error.code, 'code', 'timeout'),
        ),
      );
    },
  );
}
