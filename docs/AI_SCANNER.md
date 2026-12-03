# AI Place Identification

**Status:** Backend implemented and verified offline on 2026-12-01. Live Geoapify Search and Place
Details passed, and a live Identify smoke test with real Gemini credentials passed using a synthetic
sign image. The Flutter Identify journey (system camera/gallery, preview, multipart upload, four
outcome views, candidate details) was implemented on 2026-12-02 and tested offline. Real-photo
accuracy and on-device capture remain unverified.

The endpoint is `POST /api/v1/identify`. Gemini extracts only visible clues; Geoapify supplies all
candidate place facts. The backend validates the image, enforces the Tagaytay boundary through the
existing search service, deduplicates candidates, and applies deterministic ranking.

Verified provider facts:
- The maintained Python SDK is `google-genai` (resolved here to `3.6.1`).
- `gemini-3.5-flash-lite` is image-capable and supports structured output.
- Inline image bytes use `types.Part.from_bytes`; structured output uses a Pydantic schema with
  `response_mime_type="application/json"`.

The model remains configurable through `AI_MODEL`.

## API contract

### Request

`POST /api/v1/identify`

Content type: `multipart/form-data`.

| Field | Required | Contract |
|---|---:|---|
| `image` | yes | JPEG, PNG, or WebP; maximum 8 MiB and 40,000,000 decoded pixels by default |

The bytes must decode as a real image with a format matching the declared content type. Empty,
corrupt, mismatched, oversized, or unsupported uploads return `invalid_image` 422. Images are not
persisted or logged. A missing form field is handled by FastAPI as `invalid_request` 422.

### Success response — `200`

```json
{
  "outcome": "matched",
  "matches": [
    {
      "place": {
        "provider_place_id": "opaque-id",
        "name": "Provider place name",
        "app_category": "cafes",
        "address": "Provider address or null",
        "latitude": 14.0,
        "longitude": 121.0,
        "distance_meters": null
      },
      "match_reasons": ["Visible name exactly matches the provider place name."]
    }
  ],
  "area": "Tagaytay City",
  "attribution": ["© OpenStreetMap contributors", "Powered by Geoapify"]
}
```

`outcome` values:
- `matched` — one strong, clearly separated candidate.
- `possible_matches` — candidates exist but evidence is ambiguous; up to five are returned.
- `insufficient_evidence` — no usable text, name, keyword, or category clue; no provider call.
- `no_matches` — usable clues were extracted, but no acceptable Tagaytay candidate was found.

`matches` is empty for `insufficient_evidence` and `no_matches`. There is no confidence percentage
or numeric score in the public response.

### Errors

| Status | Code | Cause |
|---:|---|---|
| 422 | `invalid_image` | Empty, unsupported, corrupt, mismatched, or oversized image |
| 422 | `invalid_request` | Missing form field or malformed request |
| 502 | `ai_error` | Gemini failure, timeout, invalid output, or missing AI configuration |
| 502 | `provider_error` | Geoapify failure or malformed payload |
| 504 | `provider_timeout` | Geoapify timeout |
| 429 | `quota_exceeded` | Geoapify quota/rate limit |

All errors use `{"error":{"code","message","details"}}`. Provider messages, keys, prompts, and image
bytes are never returned or logged.

## Flutter client behavior

- `image_picker` 1.2.4 opens the Android system camera app or Photo Picker. The app declares no
  `CAMERA` or storage permission and does not implement a custom camera UI.
- After selection, the image is previewed locally. The user can retake, replace, discard, or submit;
  nothing is uploaded until the user taps **Identify place**.
- Submission is `multipart/form-data` with the file in field `image` and a declared `image/jpeg`,
  `image/png`, or `image/webp` content type. The file is streamed from its temporary path; the app
  does not persist it.
- The client pre-checks the detected type and the backend default 8 MiB cap to avoid a wasted upload.
  The backend remains authoritative for byte size, decoded pixels, format consistency, and content.
- Cancelling the picker is not an error. Permission denial, unreadable files, unsupported types, and
  oversized files get user-facing messages without raw platform details.
- The four outcomes map to distinct views. `matched` shows one candidate and its backend reasons;
  `possible_matches` labels candidates as unconfirmed; `insufficient_evidence` and `no_matches` are
  successful outcomes with another-photo actions, not API errors. Unknown future outcomes are shown
  as an unrecognized result and never as a match. No confidence percentage is displayed.
- Candidates reuse the existing Place Details screen and pass the exact `provider_place_id` from the
  Identify response. The id is opaque and is not assumed to match any other endpoint's id.

## Gemini clue schema

