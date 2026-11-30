# Architecture

**Status:** Baseline architecture for the Geoapify-based MVP. Items marked **Unverified** or
**Pending** are not settled facts.

## Architecture goals
- Understandable for a student developer.
- Small, feature-oriented modules.
- Vertical-slice implementation.
- Backend used for secret-bearing integrations, geographic enforcement, and AI orchestration.
- No database until a feature requires one.
- Clear boundaries between UI, application logic, data access, and external APIs.

## High-level topology
```
Flutter (Android) client
  ├── FastAPI backend (local)
  │     ├── Geoapify Places API        (nearby / category / name search)
  │     ├── Geoapify Geocoding API     (resolve text areas inside Tagaytay)
  │     ├── Geoapify Place Details API (one place by id)
  │     └── Vision AI provider         (image clue extraction only)
  └── Geoapify Map Tiles (direct, public client key)  ← documented exception
```

Personal settings/favorites/comparison state are device-local. There is no backend database and no
public deployment.

## Why the backend sits in front of Geoapify
1. **Secrets.** A key embedded in an APK is extractable. Provider and AI keys stay on the server.
2. **Enforcement.** The Tagaytay-only rule is a product rule; it needs one authoritative place to be
   checked, independent of client behaviour.
3. **Normalization.** Geoapify returns GeoJSON `FeatureCollection` objects with OSM-specific
   category keys. The app should consume one stable, app-owned contract, not raw provider payloads.
4. **Cost control.** Centralizing queries lets the backend bound `limit`, reject out-of-scope
   requests before spending credits, and add caching/debouncing later.
5. **Testability.** External calls can be mocked at one boundary.

## Geographic enforcement — the core domain rule
Two layers, both present, with the backend as authority (see PRD §7):

**Layer 1 — provider-side filtering.** Geoapify Places accepts a spatial constraint (required: at
least one of `filter` or `bias`). Verified filter forms:
- `circle:lon,lat,radiusMeters`
- `rect:lon1,lat1,lon2,lat2`
- `place:<placeId>` — a boundary returned by a Geoapify API (cities included)
- `geometry:<32-char hex id>` — a previously stored geometry (no inline GeoJSON in this form)
- `countrycode:<codes>`
- Inline `Polygon`/`MultiPolygon` via a **POST** request body (no stored geometry needed; the
  current reference documents a limit of 10,000 source coordinates per request)

`bias` only reorders results and never excludes them, so it cannot enforce scope alone.

**Layer 2 — backend validation.** The backend holds the supported Tagaytay area as a checked-in
GeoJSON artifact and:
- validates that the requested search or nearby origin is inside the area, with no geodesic buffer;
- performs a point-in-polygon check on every returned place before it reaches Flutter;
- applies the nearby radius locally after the provider query, so a place inside the radius but
  outside Tagaytay is still rejected;
- returns a distinct out-of-scope error/empty reason rather than an empty list with no explanation.

Provider filtering is an optimization and a data-source guarantee; our check is the contract. If
Geoapify's boundary disagrees with ours, ours wins and the discrepancy is logged (without personal
data) for review.

**Boundary data custody (Accepted — D-013).** The polygon is the OpenStreetMap administrative
boundary of Tagaytay City (OSM relation 1491134, ODbL 1.0), retrieved 2026-11-29 and checked in at
`api/src/api/content/geo/tagaytay_city_boundary.geojson` with provenance in the adjacent
`tagaytay_city_boundary.SOURCE.md`. No coordinates are written by hand or invented. The backend
validates and caches it at startup (`content/loader.py`) and enforces scope with
`utils/geo.point_in_polygon` via `services/scope.py`. Place search also sends the polygon to Geoapify
as an inline POST `filter` (D-017); local validation remains the contract either way.

