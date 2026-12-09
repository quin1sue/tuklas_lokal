# Tuklas Lokal — FastAPI Backend

Local backend for the frozen submission. It validates requests, enforces the Tagaytay City boundary,
calls Geoapify for place and walking/driving route data, and calls Gemini for image clue extraction.
Flutter consumes only app-owned schemas.

Read [`AGENTS.md`](AGENTS.md) before changing this directory. Product scope is in
[`../docs/MVP.md`](../docs/MVP.md); architecture is in [`../docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md).

## Status (offline suite plus live backend smoke, updated 2026-12-06)

| Endpoint | Status | Notes |
|---|---|---|
| `GET /health` | Verified offline | Liveness only |
| `GET /api/v1/scope/check` | Verified offline | Tagaytay point-in-polygon |
| `GET /api/v1/places/search` | **Live smoke passed** | Normalized results, boundary enforced |
| `GET /api/v1/places/{provider_place_id}` | **Live smoke passed; Commons fallback offline-tested** | Provider details, local scope check, optional Geoapify/Wikimedia image |
| `POST /api/v1/identify` | **Live smoke passed** | Synthetic sign image; real-photo accuracy unverified |
| `POST /api/v1/routes` | **Implemented; offline tests plus a live provider check** | Walking/driving route, Tagaytay destination, normalized LineString |
| `GET /api/v1/discover/nearby` | **Implemented, deferred** | Retained code; not a submission feature; do not extend |

The suite has **396 offline tests**. Live Geoapify Search and Place Details passed on 2026-12-01, a
live Identify smoke test with a generated sign image passed, and live walking and driving routes
were checked on 2026-12-06. A 2026-12-09 Commons smoke test resolved one destination and accepted
one candidate, but the image download returned HTTP 429, so successful live image retrieval and
visual relevance remain unverified. Real-photo Identify accuracy and physical-device routing remain
unverified.
CORS is not configured; native Android does not need it.

## Identify contract

`POST /api/v1/identify`, `multipart/form-data`, required `image`.

- JPEG, PNG, or WebP.
- Default cap: 8 MiB and 40,000,000 decoded pixels.
- Bytes are fully decoded and the detected format must match the declared MIME type.
- Uploads are not persisted or logged.

Success `200`:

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

Outcomes: `matched`, `possible_matches`, `insufficient_evidence`, `no_matches`. There is no confidence
percentage or score.

Errors: `invalid_image` 422, `ai_error` 502, `provider_error` 502, `provider_timeout` 504,
`quota_exceeded` 429. Missing images use the existing `invalid_request` 422 envelope.

Gemini extracts only clues (`visible_name`, visible text, place type, visual/landmark clues, search
keywords). Candidate place facts come only from Geoapify. Up to two searches (`limit=10`) reuse
`search_places()` and its Tagaytay enforcement; candidates are deduplicated and ranked by normalized
name, token overlap, and category consistency. See [`../docs/AI_SCANNER.md`](../docs/AI_SCANNER.md).

## Route contract

`POST /api/v1/routes`, JSON body:

```json
{
  "origin": {"latitude": 14.1380464, "longitude": 120.8554205},
  "destination": {"latitude": 14.1175347, "longitude": 120.9619564},
  "profile": "walking"
}
```

- `profile` is exactly `walking` or `driving`.
- Both coordinates must be finite WGS84 values. Only the destination must be inside Tagaytay; an
  origin outside the city is allowed.
- The route is calculated by Geoapify with `mode=walk` or `drive`; the app never calls Routing.
- A POST body keeps the precise origin out of URLs. The origin and route are not logged or stored.
- A provider `400`, empty route, or other no-route outcome becomes `no_results` 404.

Success `200`:

```json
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
```

`distance_meters` and `duration_seconds` are provider values; geometry is a validated flattened
LineString in GeoJSON longitude/latitude order. Errors use the standard envelope: `invalid_request`
422, `out_of_scope` 422, `no_results` 404, `quota_exceeded` 429, `provider_timeout` 504, and
`provider_error` 502. Raw provider messages, keys, and coordinates do not appear in responses or
logs.

## Other endpoint contracts

### `GET /api/v1/places/search`

- `name` optional, 1–100 chars.
- `category` optional: `food`, `cafes`, `nature`, `scenic_spots`, `shopping`, `attractions`,
  `study_spots`, `hangout`.
- `latitude`/`longitude` optional pair for distance ranking; must be inside Tagaytay.
- `limit` 1–50, default 20.
- At least one of `name`/`category` required.
- Returns `places`, `count`, `area`, `attribution`.

### `GET /api/v1/places/{provider_place_id}`

Opaque URL-safe id, 3–2048 chars. Returns one normalized place plus area and attribution. Details
coordinates are checked against Tagaytay. The optional image prefers a safe Geoapify
`wiki_and_media.image`; otherwise a bounded, cached Wikimedia Commons lookup may supply one image
only after conservative title/description, Tagaytay/geographic, HTTPS-host, MIME, creator, and
license checks. Commons timeouts and errors never fail Details. Text matching is not visual
verification.

### Deferred nearby endpoint

`GET /api/v1/discover/nearby` remains registered from an earlier slice. It is not part of the
submission, has no Flutter target, and must not be extended.

## Layout

```
api/
├── pyproject.toml, uv.lock
├── .env.example
├── src/api/
│   ├── main.py                    # app, lifespan, shared clients
│   ├── core/                      # settings, logging, errors
│   ├── routers/                   # health, scope, places, identify, discover (deferred)
│   ├── schemas/                   # app-owned contracts
│   ├── services/                  # search, details, image validation/relevance/cache, matching
│   ├── integrations/              # geoapify.py, geoapify_routing.py, gemini.py, wikimedia.py
│   ├── utils/geo.py
│   └── content/                   # Tagaytay boundary + provenance
└── tests/                         # offline pytest suite
```

## Commands

```bash
cd api
uv sync --locked
uv run uvicorn api.main:app --reload       # http://127.0.0.1:8000
uv run pytest                              # 396 offline tests
curl http://127.0.0.1:8000/health
curl 'http://127.0.0.1:8000/api/v1/places/search?name=Picnic%20Grove&limit=10'
curl -F 'image=@/path/to/tagaytay-place.jpg' http://127.0.0.1:8000/api/v1/identify
```

For a physical Android device, bind beyond loopback explicitly (for example
`uv run uvicorn api.main:app --host 0.0.0.0 --port 8000`) and use the host LAN address. Do not expose
the server publicly. See `../docs/PROJECT_SETUP.md` for Android `INTERNET`/cleartext gaps.

Interactive docs: `http://127.0.0.1:8000/docs`.

## Dependencies

- `fastapi[standard]` — API, validation, multipart parsing.
- `httpx` — Geoapify HTTP client.
- `google-genai` — maintained Gemini SDK and structured output.
- `pillow` — decode/verify images rather than trusting MIME types.
- `pydantic-settings` — environment configuration.
- `pytest` (dev) — offline tests.

Dependencies were added through `uv add`; `uv.lock` is generated by `uv`.

## Configuration

Copy `.env.example` to `.env`; `.env` is git-ignored.

| Variable | Required | Purpose |
|---|---|---|
| `GEOAPIFY_PLACES_API_KEY` | yes | Places search and routing; startup requires it |
| `GEOAPIFY_PLACE_DETAILS_API_KEY` | no | Falls back to the Places key |
| `WIKIMEDIA_COMMONS_API` | no | HTTPS MediaWiki endpoint; defaults to Commons |
| `AI_API_KEY` | for Identify | Gemini credential; missing key returns `ai_error` |
| `AI_MODEL` | no | Default `gemini-3.5-flash-lite` |
| `AI_TIMEOUT_SECONDS` | no | Default 30 seconds |
| `AI_MAX_IMAGE_BYTES` | no | Default 8 MiB |
| `AI_MAX_IMAGE_PIXELS` | no | Default 40 million |
| `GEOAPIFY_GEOCODING_API_KEY` | no | Unused/deferred |

Never log or return keys, provider URLs, image bytes, or provider messages. Geoapify calls send the
key in the `x-api-key` header, and log rendering also redacts key-like query parameters. No map-tile
key belongs in the backend.

## Verification limitations

- No live Gemini, Geoapify, or Wikimedia request is part of the default suite.
- Search, Details, and Identify plumbing passed live smoke tests on 2026-12-01. One live Geoapify
  routing request was checked on 2026-12-06; no route was verified on a physical device.
- The Commons fallback has no live-provider verification. Relevance is filename/description text
  matching, not image recognition, so a rejected candidate may still be relevant and a passing
  candidate may still be mislabelled.
- Identify used a synthetic sign image; real-photo accuracy and the other three outcomes remain
  unverified.
- Flutter and Android integration have not started.
- No linter/type checker is configured.
