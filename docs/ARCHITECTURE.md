# Architecture

**Status:** Frozen submission architecture, 2026-12-01; map, location, image, and routing amendments
2026-12-03/09 (D-027, D-029, D-031, D-032, D-033). Product scope is in
[`PRD.md`](PRD.md) and [`MVP.md`](MVP.md). Provider limits and verified details are in
[`TECH_STACK.md`](TECH_STACK.md); this file explains responsibilities and data flow.

## Goals

- Small enough for one student to explain and demo in two days.
- One backend boundary for secrets, external APIs, and Tagaytay enforcement.
- App-owned response contracts; no raw provider JSON in Flutter.
- No database, authentication, turn-by-turn navigation, or cloud persistence.
- Mandatory AI path first; search/details/map/local features second.

## Topology

```
Flutter (Android) → FastAPI backend (local)
                      ├── Gemini API            (image clue extraction only)
                      ├── Geoapify API          (Places, Place Details, and Routing)
                      └── Wikimedia Commons API (optional, conservative image fallback)
Flutter (Android) → Geoapify raster map tiles (separate public map key)
Flutter (Android) → normalized HTTPS image URL (no provider credential)
```

Flutter never calls Geoapify Places/Geocoding/Routing, Gemini, or Wikimedia Commons directly. It may
fetch raster map tiles from Geoapify with the separate public map key, and may load a single image
from the HTTPS URL that the backend normalized from Geoapify or Commons. No provider credential is
added to image requests.
There is no geocoding call or backend database. Favorites and Compare are device-local.

## Responsibilities

### Flutter

- Screens, widgets, navigation, and state presentation.
- Camera/gallery selection, image preview, retake/replace.
- Raster map rendering with `flutter_map`, provider coordinates, and a public tile key.
- Opt-in, one-shot foreground location for straight-line distance labels and explicit route origins;
  no background tracking, location persistence, or search ordering.
- Uploading the image and explicit route request to **our** backend.
- Rendering provider route geometry on the existing map, with origin/destination markers and fit
  bounds.
- Local Favorites state persisted on device; Compare selection is in-memory for the app run.
- API client with base URL configuration, timeouts, typed errors, and model parsing.
- Loading, empty, error, retry, permission-denied, and missing-data states.
- Displaying backend-supplied attribution plus map-tile attribution.
- Never holding private Geoapify/Gemini credentials or calling Places/Geocoding/Gemini directly.
  The only direct provider call is raster tile fetching with the public map key.

### FastAPI

- HTTP validation and bounded inputs.
- Image type/size validation and upload handling.
- Gemini orchestration and validated clue schemas.
- Geoapify search/details/routing integration.
- Candidate retrieval, deterministic matching/ranking, and outcome policy.
- Tagaytay boundary enforcement for every place-returning path.
- Normalization into app-owned schemas.
- Error translation, timeouts, and safe logging.
- Destination-only Tagaytay enforcement for routes; an origin outside Tagaytay is allowed.
- No logging or persistence of route origins, destinations, or route history.

## Flutter screens

1. **Discover** — name search, category browse, list and map results, open details, and an opt-in
   location control for straight-line distances. The four-destination shell, name search, All +
   eight-category chips, category-only and combined searches, results list, map/list switching, and
   details navigation are implemented.
2. **Identify** — system camera/gallery picker, preview with retake/replace, multipart upload,
   matched/possible/insufficient/no-match views, errors and retry, candidates opening details.
   Implemented; real-device and real-photo verification pending.
3. **Favorites** — local saved list with add/remove from Discover and Identify, persisted on the
   device with `shared_preferences`. Implemented; no backend route or synchronization.
4. **Compare** — shared in-memory selection of 2–3 places with a factual comparison screen and a
   straight-line distance row. No persistence, backend route, or synchronization.
5. **Place Details** — reusable route opened from Discover, Identify, Favorites, and Compare. Uses
   the Search result id as the route identity, renders only backend-supplied fields, shows missing
   optional values honestly, shows at most one provider image with its source and fallback states,
   shows a straight-line distance when shared location is available, and includes a compact map
   centered on provider coordinates. An explicit Route action offers Walking or Driving, then draws
   real provider geometry with origin/destination markers and route distance/duration.

Map/list is a view toggle inside Discover, not a new destination. No nearby/radius controls,
turn-by-turn navigation, onboarding flow, or extra tabs are required.