## Flutter responsibilities
- Screens and UI widgets; navigation.
- Camera/gallery picker.
- Foreground location permission and coordinates.
- Map rendering and markers (direct tile requests — the one allowed external call).
- State management.
- HTTP requests to **our** backend only.
- Local persistence for interests/favorites/comparison selections.
- Comparison UI and comparison state.
- Displaying attribution supplied by the backend.
- Loading/empty/error/retry/permission-denied states.

Flutter never calls Geoapify Places, Geocoding, Place Details, or AI APIs. It never stores a private
provider key.

### Map rendering (exception, Pending decision)
Rendering a map requires tiles, and tiles are fetched by the client. Options:
- `flutter_map` + Geoapify **raster** tile URLs (`/v1/tile/{style}/{z}/{x}/{y}@2x.png`) — simple,
  no native SDK, works on Android; a new package must be justified when added.
- A vector style renderer consuming Geoapify `style.json` (heavier; native dependency).

Either way the tile key is **public**: it ships in the APK and can be extracted. Geoapify documents
key restrictions for IP addresses, HTTP referrers, and allowed origins only — there is **no
documented Android package restriction**, so this key is not protected by app identity. Mitigations:
use a separate key, keep it out of Git, rely on the Free plan's daily quota, and rotate it if abused.

## Backend responsibilities
- API routes and contracts.
- Configuration and secret handling.
- Geoapify integration (Places, Geocoding, Place Details).
- Tagaytay geographic enforcement.
- AI provider integration and AI response validation.
- Scanner orchestration.
- Candidate matching and ranking.
- Curated content loading from JSON.
- Error mapping and logging without secrets or unnecessary personal data.

## Backend layers
Add a layer only when a slice needs it; do not scaffold empty packages.

| Layer | Responsibility | Example modules |
|---|---|---|
| API/router | HTTP surface, status codes, dependency wiring | `api/routers/places.py` |
| Schema | Pydantic request/response contracts (app-owned) | `api/schemas/place.py` |
| Service | Orchestration and business rules (scope checks, ranking, confidence) | `api/services/discover.py` |
| Provider/integration | Geoapify and AI HTTP clients, provider DTO parsing | `api/integrations/geoapify.py` |
| Configuration | Settings from environment, validated at startup | `api/src/api/core/config.py` |
| Content | Checked-in JSON/GeoJSON (curated places, boundary) | `api/content/` |
| Utility | Only genuinely shared helpers (e.g. geo math) | `api/utils/geo.py` |

Rules of thumb:
- Routes stay thin: validate → call service → map errors → return schema.
- Services do not build provider URLs or know auth details.
- Integrations do not decide product policy (e.g. they never decide whether a place is in scope).
- Provider response objects are parsed into provider DTOs, then normalized into app schemas.

> Current repository note: settings now live at `api/src/api/core/config.py` and use the
> `.env.example` names (`APP_ENV`, `LOG_LEVEL`, `API_HOST`, `API_PORT`, `GEOAPIFY_*_API_KEY`,
> `AI_API_KEY`); the old `map_tiles_key` field was removed because tiles are a client concern. See
> `DECISIONS.md` D-016 for the package layout. Implemented routes are `GET /health` (liveness, no
> provider call), `GET /api/v1/scope/check`, `GET /api/v1/places/search`, and
> `GET /api/v1/places/{provider_place_id}` (both Geoapify).

## Backend request flow — scope check (implemented)
1. Flutter sends a candidate coordinate as named `latitude`/`longitude` query parameters.
2. FastAPI validates the numeric range (`-90..90`, `-180..180`); failures become the `invalid_request`
   envelope with per-field issues, never the submitted value.
3. The boundary dependency returns the cached, startup-validated polygon; no file I/O per request.
4. The service performs a point-in-polygon check and returns `in_scope` plus the area name and the
   OSM attribution.
5. Discovery/search later call the same service, but convert a negative result into an
   `out_of_scope` error instead of a successful `false`.

