import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config/api_config.dart';
import '../models/app_category.dart';
import '../models/identify_response.dart';
import '../models/place_details.dart';
import '../models/place_search_response.dart';
import '../models/route_plan.dart';

/// A user-safe API failure with the backend's stable code when one is available.
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
  });

  final String code;
  final String message;
  final int? statusCode;

  /// A message suitable for showing in the UI. Raw provider errors are never exposed.
  String get userMessage {
    switch (code) {
      case 'network_error':
        return 'Could not reach the backend. Check the connection and try again.';
      case 'timeout':
        return 'The request took too long. Check the connection and try again.';
      case 'invalid_response':
        return 'The backend returned an unexpected response. Please try again.';
      default:
        return message.isEmpty
            ? 'The request could not be completed. Please try again.'
            : message;
    }
  }

  @override
  String toString() => 'ApiException($code, statusCode: $statusCode)';
}

/// Minimal client for the app-owned backend Search, Place Details, and Identify endpoints.
///
/// Widgets never construct URLs or call HTTP directly. No Geoapify/Gemini credential exists in this
/// client; the backend owns provider access.
class BackendApiClient {
  BackendApiClient({
    http.Client? httpClient,
    Uri? baseUri,
    Duration? timeout,
    Duration? identifyTimeout,
  }) : _http = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _baseUri = baseUri ?? ApiConfig.baseUri,
       timeout = timeout ?? _defaultTimeout,
       identifyTimeout = identifyTimeout ?? timeout ?? _defaultIdentifyTimeout;

  static const Duration _defaultTimeout = Duration(seconds: 15);
  static const Duration _defaultIdentifyTimeout = Duration(seconds: 50);

  final http.Client _http;
  final bool _ownsHttpClient;
  final Uri _baseUri;
  final Duration timeout;
  final Duration identifyTimeout;

  /// Searches Tagaytay places by name, category, or both.
  ///
  /// At least one filter is required. An empty name is omitted so a category-only browse sends
  /// just `category`; the backend remains authoritative for the category enum and Tagaytay scope.
  Future<PlaceSearchResponse> searchPlaces({
    String? name,
    AppCategory? category,
    int limit = 20,
  }) async {
    final query = name?.trim() ?? '';
    final hasQuery = query.isNotEmpty;
    if (!hasQuery && category == null) {
      throw ArgumentError('Provide a place name, a category, or both.');
    }

    final result = await _getJson(
      _searchUri(
        name: hasQuery ? query : null,
        category: category,
        limit: limit,
      ),
      fallbackMessage:
          'The backend could not complete the search. Please try again.',
    );
    return _parse(result, PlaceSearchResponse.fromJson);
  }

  /// Fetches one place by the opaque `provider_place_id` from a Search result.
  ///
  /// The id is passed through unchanged: it is not trimmed, parsed, or rebuilt. The returned
  /// Details place may carry a different provider id for the same listing; callers should keep the
  /// original Search id as the route identity.
  Future<PlaceDetailResponse> fetchPlaceDetails(String providerPlaceId) async {
    if (providerPlaceId.isEmpty) {
      throw ArgumentError.value(
        providerPlaceId,
        'providerPlaceId',
        'A provider place id is required.',
      );
    }

    final result = await _getJson(
      _placeDetailsUri(providerPlaceId),
      fallbackMessage:
          'The backend could not load this place. Please try again.',
    );
    return _parse(result, PlaceDetailResponse.fromJson);
  }

  /// Calculates one walking or driving route through `POST /api/v1/routes`.
  ///
  /// The destination must be a Tagaytay place. The origin is the user's current foreground
  /// location and may be outside Tagaytay. Invalid local coordinates are rejected before any
  /// request; the backend remains authoritative for scope and provider validation.
  Future<RoutePlan> fetchRoute(RouteRequest request) async {
    if (!request.isValid) {
      throw ArgumentError.value(
        request,
        'request',
        'Origin and destination must be finite WGS84 coordinates.',
      );
    }

    final result = await _postJson(
      _routesUri(),
      request.toJson(),
      fallbackMessage:
          'The backend could not calculate this route. Please try again.',
    );
    return _parse(result, RoutePlan.fromJson);
  }

  /// Uploads one image to `POST /api/v1/identify` as multipart field `image`.
  ///
  /// The file is streamed from [imagePath]; bytes are never kept by the client. The backend remains
  /// authoritative for format, size, and content validation.
  Future<IdentifyResponse> identifyPlace({
    required String imagePath,
    required String contentType,
  }) async {
    if (imagePath.isEmpty) {
      throw ArgumentError.value(
        imagePath,
        'imagePath',
        'An image path is required.',
      );
    }

    final request = http.MultipartRequest('POST', _identifyUri())
      ..headers['Accept'] = 'application/json'
      ..files.add(
        await http.MultipartFile.fromPath(
          'image',
          imagePath,
          contentType: MediaType.parse(contentType),
        ),
      );

    try {
      final response = await _send(request).timeout(identifyTimeout);
      final result = _decodeSuccess(
        response,
        'The backend could not identify this place. Please try again.',
      );
      final IdentifyResponse parsed = _parse(result, IdentifyResponse.fromJson);
      return parsed;
    } on TimeoutException {
      throw const ApiException(
        code: 'timeout',
        message: 'The request timed out.',
      );
    } on http.ClientException {
      throw const ApiException(
        code: 'network_error',
        message: 'Could not reach the backend.',
      );
    }
  }