## Backend layout

Existing package: `api/src/api/`.

| Layer | Owns | Does not own |
|---|---|---|
| `routers/` | HTTP paths, params, status codes, dependency wiring | Provider URLs, business rules |
| `schemas/` | Pydantic request/response contracts and validation | I/O |
| `services/` | Scope, normalization, search/details/routing, image validation/relevance/cache, AI matching | Auth headers, provider URL formats |
| `integrations/` | Geoapify, Gemini, and Wikimedia clients, timeouts, provider parsing | Product policy such as scope or image relevance |
| `core/` | Settings, logging, error envelope | Routers |
| `content/` | Boundary GeoJSON and provenance | Secrets |

Request path: **router → schema → service → integration**. Routes stay thin; integrations do not
decide whether a place is in scope.

## Implemented API surface (verified against code)

| Endpoint | Status | Contract |
|---|---|---|
| `GET /health` | Verified offline | Liveness only; no provider calls |
| `GET /api/v1/scope/check` | Verified offline | Required `latitude`/`longitude`; returns `in_scope`, `area`, OSM attribution |
| `GET /api/v1/places/search` | Offline suite + live smoke | Optional `name` (1–100 chars), `category`, `latitude`+`longitude` pair, `limit` 1–50 (default 20); at least one of name/category required; returns `places`, `count`, `area`, `attribution` |
| `GET /api/v1/places/{provider_place_id}` | Offline suite + live smoke | URL-safe provider id, 3–2048 chars; returns one `place`, `area`, `attribution`. `400`/`404`/empty provider result → `no_results` 404; out-of-scope coordinates → `out_of_scope` 422 |
| `GET /api/v1/discover/nearby` | Implemented, **deferred** | Required origin, optional category, `radius_m` 100–10,000, `limit`; exists and is tested but is not a submission feature; do not extend it |
| `POST /api/v1/identify` | **Offline suite + live smoke** | Multipart image, Gemini clues, bounded Geoapify searches, Tagaytay filtering, deterministic ranking; synthetic-image smoke passed, real-photo quality unverified |
| `POST /api/v1/routes` | **Offline suite + live provider check** | JSON origin/destination/profile; destination Tagaytay check; Geoapify `walk`/`drive`; normalized LineString, distance, duration, attribution; no-route 404 and provider errors |

Search errors: `invalid_request`/`out_of_scope` 422, `quota_exceeded` 429, `provider_error` 502,
`provider_timeout` 504. Details and Routes add `no_results` 404. All use
`{"error":{"code","message","details"}}`.

App categories: `food`, `cafes`, `nature`, `scenic_spots`, `shopping`, `attractions`,
`study_spots`, `hangout`. Raw Geoapify category keys stay behind `services/categories.py`.

## Geographic enforcement

The backend owns the Tagaytay rule:

1. Validate a search origin before spending provider credits (`out_of_scope`).
2. Send the checked-in polygon to Geoapify as an inline filter where possible.
3. Locally point-in-polygon test every returned place; provider filtering is an optimization only.
4. For Place Details, check `properties.lat`/`lon` because the endpoint has no spatial filter and an
   id is not proof of location.
5. For a route, require the destination inside Tagaytay before the provider call. The origin is a
   user's current position and may be outside; it is never scope-rejected.
6. For AI identification, use the same search path and boundary; never trust AI coordinates.
7. A radius/bounding box is a search aid, never the municipal boundary.

Boundary artifact: `api/src/api/content/geo/tagaytay_city_boundary.geojson` (OSM relation 1491134,
ODbL 1.0, D-013). It is loaded and validated once at startup; a missing/malformed file stops the
app. UI wording is "within our supported Tagaytay area", not a legal-boundary claim.

## Place search flow (implemented)

1. Flutter calls search with name, category, or both; optional origin and limit. Discover's category
   bar uses the static `AppCategory` values (All means omit `category`), so no extra category
   endpoint exists. A category-only selection sends no `name`; text is sent alongside the category
   when present. The screen ignores stale responses by request generation and does not request again
   when only switching List/Map.
2. Router validates ranges, category, search-term presence, and origin pairing.
3. Service rejects an out-of-scope origin before any provider call.
4. App category maps to verified Geoapify keys; name is optional.
5. Integration sends `POST /v2/places` with the Tagaytay polygon, categories, optional name/limit,
   and optional proximity bias.