## Backend request flow — place search (implemented)
1. Flutter calls `GET /api/v1/places/search` with `name`, `category`, both, or neither plus an
   optional `latitude`/`longitude` origin and a `limit` of 1–50 (default 20). A name and/or category
   is required; an origin must be supplied as a complete pair.
2. FastAPI validates types, ranges, and the app category enum. Missing search terms and half an
   origin become the `invalid_request` envelope.
3. The service rejects an out-of-scope origin with `out_of_scope` *before* any provider call, then
   maps the app category to verified Geoapify keys and calls the injected client.
4. The integration sends `POST /v2/places` with the boundary as an inline polygon filter, an
   optional name, the category keys, a bounded limit, and an optional proximity bias. It translates
   timeouts, 429s, transport failures, and malformed payloads into app errors.
5. The service point-in-polygon tests every returned feature, logs the count of dropped places, and
   normalizes the rest into app-owned `PlaceSummary` objects. No-results is `200` with an empty
   `places` list; raw Geoapify category keys and payloads never reach the client.
6. The response carries the area name and the required OSM/Geoapify attribution.

**Category mapping.** `services/categories.py` maps the eight app categories to verified Geoapify
`PlaceCategory` keys (833-key enum checked 2026-11-30). Broad parents are used deliberately for
recall (`natural`, `catering.cafe`), while leaves are used where precision matters
(`natural.mountain.peak`, `catering.cafe.coffee_shop`). A category request sends its mapped keys as
an OR union; Geoapify matches any of them, and every result still passes the local Tagaytay check.
Reverse mapping picks the first app category in declaration order, while an explicitly requested
category overrides it. Category search remains best-effort: OSM may omit a place or tag a similar
place differently, so results are relevant candidates, not an exact type guarantee.

## Backend request flow — place details (implemented)
1. Flutter calls `GET /api/v1/places/{provider_place_id}` with the opaque `provider_place_id` from a
   search result. The path parameter is 3–2048 characters and restricted to URL-safe characters, so
   a malformed id fails as `invalid_request` before any provider call.
2. The service asks the injected Geoapify client for Place Details by `id`, omitting `features` so
   the documented default (`details`) applies and no paid extra feature is requested.
3. The integration parses the documented `FeatureCollection` fields — `properties.lat`/`lon`,
   address, categories, website, `opening_hours`, description. Geometry is ignored for coordinates
   because it may be a Polygon or another type. Timeout, 429, transport, other non-200, and malformed
   payloads become app errors; `400`/`404` and an empty `features` list mean "place unavailable".
4. The service point-in-polygon tests the provider coordinates with the same Tagaytay boundary used
   by search. A `place_id` is not proof of location: an out-of-area place returns `out_of_scope`.
5. The response is one app-owned `PlaceDetail` plus the area name and attribution. Raw provider
   fields and unsupported data (ratings, price level, unenumerated contact/facility sub-fields) are
   not exposed.

## Backend request flow — nearby (implemented)
1. Flutter sends the required WGS84 origin, optional app category, radius in metres, and limit.
2. Route validates coordinate ranges, the app category, `radius_m` (100–10,000), and `limit`
   (1–50).
3. Service checks the origin against the Tagaytay area → `out_of_scope` before any provider call.
4. Service reuses `POST /v2/places` with the union or requested mapped categories, the Tagaytay
   polygon filter, no name, the app limit, and `bias=proximity` from the exact origin. Geoapify's
   circle filter is verified but not combined here: a POST body accepts one structured filter, and
   the city polygon is the more valuable provider-side constraint.
5. Integration performs the HTTP call with the shared client, timeout, and error translation, then
   parses the GeoJSON response.
6. Service rejects invalid coordinates, places outside Tagaytay, category mismatches, and places
   beyond the radius (with a 0.5 m floating-point tolerance). It computes haversine distance in
   metres from the exact origin, sorts nearest first with provider id as the tie-break, and applies
   the limit after filtering.
7. Response is a `NearbyResponse` containing normalized `NearbyPlace` results, count, area, and
   attribution. The radius is a search aid, never the boundary.

