import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/models/identify_response.dart';

Map<String, dynamic> _place({
  String id = 'identify-place-1',
  String name = 'Picnic Grove',
  String? category = 'nature',
  String? address = 'Picnic Grove, Tagaytay, 4120 Cavite, Philippines',
}) {
  return <String, dynamic>{
    'provider_place_id': id,
    'name': name,
    'app_category': category,
    'address': address,
    'latitude': 14.12474240750571,
    'longitude': 120.99860296217632,
    'distance_meters': null,
  };
}

Map<String, dynamic> _response({
  String outcome = 'matched',
  List<Map<String, dynamic>>? matches,
}) {
  return <String, dynamic>{
    'outcome': outcome,
    'matches':
        matches ??
        <Map<String, dynamic>>[
          <String, dynamic>{
            'place': _place(),
            'match_reasons': <String>[
              'Visible name matches the provider place name.',
            ],
          },
        ],
    'area': 'Tagaytay City',
    'attribution': <String>[
      '© OpenStreetMap contributors',
      'Powered by Geoapify',
    ],
  };
}

void main() {
  test('parses all four supported outcomes', () {
    const expected = <String, IdentifyOutcome>{
      'matched': IdentifyOutcome.matched,
      'possible_matches': IdentifyOutcome.possibleMatches,
      'insufficient_evidence': IdentifyOutcome.insufficientEvidence,
      'no_matches': IdentifyOutcome.noMatches,
    };

    for (final entry in expected.entries) {
      final response = IdentifyResponse.fromJson(
        jsonDecode(jsonEncode(_response(outcome: entry.key)))
            as Map<String, dynamic>,
      );
      expect(response.outcome, entry.value, reason: entry.key);
      expect(response.area, 'Tagaytay City');
      expect(response.attribution, hasLength(2));
    }
  });

  test('maps an unknown outcome explicitly instead of matched', () {
    final response = IdentifyResponse.fromJson(
      _response(outcome: 'future_outcome'),
    );

    expect(response.outcome, IdentifyOutcome.unknown);
    expect(response.outcome, isNot(IdentifyOutcome.matched));
  });

  test('parses candidates, optional fields, and match reasons', () {
    final response = IdentifyResponse.fromJson(
      _response(
        outcome: 'possible_matches',
        matches: <Map<String, dynamic>>[
          <String, dynamic>{
            'place': _place(category: null, address: null),
            'match_reasons': <String>['Shared place-type signal.'],
          },
          <String, dynamic>{
            'place': _place(id: 'identify-place-2', name: 'Second Place'),
            'match_reasons': const <String>[],
          },
        ],
      ),
    );

    expect(response.outcome, IdentifyOutcome.possibleMatches);
    expect(response.matches, hasLength(2));

    final first = response.matches.first;
    expect(first.place.providerPlaceId, 'identify-place-1');
    expect(first.place.category, isNull);
    expect(first.place.address, isNull);
    expect(first.matchReasons, <String>['Shared place-type signal.']);

    final second = response.matches[1];
    expect(second.place.name, 'Second Place');
    expect(second.matchReasons, isEmpty);
  });

  test('treats omitted match_reasons as an empty list', () {
    final response = IdentifyResponse.fromJson(
      _response(
        matches: <Map<String, dynamic>>[
          <String, dynamic>{'place': _place()},
        ],
      ),
    );

    expect(response.matches.single.matchReasons, isEmpty);
  });

  test('accepts empty matches for no-evidence outcomes', () {
    final response = IdentifyResponse.fromJson(
      _response(outcome: 'insufficient_evidence', matches: const []),
    );

    expect(response.outcome, IdentifyOutcome.insufficientEvidence);
    expect(response.matches, isEmpty);
  });

  test('rejects malformed responses', () {
    final invalid = <Map<String, dynamic>>[
      <String, dynamic>{},
      _response()..['outcome'] = 42,
      _response()..['matches'] = 'not a list',
      _response()..['area'] = '',
      _response()..['attribution'] = <Object>[1],
      _response(matches: <Map<String, dynamic>>[<String, dynamic>{}]),
      _response(
        matches: <Map<String, dynamic>>[
          <String, dynamic>{'place': <String, dynamic>{}, 'match_reasons': []},
        ],
      ),
      _response(
        matches: <Map<String, dynamic>>[
          <String, dynamic>{
            'place': _place(),
            'match_reasons': <Object>[1, 2],
          },
        ],
      ),
    ];

    for (final body in invalid) {
      expect(
        () => IdentifyResponse.fromJson(body),
        throwsFormatException,
        reason: jsonEncode(body),
      );
    }
  });
}
