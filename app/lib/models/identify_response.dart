import 'place_search_response.dart';

/// The four outcomes the backend can return, plus an explicit local fallback.
///
/// An unrecognized future outcome becomes [unknown] so the UI cannot mistake it for a successful
/// match. It is never mapped to [matched].
enum IdentifyOutcome {
  matched('matched'),
  possibleMatches('possible_matches'),
  insufficientEvidence('insufficient_evidence'),
  noMatches('no_matches'),
  unknown('unknown');

  const IdentifyOutcome(this.value);

  final String value;

  static IdentifyOutcome fromJson(Object? value) {
    if (value is! String) {
      throw const FormatException('outcome must be a string.');
    }
    for (final outcome in IdentifyOutcome.values) {
      if (outcome != IdentifyOutcome.unknown && outcome.value == value) {
        return outcome;
      }
    }
    return IdentifyOutcome.unknown;
  }
}

/// One provider-backed candidate and the deterministic reasons the backend included it.
class IdentifyMatch {
  const IdentifyMatch({required this.place, required this.matchReasons});

  final PlaceSummary place;
  final List<String> matchReasons;

  factory IdentifyMatch.fromJson(Map<String, dynamic> json) {
    final Object? place = json['place'];
    final Object? reasons = json['match_reasons'];

    if (place is! Map<String, dynamic>) {
      throw const FormatException('Each match must contain a place object.');
    }
    final List<String> matchReasons;
    if (reasons == null) {
      matchReasons = const <String>[];
    } else if (reasons is List && reasons.every((item) => item is String)) {
      matchReasons = reasons.cast<String>().toList(growable: false);
    } else {
      throw const FormatException(
        'match_reasons must be a list of strings when present.',
      );
    }

    return IdentifyMatch(
      place: PlaceSummary.fromJson(place),
      matchReasons: matchReasons,
    );
  }
}

/// The app-owned Identify response, including the attribution the UI must display.
class IdentifyResponse {
  const IdentifyResponse({
    required this.outcome,
    required this.matches,
    required this.area,
    required this.attribution,
  });

  final IdentifyOutcome outcome;
  final List<IdentifyMatch> matches;
  final String area;
  final List<String> attribution;

  factory IdentifyResponse.fromJson(Map<String, dynamic> json) {
    final Object? matches = json['matches'];
    final Object? area = json['area'];
    final Object? attribution = json['attribution'];

    if (matches is! List) {
      throw const FormatException('matches must be a list.');
    }
    if (area is! String || area.isEmpty) {
      throw const FormatException('area must be a non-empty string.');
    }
    if (attribution is! List || attribution.any((item) => item is! String)) {
      throw const FormatException('attribution must be a list of strings.');
    }

    return IdentifyResponse(
      outcome: IdentifyOutcome.fromJson(json['outcome']),
      matches: matches
          .map(
            (item) => IdentifyMatch.fromJson(
              item is Map<String, dynamic>
                  ? item
                  : throw const FormatException(
                      'Each match must be an object.',
                    ),
            ),
          )
          .toList(growable: false),
      area: area,
      attribution: attribution.cast<String>().toList(growable: false),
    );
  }
}