## Backend request flow — scanner
1. Client sends image, optional coordinates, and optional manually selected area.
2. Route validates input and size/type constraints.
3. Service calls the AI provider to extract clues (not to claim an actual location).
4. Service converts clues into Geoapify queries (name/category) bounded to the Tagaytay area.
5. Provider search returns candidate place records.
6. Matching module ranks candidates using visible-name/text similarity, category match, and
   proximity when context is available.
7. Confidence policy decides: likely candidate, alternatives, or low-confidence/no-match.
8. Response schema is returned to the client.

## API contracts (initial conceptual endpoints; not final)
- `GET /health` — local backend liveness (implemented; no provider calls).
- `GET /api/v1/scope/check` — coordinates → `in_scope` against the supported area (implemented).
- `GET /api/v1/discover/nearby` — origin + optional category + radius → normalized places,
  nearest first (implemented; D-020).
- `GET /api/v1/places/search` — name/category search bounded to Tagaytay (implemented; D-017,
  D-018).
- `GET /api/v1/places/{provider_place_id}` — normalized place details (implemented; D-019). The id
  is the provider `place_id` from a search result, held opaque as `provider_place_id`; the path
  route is declared after `/search`.
- `POST /api/v1/identify` — image + optional location context → candidate matches.
- `GET /api/v1/content/featured` — app-owned curated content, if included.

Design rules:
- App-owned request/response schemas; never stream raw Geoapify JSON to Flutter.
- Errors use one envelope with a stable machine-readable `code` and a user-safe `message`.
- Coordinate order is a classic bug source: Geoapify uses `lon,lat` in spatial parameters while
  GeoJSON uses `[lon, lat]`. Schemas should name fields explicitly and conversion happens once.
- Response includes attribution data so the client can render required credits.

## Provider capabilities and constraints (verified 2026-11-29, re-check before implementation)
| Capability | Current Geoapify behaviour |
|---|---|
| Place search | `GET /v2/places`; 1–100 hierarchical `categories` keys required (OR semantics; a parent includes its children); needs a spatial `filter` or `bias`; `limit` max 500; `offset` paging; `name` filter for place-name matching |
| Reverse/polygon search | Inline `Polygon`/`MultiPolygon` filter via POST body; documented limits 10,000 positions, 100 rings, 102,400 bytes |
| Place details | `GET /v2/place-details`; one lookup method: `id` (3–2048 chars, recommended), `lat`+`lon`, or `osm_id`+`osm_type`; `features` defaults to `details`; response `properties` include name, address, categories, `lat`/`lon`, and optional `website`, `opening_hours`, `description`; `contact`/`facilities` inner keys are not enumerated; an invalid identifier is documented `400` (no documented `404`) |
| Geocoding | `GET /v1/geocode/search` (free text or structured), `type` incl. `city`, `amenity`, `locality`; `countrycodes`; `filter`/`bias`; `format=json|geojson` |
| Autocomplete | `GET /v1/geocode/autocomplete` for partial text (addresses and places) |
| Map tiles | Raster `v1/tile/{style}/{z}/{x}/{y}@2x.png`; `style.json` for vector clients; attribution auto-added when using `style.json` |
| Pricing | Free plan 3,000 credits/day, up to 5 req/s; Places ≈1 credit per 20 places returned; Place Details 1 credit for `details` + extra per feature; Geocoding 1 credit |
| Attribution | OpenStreetMap credit **always** required; Geoapify credit required on the Free plan; OpenMapTiles credit required except for `osm-carto` |
| Caching | Geoapify's Places documentation advertises "cache/store results with no limits"; re-verify and still comply with ODbL attribution/share-alike for derived data |
| Missing fields | No documented ratings, review counts, review text, or place photos in Places/Place Details |
| Key restrictions | IP addresses, HTTP referrers, allowed origins (regex); no app-package restriction documented for mobile |