6. Service drops out-of-scope results and normalizes to `PlaceSummary`.
7. Response includes area, count, and required attribution.
8. No-results is `200` with an empty list.

## Place details flow (implemented)

1. Flutter calls details with the opaque id from search.
2. Router validates id format.
3. Integration calls `GET /v2/place-details` by `id`, omitting `features` so the documented
   `details` default applies.
4. Provider `400`/`404`/empty features → `no_results`; other failures map to the shared error codes.
5. Service checks provider `lat`/`lon` against Tagaytay.
6. Service returns normalized fields: name, category, address, coordinates, website, opening-hours
   text, description, and an optional single image. A safe `wiki_and_media.image` from the same
   Details response is preferred. If it is absent or unsafe, the service may query Wikimedia Commons
   through a bounded, cached fallback. Commons candidates require file-title place identity,
   Tagaytay or nearby geographic context, an HTTPS image on the exact `upload.wikimedia.org` or
   `thumb.wikimedia.org` host (thumbnail preferred), a `commons.wikimedia.org` file page, a supported
   MIME type, a creator, and an image-specific HTTPS license. The normalized image carries provider, attribution, source, license name, and license
   URL. The OSM datasource license is not reused as a photo license. Rejected, unsafe, timed-out, or
   malformed optional image metadata is omitted without failing the place.
7. Flutter keeps the Search result id as the route identity. The Details response may contain a
   different opaque provider id for the same listing (observed live), so the client preserves both
   values and does not assume equality.
8. Flutter renders the optional image with its built-in network image cache, a neutral missing
   placeholder, a loading state, a failure fallback, and visible attribution/license/source. Compare
   reuses the cached Details image; it never starts a separate image API request.

## Route flow (implemented)

1. The user opens Place Details and explicitly chooses Walking or Driving from the Route card. No
   route request occurs on screen load.
2. Flutter reuses the shared valid location or runs the existing one-shot permission/location flow.
   Denied, permanently denied, services-off, unavailable, invalid, and timeout outcomes stay local;
   no request is sent with an invalid origin.
3. Flutter sends `POST /api/v1/routes` with `origin`, `destination`, and `profile`. The POST body
   keeps precise coordinates out of request URLs.
4. Router/Pydantic validate finite WGS84 values and the app profile. The service checks only the
   destination against Tagaytay, then maps `walking`/`driving` to Geoapify `walk`/`drive`.
5. Integration calls `GET /v1/routing` with `waypoints=lat,lon|lat,lon`, `format=geojson`, and
   `units=metric`; the key travels in the `x-api-key` header.
6. Provider `MultiLineString` geometry is flattened and validated into one `LineString` with
   `[longitude, latitude]` positions. Distance is meters and time is seconds.
7. Service returns `profile`, `distance_meters`, `duration_seconds`, `geometry`, and attribution.
   Provider `400`/empty route → `no_results`; 429 → `quota_exceeded`; timeout/other errors are safe.
8. Flutter rejects malformed geometry, ignores stale/cancelled responses, and renders the polyline
   with origin/destination markers on the existing Details map. The map refits to route bounds but
   retains its attribution and normal interaction.

No route, location, or route history is persisted. Route distance and duration are always labelled
as route values, separate from the straight-line distance row.

## AI identification flow (backend implemented)

1. Flutter uploads one JPEG/PNG/WebP image with `POST /api/v1/identify`.
2. Router validates the declared type and decoded bytes, with an 8 MiB/40 MP default cap.
3. Gemini returns structured clues; Pydantic validates them and malformed output becomes `ai_error`.
4. Service discards unusable evidence and returns `insufficient_evidence` without a provider call.
5. Otherwise it runs at most two bounded searches through the existing Geoapify search path.
6. Candidates are deduplicated by provider id; local Tagaytay filtering happens inside search.
7. Deterministic matcher scores normalized name, token overlap, and category compatibility.
8. Outcome policy returns `matched`, `possible_matches`, `insufficient_evidence`, or `no_matches`.
9. Response contains provider-backed `PlaceSummary` values plus area and attribution. AI text is
   never presented as place fact and no confidence score is exposed.

The detailed contract, limits, and ranking rules are in [`AI_SCANNER.md`](AI_SCANNER.md). Live Search
and Place Details passed on 2026-12-01. One live Identify smoke test passed with a synthetic sign
image; real-photo quality remains unverified.