The backend sends this small Pydantic schema as structured output and re-validates the result:

```json
{
  "visible_name": "Example Cafe",
  "visible_text": ["Example Cafe", "Coffee"],
  "place_type": "cafe",
  "visual_clues": ["green awning"],
  "landmark_clues": [],
  "search_keywords": ["Example Cafe", "coffee shop"]
}
```

`place_type` is one of `cafe`, `restaurant`, `attraction`, `scenic_spot`, `nature`, `shopping`,
`hotel`, or `unknown`.

Rules:
- Every value is untrusted model output.
- `visible_name` may be `null`; the prompt forbids guessing an unreadable name.
- No addresses, coordinates, opening hours, ratings, provider ids, or place facts are accepted from
  Gemini.
- Empty strings, duplicate list items, and `unknown`/`null`-like names are cleaned before use.
- Malformed output or SDK failure becomes `ai_error`; it never falls through as a successful
  no-match.

## Candidate retrieval

The workflow uses at most two bounded Geoapify searches, each with `limit=10`:

1. Prefer `visible_name` as a name query.
2. If no name is usable but the place type maps to an app category, browse that category.
3. Add at most one supplementary name query from `search_keywords`, then `visible_text`, excluding a
   term identical to the visible name.

Every query goes through the existing `search_places()` service, so the Tagaytay polygon filter,
local point-in-polygon check, category mapping, normalization, and Geoapify error translation are
reused unchanged. Results are deduplicated by `provider_place_id`.

Out-of-boundary candidates are dropped before ranking. No AI-generated coordinates are used.

## Deterministic ranking

Signals, in order:
1. Exact normalized visible name versus provider name.
2. Provider name containing the visible name, or vice versa, for a non-trivial name.
3. Shared significant words between visible name/text/keywords/landmarks and the provider
   name/address.
4. Place-type consistency with the provider's mapped app category.
5. Deterministic tie-break by provider id.

Normalization lowercases, removes accents/punctuation, collapses whitespace, drops stopwords, and
ignores one-character tokens. Generic names such as `cafe`, `restaurant`, `hotel`, `shop`, and `park`
cannot produce a strong single match on their own.

No embeddings, LLM reranking, ratings, reviews, photos, or confidence percentages are used.

## Outcome rules

- `matched`: the top candidate has a strong non-generic name signal, score at least 80, and leads the
  runner-up by at least 15 points. Only the top candidate is returned.
- `possible_matches`: candidates exist but do not meet the strong/clear rule; up to five are returned.
- `insufficient_evidence`: no usable clue remains after cleanup.
- `no_matches`: searches produced no in-scope candidates.

This is a heuristic. It avoids selecting a false positive just to return a result.

## Configuration

| Variable | Default | Purpose |
|---|---|---|
| `AI_API_KEY` | unset | Gemini credential; Identify returns `ai_error` when unset |
| `AI_MODEL` | `gemini-3.5-flash-lite` | Image-capable model |
| `AI_TIMEOUT_SECONDS` | `30` | Whole Gemini call budget |
| `AI_MAX_IMAGE_BYTES` | `8388608` | Upload byte cap |
| `AI_MAX_IMAGE_PIXELS` | `40000000` | Decoded pixel cap |

The key is backend-only. It must never be placed in Flutter, Git, logs, screenshots, or errors.
Geoapify credentials are sent in the documented `x-api-key` header, and the backend log formatter
redacts key-like query parameters as an additional safeguard.

## Verification status

Implemented and covered offline:
- Valid image decoding and MIME/format consistency.
- Empty, unsupported, corrupt, mismatched, oversized-image, and pixel-limit rejection.
- Gemini valid output, parsed/text fallback, malformed output, exception, timeout, and SDK close.
- Visible-name and category searches, two-query cap, deduplication, and no-evidence short-circuit.
- Exact/strong, ambiguous, generic-name, tie-break, and no-candidate outcomes.
- API success, invalid image, missing image, AI failure, provider failure, out-of-scope candidates,
  and insufficient-evidence responses.

Verification limits:
- The live smoke used a generated sign image, not a real Tagaytay photograph; accuracy on real photos
  is unverified.
- Only the `matched` outcome was observed live; the other three outcomes are covered offline.
- Flutter camera/gallery/upload integration is implemented and covered by offline tests with a fake
  picker and mocked HTTP; no real camera, gallery, or device run has been performed yet.
- No real-photo end-to-end test has been run, so accuracy on real Tagaytay photos is unverified.

Manual live smoke-test steps are in [`PROJECT_SETUP.md`](PROJECT_SETUP.md).
