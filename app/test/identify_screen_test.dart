import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tuklas_lokal/api/backend_api_client.dart';
import 'package:tuklas_lokal/models/place_search_response.dart';
import 'package:tuklas_lokal/screens/identify_screen.dart';
import 'package:tuklas_lokal/services/compare_store.dart';
import 'package:tuklas_lokal/services/favorites_store.dart';
import 'package:tuklas_lokal/services/place_image_picker.dart';
import 'package:tuklas_lokal/theme/app_theme.dart';

import 'support/favorites_fakes.dart';

const _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

const _matchedBody = '''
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

const _possibleBody = '''
{
  "outcome": "possible_matches",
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
      "match_reasons": ["Shared place-type signal."]
    },
    {
      "place": {
        "provider_place_id": "identify-place-2",
        "name": "People's Park in the Sky",
        "app_category": "scenic_spots",
        "address": null,
        "latitude": 14.141,
        "longitude": 120.977,
        "distance_meters": null
      },
      "match_reasons": ["Shared significant word in the visible text."]
    }
  ],
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _insufficientBody = '''
{
  "outcome": "insufficient_evidence",
  "matches": [],
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _noMatchesBody = '''
{
  "outcome": "no_matches",
  "matches": [],
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

const _unknownOutcomeBody = '''
{
  "outcome": "future_outcome",
  "matches": [],
  "area": "Tagaytay City",
  "attribution": []
}
''';

const _detailsBody = '''
{
  "place": {
    "provider_place_id": "details-id-different",
    "name": "Picnic Grove Details",
    "app_category": "nature",
    "address": "Picnic Grove, Tagaytay, 4120 Cavite, Philippines",
    "latitude": 14.12474240750571,
    "longitude": 120.99860296217632,
    "website": null,
    "opening_hours": null,
    "description": "A hillside park with views of Taal Lake."
  },
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
''';

class _FakeImagePicker implements PlaceImagePicker {
  _FakeImagePicker({this.result, this.error});

  PickedPlaceImage? result;
  Object? error;
  final List<ImageSource> calls = <ImageSource>[];

  @override
  Future<PickedPlaceImage?> pick(ImageSource source) async {
    calls.add(source);
    if (error != null) {
      throw error!;
    }
    return result;
  }
}

BackendApiClient _client(
  Future<http.Response> Function(http.Request request) handler, {
  Duration timeout = const Duration(seconds: 2),
}) {
  return BackendApiClient(
    httpClient: MockClient(handler),
    baseUri: Uri.parse('http://backend.test'),
    timeout: timeout,
  );
}

Widget _app(
  BackendApiClient client,
  PlaceImagePicker picker, {
  FavoritesStore? favoritesStore,
  CompareStore? compareStore,
}) {
  return MaterialApp(
    theme: buildAppTheme(),
    home: IdentifyScreen(
      apiClient: client,
      imagePicker: picker,
      favoritesStore:
          favoritesStore ?? FavoritesStore(InMemoryFavoritesRepository()),
      compareStore: compareStore ?? CompareStore(),
    ),
  );
}

PickedPlaceImage _picked(File file, {int? sizeBytes, String? contentType}) {
  return PickedPlaceImage(
    path: file.path,
    fileName: 'photo.png',
    contentType: contentType ?? 'image/png',
    sizeBytes: sizeBytes ?? 128,
  );
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final Finder target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
}

Future<void> _tapKeyWithIo(WidgetTester tester, String key) async {
  final Finder target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(target);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
}

/// Lets the real file read behind multipart upload finish inside the test zone.
Future<void> _submitIdentify(WidgetTester tester) async {
  final Finder submit = find.byKey(const Key('identify-submit'));
  await tester.ensureVisible(submit);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(submit);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
}

void main() {
  late Directory tempDir;
  late File imageFile;
  late PickedPlaceImage picked;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tuklas-identify-ui');
    imageFile = File('${tempDir.path}/photo.png');
    await imageFile.writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
        '/x8AAwMCAO+/p9sAAAAASUVORK5CYII=',
      ),
    );
    picked = _picked(imageFile);
  });

  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  testWidgets('shows the initial camera and gallery actions', (tester) async {
    final picker = _FakeImagePicker(result: picked);
    await tester.pumpWidget(
      _app(_client((_) async => http.Response('', 500)), picker),
    );

    expect(find.text('Identify a Tagaytay place'), findsOneWidget);
    expect(find.byKey(const Key('identify-camera')), findsOneWidget);
    expect(find.byKey(const Key('identify-gallery')), findsOneWidget);
    expect(find.text('How it works'), findsOneWidget);
    expect(find.textContaining('not save the photo'), findsOneWidget);
    expect(find.byKey(const Key('identify-preview')), findsNothing);
  });

  testWidgets('gallery selection shows a preview without uploading', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    var requests = 0;
    final client = _client((_) async {
      requests++;
      return http.Response(_matchedBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();

    expect(picker.calls, <ImageSource>[ImageSource.gallery]);
    expect(find.byKey(const Key('identify-preview')), findsOneWidget);
    expect(find.text('Ready to identify'), findsOneWidget);
    expect(find.byKey(const Key('identify-submit')), findsOneWidget);
    expect(find.byKey(const Key('identify-retake')), findsOneWidget);
    expect(find.byKey(const Key('identify-replace')), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets('camera selection and retake/replace use the right sources', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);

    await tester.pumpWidget(
      _app(_client((_) async => http.Response('', 500)), picker),
    );

    await _tapKey(tester, 'identify-camera');
    await tester.pumpAndSettle();
    expect(picker.calls, <ImageSource>[ImageSource.camera]);

    await _tapKey(tester, 'identify-retake');
    await tester.pumpAndSettle();
    expect(picker.calls.last, ImageSource.camera);

    await _tapKey(tester, 'identify-replace');
    await tester.pumpAndSettle();
    expect(picker.calls.last, ImageSource.gallery);
    expect(find.text('Ready to identify'), findsOneWidget);
  });

  testWidgets('cancelling the picker is not an error', (tester) async {
    final picker = _FakeImagePicker(result: null);

    await tester.pumpWidget(
      _app(_client((_) async => http.Response('', 500)), picker),
    );
    await _tapKey(tester, 'identify-camera');
    await tester.pumpAndSettle();

    expect(picker.calls, <ImageSource>[ImageSource.camera]);
    expect(find.text('Identify a Tagaytay place'), findsOneWidget);
    expect(find.text('Photo access unavailable'), findsNothing);
    expect(find.textContaining('could not be opened'), findsNothing);
  });

  testWidgets('discard returns to the initial state', (tester) async {
    final picker = _FakeImagePicker(result: picked);

    await tester.pumpWidget(
      _app(_client((_) async => http.Response('', 500)), picker),
    );
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();

    await _tapKey(tester, 'identify-discard');
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('identify-preview')), findsNothing);
    expect(find.text('Identify a Tagaytay place'), findsOneWidget);
  });

  testWidgets('uploads, shows matched, and opens candidate details', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    final identifyCompleter = Completer<http.Response>();
    var identifyCalls = 0;
    final List<String> paths = <String>[];
    final client = _client((request) async {
      paths.add(request.url.path);
      if (request.url.path == '/api/v1/identify') {
        identifyCalls++;
        return identifyCompleter.future;
      }
      return http.Response(_detailsBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pump();

    expect(find.byKey(const Key('identify-uploading')), findsOneWidget);
    expect(find.text('Identifying place...'), findsOneWidget);

    await tester.runAsync(() async {
      identifyCompleter.complete(
        http.Response(_matchedBody, 200, headers: _jsonHeaders),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    expect(find.text('Likely match found'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text('Nature'), findsOneWidget);
    expect(
      find.text('Picnic Grove, Tagaytay, 4120 Cavite, Philippines'),
      findsOneWidget,
    );
    expect(find.textContaining('Visible name matches'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    expect(identifyCalls, 1);
    expect(paths, contains('/api/v1/identify'));

    await _tapKey(tester, 'identify-view-details');
    await tester.pumpAndSettle();

    expect(find.text('Place details'), findsOneWidget);
    expect(find.text('Picnic Grove Details'), findsOneWidget);
    expect(find.textContaining('hillside park'), findsOneWidget);
    expect(paths, contains('/api/v1/places/identify-place-1'));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Likely match found'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
  });

  testWidgets('shows possible matches as uncertain suggestions', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    final client = _client(
      (_) async => http.Response(_possibleBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('Possible matches'), findsOneWidget);
    expect(find.text('Picnic Grove'), findsOneWidget);
    expect(find.text("People's Park in the Sky"), findsOneWidget);
    expect(
      find.textContaining('not confirmed identifications'),
      findsOneWidget,
    );
    expect(find.textContaining('best-effort suggestion'), findsOneWidget);
    expect(find.text('Likely match found'), findsNothing);
    expect(find.textContaining('OpenStreetMap'), findsOneWidget);
  });

  testWidgets('shows insufficient evidence and offers another photo', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    final client = _client(
      (_) async => http.Response(_insufficientBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('Not enough to go on'), findsOneWidget);
    expect(find.textContaining('enough readable text'), findsOneWidget);
    expect(find.text('For a better result'), findsOneWidget);
    expect(find.textContaining('visible signage'), findsOneWidget);
    expect(find.byKey(const Key('identify-choose-another')), findsOneWidget);
    expect(find.text('Identification failed'), findsNothing);
    expect(find.byKey(const Key('identify-retry')), findsNothing);
  });

  testWidgets('shows no matches without treating it as a failure', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    final client = _client(
      (_) async => http.Response(_noMatchesBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('No Tagaytay place found'), findsOneWidget);
    expect(find.textContaining('outside the supported area'), findsOneWidget);
    expect(find.text('Identification failed'), findsNothing);
    expect(find.byKey(const Key('identify-retry')), findsNothing);
  });

  testWidgets('shows a provider error and retries the same image', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    var calls = 0;
    final client = _client((_) async {
      calls++;
      if (calls == 1) {
        return http.Response(
          '{"error":{"code":"provider_error",'
          '"message":"Place search is temporarily unavailable. Please try again."}}',
          502,
          headers: _jsonHeaders,
        );
      }
      return http.Response(_matchedBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('Place lookup unavailable'), findsOneWidget);
    expect(find.textContaining('temporarily unavailable'), findsOneWidget);
    expect(find.byKey(const Key('identify-retry')), findsOneWidget);

    await _tapKeyWithIo(tester, 'identify-retry');
    await tester.pumpAndSettle();

    expect(find.text('Likely match found'), findsOneWidget);
    expect(calls, 2);
  });

  testWidgets('invalid image is an error without a pointless retry', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    final client = _client(
      (_) async => http.Response(
        '{"error":{"code":"invalid_image","message":"Upload a clear JPEG, PNG, '
        'or WebP image smaller than the allowed size."}}',
        422,
        headers: _jsonHeaders,
      ),
    );

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('Image not usable'), findsOneWidget);
    expect(find.textContaining('JPEG, PNG, or WebP'), findsOneWidget);
    expect(find.byKey(const Key('identify-retry')), findsNothing);
    expect(find.byKey(const Key('identify-choose-another')), findsOneWidget);
  });

  testWidgets('malformed response and unknown outcome stay distinct', (
    tester,
  ) async {
    final picker = _FakeImagePicker(result: picked);
    var calls = 0;
    final client = _client((_) async {
      calls++;
      if (calls == 1) {
        return http.Response('not json', 200, headers: _jsonHeaders);
      }
      return http.Response(_unknownOutcomeBody, 200, headers: _jsonHeaders);
    });

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('Unexpected response'), findsOneWidget);
    expect(find.textContaining('unexpected response'), findsOneWidget);

    await _tapKeyWithIo(tester, 'identify-retry');
    await tester.pumpAndSettle();

    expect(find.text('Unexpected identification result'), findsOneWidget);
    expect(find.text('Likely match found'), findsNothing);
    expect(find.text('Possible matches'), findsNothing);
  });

  testWidgets('permission denial is explained without a crash', (tester) async {
    final picker = _FakeImagePicker(
      error: PlatformException(code: 'camera_access_denied'),
    );

    await tester.pumpWidget(
      _app(_client((_) async => http.Response('', 500)), picker),
    );
    await _tapKey(tester, 'identify-camera');
    await tester.pumpAndSettle();

    expect(find.text('Photo access unavailable'), findsOneWidget);
    expect(
      find.textContaining('Allow access in Android settings'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('identify-start-over')), findsOneWidget);
  });

  testWidgets('rejects unsupported and oversized images before upload', (
    tester,
  ) async {
    var requests = 0;
    final client = _client((_) async {
      requests++;
      return http.Response(_matchedBody, 200, headers: _jsonHeaders);
    });
    final picker = _FakeImagePicker(
      result: _picked(imageFile, contentType: 'image/heic'),
    );

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    expect(find.text('Unsupported image'), findsOneWidget);

    picker.result = _picked(imageFile, sizeBytes: 9 * 1024 * 1024);
    await _tapKey(tester, 'identify-choose-another');
    await tester.pumpAndSettle();

    expect(find.text('Image too large'), findsOneWidget);
    expect(requests, 0);
  });

  testWidgets('prevents duplicate uploads from repeated taps', (tester) async {
    final picker = _FakeImagePicker(result: picked);
    final upload = Completer<http.Response>();
    var calls = 0;
    final client = _client((_) {
      calls++;
      return upload.future;
    });

    await tester.pumpWidget(_app(client, picker));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();

    final Finder submit = find.byKey(const Key('identify-submit'));
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(submit);
      await tester.tap(submit);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();

    expect(calls, 1);

    await tester.runAsync(() async {
      upload.complete(http.Response(_matchedBody, 200, headers: _jsonHeaders));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('Likely match found'), findsOneWidget);
  });

  testWidgets('a matched candidate reflects and toggles shared Favorites', (
    tester,
  ) async {
    final store = FavoritesStore(
      InMemoryFavoritesRepository(
        initial: <PlaceSummary>[testPlace(providerPlaceId: 'identify-place-1')],
      ),
    );
    addTearDown(store.dispose);
    await store.load();
    final picker = _FakeImagePicker(result: picked);
    final client = _client(
      (_) async => http.Response(_matchedBody, 200, headers: _jsonHeaders),
    );

    await tester.pumpWidget(_app(client, picker, favoritesStore: store));
    await _tapKey(tester, 'identify-gallery');
    await tester.pumpAndSettle();
    await _submitIdentify(tester);
    await tester.pumpAndSettle();

    expect(find.text('Likely match found'), findsOneWidget);
    final Finder toggle = find.byKey(
      const Key('favorite-toggle-identify-place-1'),
    );
    expect(
      find.descendant(of: toggle, matching: find.byIcon(Icons.favorite)),
      findsOneWidget,
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(store.isFavorite('identify-place-1'), isFalse);
    expect(
      find.descendant(of: toggle, matching: find.byIcon(Icons.favorite_border)),
      findsOneWidget,
    );

    // Saving again from the Identify candidate works without leaving the result view.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(store.isFavorite('identify-place-1'), isTrue);
    expect(find.text('Likely match found'), findsOneWidget);
  });

  testWidgets(
    'a matched candidate adds itself to the shared Compare selection',
    (tester) async {
      final compareStore = CompareStore();
      addTearDown(compareStore.dispose);
      final picker = _FakeImagePicker(result: picked);
      final client = _client(
        (_) async => http.Response(_matchedBody, 200, headers: _jsonHeaders),
      );

      await tester.pumpWidget(_app(client, picker, compareStore: compareStore));
      await _tapKey(tester, 'identify-gallery');
      await tester.pumpAndSettle();
      await _submitIdentify(tester);
      await tester.pumpAndSettle();

      final Finder toggle = find.byKey(
        const Key('compare-toggle-identify-place-1'),
      );
      expect(find.text('In compare'), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(compareStore.count, 1);
      expect(compareStore.isSelected('identify-place-1'), isTrue);
      expect(find.text('In compare'), findsOneWidget);
      expect(find.text('Likely match found'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(compareStore.isEmpty, isTrue);
      expect(compareStore.isSelected('identify-place-1'), isFalse);
      expect(find.text('In compare'), findsNothing);
    },
  );
}