## No database in initial backend
- Curated data and the boundary polygon are JSON/GeoJSON files.
- User preferences and favorites are device-local.
- Provider place data is queried live; caching, if added, is an explicit approved decision.
- In-memory state is not used as persistence for personal data.
- Add SQLite only when an approved feature needs durable backend-owned records, relational queries,
  or management capabilities beyond JSON.

## Error handling and resilience
External calls get: explicit connect/read timeouts, bounded retries only for safe/idempotent GETs,
and translation into app-owned error codes. Never forward a provider status or message verbatim.

Error taxonomy (client states map 1:1):
| App code | Meaning | Client behaviour |
|---|---|---|
| `invalid_request` | Bad params/coordinates/category | Inline validation message |
| `out_of_scope` | Origin or query resolves outside Tagaytay | Explain supported area, offer in-scope origin |
| `no_results` | Explicit no-match: the provider has no such place or it is unavailable | Explain the place is unavailable and offer back-to-search; search still uses `200` with an empty list |
| `provider_error` | Geoapify non-2xx or malformed payload | Retry affordance |
| `provider_timeout` | Timeout | Retry affordance |
| `quota_exceeded` | 429 / daily credit exhaustion | Back off, explain, disable retry briefly |
| `ai_error` | Vision provider failure/invalid schema | Retry with another image |
| `invalid_image` | Unsupported type/size/corrupt | Explain constraints |
| `rate_limited` | Our own limiter triggered | Back off |
| `internal_error` | Unexpected | Generic message + logged correlation id |

Malformed/unexpected provider responses are treated as `provider_error`, logged with field-level
detail (never the raw key or URL-with-key), and must not crash the process.

Implemented envelope: `{"error": {"code", "message", "details"}}` from `core/errors.py`, applied to
`AppError`, request-validation failures (422 `invalid_request` with field/message/type items), framework
HTTP errors (404/405 → `invalid_request`), and unhandled exceptions (500 `internal_error` with a
generic message; the traceback is logged server-side only).

## Limits and abuse control (local academic demo)
- Bound every search: `limit` cap (e.g. ≤50), radius cap, allowed category list, allowed radius
  presets, image size/type caps.
- Debounce search on the client; the backend also applies a simple per-client limiter (slowapi or a
  small in-memory token bucket — decide in the slice, do not add both).
- No auth means the local backend must stay bound to loopback or a trusted LAN during demos.

## Logging
- Log request id, route, latency, normalized outcome, and provider status class.
- Never log API keys, full provider URLs containing `apiKey`, image bytes, or precise user
  coordinates at default levels.
- Structured logs (JSON or key=value) so failures are greppable during a demo.

## Testing strategy
- Unit tests for pure logic: point-in-polygon, scope decisions, ranking/matching, normalization,
  category mapping.
- Schema tests: provider payload fixtures → app schema; assert graceful failure on missing fields.
- Service tests with a fake Geoapify client (inject via FastAPI dependency override) covering
  success, no-results, out-of-scope, timeout, 429, and malformed payload.
- Contract tests: response shape stability.
- Tracked provider fixtures (small, hand-picked JSON) so tests are deterministic and
  credential-free; no live API calls in the default suite.
- Manual end-to-end checks on Android emulator/device; a live smoke test only when explicitly
  configured.
- Flutter: widget tests for loading/empty/error/permission-denied states; unit tests for models and
  comparison logic.

## Security and local networking
- Never commit `.env`, API keys, tokens, or credentials.
- Backend Geoapify and AI keys stay in local backend environment.
- Mobile tile key is public, separate, supplied via `--dart-define`, and restricted to the
  provider's supported restriction types.
- Keep the local backend bound to loopback unless device testing requires LAN binding; document the
  risk and do not expose it publicly.
- CORS configured only for actual development clients.
- Validate uploads, content type, and size.
- Do not use background location.
- Treat provider output, AI output, and user images as untrusted data.