## Map rendering

- `PlaceMap` wraps `flutter_map` 8.4.x and Geoapify's `osm-carto` raster tiles:
  `https://maps.geoapify.com/v1/tile/osm-carto/{z}/{x}/{y}.png`.
- The public map key is read from `--dart-define=GEOAPIFY_MAP_API_KEY`; it is separate from the private
  backend Places key and is extractable from the app by design. It is never logged or written to UI.
- Geoapify tiles support zoom 0–20. The app sets `minZoom` 3, `maxNativeZoom` 20, and `maxZoom` 20.
- Discover passes only backend-returned coordinates that are finite and within WGS84 ranges. The
  initial camera fits all mappable results with padding. Tapping a marker selects the shared place
  card, whose Details button uses the existing route and opaque Search id.
- Place Details uses the same widget with one marker. Invalid coordinates show an unavailable map
  state; missing keys show configuration instructions; tile failures show a detectable error banner.
- When a route is active, `PlaceMap` adds the provider polyline, an origin marker at the route start,
  and a distinct destination marker. It fits the camera to the route and place with padding. Empty,
  malformed, or partial geometry never becomes a straight line; the overlay is simply absent.
- Attribution is rendered on every map: "Powered by Geoapify · © OpenStreetMap contributors". The
  `osm-carto` style does not require OpenMapTiles attribution.
- No turn-by-turn navigation, geocoding, or backend map endpoint exists. A current-location marker
  appears only as the start of an explicit route. Map panning is not constrained to the Tagaytay
  polygon; the backend remains authoritative for returned places and route destinations.
- `latlong2` supplies `flutter_map`'s coordinate type. Neither map package requests location
  permission.

## Device location and distance

- `DeviceLocationService` isolates the platform provider. Production uses `geolocator` 14.1.2;
  tests inject a fake and never invoke GPS.
- `LocationStore` (`ChangeNotifier`) is created once by `HomeShell` and shared with Discover, Place
  Details, and Compare. Its constructor makes no request. An explicit Discover distance action or
  Details route choice is the only way to request permission.
- One request checks services, checks/requests foreground permission, then calls
  `getCurrentPosition` once at high accuracy with a 20-second limit. No position stream, background
  location, or history exists. The only backend transmission is a route origin after an explicit
  route action; it is not logged or persisted.
- States are explicit: not requested, requesting, available, permission denied, permanently denied,
  services disabled, unavailable, and retrieval error. Permanent denial and disabled services link
  to Android settings; every state can be retried. Location failure never blocks search, map,
  details, Favorites, or Compare.
- Device and destination coordinates use the shared finite/WGS84 guard. Only valid pairs produce a
  distance. A small tested haversine implementation returns meters using a mean Earth radius of
  6,371,008.8 m.
- Display rules: meters below 1 km rounded to 10 m, "Under 10 m away" below 10 m, one decimal for
  kilometers below 10, and whole kilometers above that. UI says "away" and explicitly calls the
  value a straight-line estimate, never walking or driving distance.
- Discover shows distances on result cards and the selected map card. Place Details adds a
  "Straight-line distance" row. Compare adds a Distance row per selected column, computed from the
  same shared location and independent of Details loading. Route distance/time are shown only in the
  Route card and are never substituted into these rows.
- Android declares only `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION`; no background location
  permission is declared. Precise coordinates are not logged or persisted. The logging formatter
  redacts routing `waypoints` and `httpx` request logs are kept at WARNING.

## Local Favorites and Compare

- Flutter stores Favorites on the device; Compare selections are memory-only for the app session.
- Favorites use one JSON array under the `shared_preferences` key `favorites.v1`. Each record keeps
  the opaque provider id, name, category, address, latitude, and longitude. Distance-from-origin is
  not stored, and no images or raw API responses are kept.
- `FavoritesStore` (`ChangeNotifier`) is created once by `HomeShell` and shared with Discover,
  Identify, and Favorites, so all three observe the same list. Writes are persisted before the
  in-memory list changes.
- Corrupt top-level JSON becomes an empty list; individual malformed/outdated records are skipped;
  duplicate provider ids are collapsed. A storage read/write failure becomes a retryable UI error
  rather than a crash.