  Uri _searchUri({
    required String? name,
    required AppCategory? category,
    required int limit,
  }) {
    return _baseUri.replace(
      pathSegments: <String>[..._apiPath, 'places', 'search'],
      queryParameters: <String, String>{
        'name': ?name,
        'category': ?category?.value,
        'limit': '$limit',
      },
    );
  }

  Uri _identifyUri() {
    return _baseUri.replace(pathSegments: <String>[..._apiPath, 'identify']);
  }

  Uri _routesUri() {
    return _baseUri.replace(pathSegments: <String>[..._apiPath, 'routes']);
  }

  Uri _placeDetailsUri(String providerPlaceId) {
    return _baseUri.replace(
      pathSegments: <String>[..._apiPath, 'places', providerPlaceId],
    );
  }

  List<String> get _apiPath => <String>[
    ..._baseUri.pathSegments.where((segment) => segment.isNotEmpty),
    'api',
    'v1',
  ];

  /// Performs a GET and returns the decoded JSON object plus its HTTP status.
  ///
  /// Non-200 responses are translated into [ApiException] with the backend's error code and a
  /// user-safe message. Transport failures, timeouts, and malformed bodies get stable local codes.
  Future<({Map<String, dynamic> json, int statusCode})> _getJson(
    Uri uri, {
    required String fallbackMessage,
  }) async {
    try {
      final response = await _http
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(timeout);

      return _decodeSuccess(response, fallbackMessage);
    } on TimeoutException {
      throw const ApiException(
        code: 'timeout',
        message: 'The request timed out.',
      );
    } on http.ClientException {
      throw const ApiException(
        code: 'network_error',
        message: 'Could not reach the backend.',
      );
    }
  }

  /// Performs a JSON POST and applies the same success/error handling as a GET.
  Future<({Map<String, dynamic> json, int statusCode})> _postJson(
    Uri uri,
    Map<String, dynamic> body, {
    required String fallbackMessage,
  }) async {
    try {
      final response = await _http
          .post(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);

      return _decodeSuccess(response, fallbackMessage);
    } on TimeoutException {
      throw const ApiException(
        code: 'timeout',
        message: 'The request timed out.',
      );
    } on http.ClientException {
      throw const ApiException(
        code: 'network_error',
        message: 'Could not reach the backend.',
      );
    }
  }

  Future<http.Response> _send(http.BaseRequest request) async {
    final http.StreamedResponse streamed = await _http.send(request);
    return http.Response.fromStream(streamed);
  }

  /// Validates a 200 response and decodes its JSON object.
  ({Map<String, dynamic> json, int statusCode}) _decodeSuccess(
    http.Response response,
    String fallbackMessage,
  ) {
    if (response.statusCode != 200) {
      throw _errorFromResponse(response, fallbackMessage);
    }

    final body = _decodeBody(response);
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('The response must be a JSON object.');
      }
      return (json: decoded, statusCode: response.statusCode);
    } on FormatException {
      throw ApiException(
        code: 'invalid_response',
        message: 'The backend returned an unexpected response.',
        statusCode: response.statusCode,
      );
    }
  }

  /// Converts a model `FormatException` into the public `invalid_response` error.
  T _parse<T>(
    ({Map<String, dynamic> json, int statusCode}) result,
    T Function(Map<String, dynamic> json) parse,
  ) {
    try {
      return parse(result.json);
    } on FormatException {
      throw ApiException(
        code: 'invalid_response',
        message: 'The backend returned an unexpected response.',
        statusCode: result.statusCode,
      );
    }
  }

  String _decodeBody(http.Response response) {
    try {
      return utf8.decode(response.bodyBytes);
    } on FormatException {
      throw ApiException(
        code: 'invalid_response',
        message: 'The backend returned an unexpected response.',
        statusCode: response.statusCode,
      );
    }
  }

  ApiException _errorFromResponse(
    http.Response response,
    String fallbackMessage,
  ) {
    try {
      final decoded = jsonDecode(_decodeBody(response));
      if (decoded is Map<String, dynamic>) {
        final error = decoded['error'];
        if (error is Map<String, dynamic>) {
          final code = error['code'];
          final message = error['message'];
          if (code is String && code.isNotEmpty) {
            return ApiException(
              code: code,
              message: message is String && message.isNotEmpty
                  ? message
                  : fallbackMessage,
              statusCode: response.statusCode,
            );
          }
        }
      }
    } on FormatException {
      // Fall through to the safe generic error.
    }
    return ApiException(
      code: 'http_${response.statusCode}',
      message: fallbackMessage,
      statusCode: response.statusCode,
    );
  }

  void close() {
    if (_ownsHttpClient) {
      _http.close();
    }
  }
}