- `CompareStore` (`ChangeNotifier`) is created once by `HomeShell` and shared with Discover,
  Identify, Favorites, and Compare. It holds up to three `PlaceSummary` values keyed by opaque
  provider id, rejects duplicates, and supports individual removal and clear-all. It is not
  persisted: the selection resets when the app process ends.
- The same store owns the Compare Details cache, per-place loading flags, user-safe errors, and
  retry state. The screen supplies the existing API client; the store de-duplicates in-flight
  requests, caches successful Details, and invalidates a place's record when it is removed or cleared.
  A generation guard prevents a late response from restoring a removed place. Details begin loading
  once at least two places are selected, even before the Compare tab is opened.
- Compare uses summary fields immediately (name, category, address, coordinates) and fetches
  Details for description, opening hours, and website. Returning from Place Details or switching
  tabs does not repeat a cached request. Missing optional fields render as "Not available"; failed
  fields render as "Unavailable" with a per-place retry. Distance is computed from the shared
  location and is never part of the cached Details response.
- The empty Compare state links back to Discover. The selection count appears in the Compare screen
  title and in a `HomeShell` navigation badge, so it is visible from other destinations.
- No backend route, database, account, or synchronization exists for either feature. Favorites do
  not synchronize between devices or users, and Compare is not persisted.

## Errors and resilience

Error envelope: `{"error": {"code", "message", "details"}}`.

| Code | Use |
|---|---|
| `invalid_request` | Bad params, image type/size, malformed id |
| `out_of_scope` | Origin/place outside supported area |
| `no_results` | Provider has no such place, or no route for the requested profile |
| `provider_error` | Geoapify non-2xx or malformed payload |
| `provider_timeout` | Geoapify timeout |
| `quota_exceeded` | Provider 429/quota |
| `ai_error` | Gemini failure, timeout, invalid structured output, or missing AI configuration |
| `invalid_image` | Unsupported/corrupt/oversized image |
| `internal_error` | Unexpected; generic message, server-side log only |

Do not retry non-idempotent calls blindly. Do not forward provider messages, URLs containing keys,
or stack traces to Flutter.

## Networking and CORS

- Native Android does not require CORS; CORS middleware is currently **not configured** and is only
  needed if a browser/Flutter-web client is used.
- Emulator reaches the host at `10.0.2.2:8000`; a physical device needs the host LAN address and a
  server bound beyond loopback. Document firewall/network exposure.
- `INTERNET` is now in the main manifest. The debug manifest permits local cleartext HTTP; release
  builds do not inherit that flag. Do not ship broad cleartext permission.
- The backend is local and must not be publicly exposed.

## No database

- Boundary and any future curated files are JSON/GeoJSON.
- Favorites and Compare are local.
- Place data is queried live; no backend cache in the submission.
- No SQLite/PostgreSQL, ORM, migrations, or auth tables.

## Testing

- Pure logic: boundary, scope, category mapping, matching/outcome thresholds.
- Provider fixtures: search/details/routing parsing, malformed payloads, missing fields/geometry.
- Image validation: MIME/format match, decode, byte and pixel limits.
- Service tests with fake Geoapify/Gemini clients: success, no results, out-of-scope, timeout,
  quota, malformed output, deduplication, and deterministic outcomes.
- API tests: validation, status codes, error envelope, attribution.
- Default suite offline, deterministic, credential-free.
- Flutter: widget/unit tests for screen states, local favorites/compare, API parsing, map states,
  route polyline/markers, route request serialization, stale responses, location state transitions,
  coordinate validation, and distance formatting.
- Map tests inject an in-memory tile provider; location tests inject a fake provider. No live tile
  network, GPS, or permission prompt occurs in the default suite.
- Manual Android demo test for camera/gallery/upload/network/retry and map markers/tiles.

## Security

- Backend-only Geoapify/Gemini keys in `api/.env`; `.env.example` placeholders only.
- No private secrets in Flutter, Git, logs, screenshots, errors, or prompts.
- The public `GEOAPIFY_MAP_API_KEY` is the only client-side provider key; it must be separate from
  the backend Places key and must not be logged.
- Validate image content type/size and treat uploads as untrusted bytes.
- Never log image bytes, keys, full provider URLs, or precise coordinates at default levels.
- Do not store uploaded images, device coordinates, route history, or location history.
- Request only foreground location after an explicit user action; never request background location.
