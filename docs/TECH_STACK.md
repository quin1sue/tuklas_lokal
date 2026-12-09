# Technology Stack — Frozen Submission

**Status:** Frozen 2026-12-01; map/location amendments 2026-12-03, routing amendment 2026-12-06, and
Commons image fallback 2026-12-09. Scope is canonical in [`MVP.md`](MVP.md); D-021 records the
reduction, D-027 adds `flutter_map`/`latlong2` and map tiles, D-029 adds foreground `geolocator` and
distance display, D-032 adds Geoapify Routing, and D-033 adds the backend-only Wikimedia Commons
fallback. Only technologies already present or required by the retained flows are listed. Further
dependencies still need a current need and approval.

| Area | Technology | Status / rationale |
|---|---|---|
| Geographic scope | Tagaytay City, Philippines | **Accepted.** Backend-authoritative boundary |
| Mobile | Flutter + Dart, Android-first | Accepted; Discover name search implemented, other screens pending |
| Backend | FastAPI + Python 3.12 (`uv`) | Accepted; local only |
| Backend database | None | Deliberately excluded |
| Boundary | Checked-in OSM GeoJSON + provenance | Accepted (D-013); no invented coordinates |
| Place data | Geoapify Places and Place Details | Accepted (D-011); Search and Details passed live smoke on 2026-12-01 |
| Routing | Geoapify Routing `GET /v1/routing` | Accepted (D-032); `walk`/`drive`, GeoJSON LineString, metric meters/seconds. Backend-only; verified from official docs 2026-12-06 and checked live |
| Geocoding | Geoapify Geocoding | **Deferred**; not a submission feature |
| Maps | `flutter_map` 8.4.x + `latlong2` 0.10.x with Geoapify `osm-carto` raster tiles | **Implemented**; Discover list/map, Details map, route polyline/markers; offline-tested. Live tiles pending a public map key |
| AI vision | Gemini API via `google-genai` 3.6.1, `gemini-3.5-flash-lite` | **Integrated; offline suite + one live synthetic smoke.** Model is configurable; real-photo accuracy unverified |
| Image validation | Pillow 13 | Required to decode and verify uploads, not just trust MIME types |
| Backend HTTP | `httpx` async | Accepted; used by Geoapify client |
| Backend contracts | Pydantic v2 + pydantic-settings | Accepted |
| Backend tests | pytest, `httpx.MockTransport`, FastAPI TestClient | Accepted; offline routing tests included |
| Flutter HTTP | `package:http` 1.6.0 + `http_parser` 4.1.2 | Accepted for Search, Details, Routes, and multipart Identify; injectable client and `MockClient` tests, no second networking layer |
| Flutter image input | `image_picker` 1.2.4 | Accepted; system camera/photo picker, no Android camera or storage permission. Real-device capture unverified |
| Flutter local storage | `shared_preferences` 2.5.6 | Accepted for Favorites only; one JSON array, no database, device-local with no sync. Compare is memory-only |
| Flutter map | `flutter_map` 8.4.x (Dart SDK 3.6+, Flutter 3.27+), `latlong2` 0.10.x | Accepted for raster map tiles with markers and camera fitting; no Google Maps SDK. Requires a separate public Geoapify map key |
| Flutter place image | Built-in `Image.network` / `ImageCache` | Accepted for at most one optional backend-supplied image; no image-request package, gallery, or client-side Commons/Geoapify call. Missing/failed downloads use local placeholders |
| Map tiles | Geoapify `osm-carto` raster, zoom 0–20 | Verified URL `https://maps.geoapify.com/v1/tile/osm-carto/{z}/{x}/{y}.png?apiKey=...`; attribution required |
| Flutter state | `StatefulWidget`/`ChangeNotifier` first | Keep MVP light; no framework by default. Shared `FavoritesStore`, `CompareStore`, and `LocationStore` in `HomeShell` |
| Flutter navigation | Built-in `NavigationBar` + `IndexedStack`; plain `Navigator` for details | Implemented for four destinations and full-screen details; no routing package |
| Device location | `geolocator` 14.1.2 | Foreground-only, opt-in, one-shot current position for straight-line distance labels in Discover, Details, and Compare, and for explicit route origins. No background location, streams, history, persistence, or search ordering. A route origin is sent only to the local backend and is not logged or stored |
| Route rendering | `flutter_map` PolylineLayer + markers | Uses the existing map widget; no new routing or map package. Destination-only Tagaytay validation remains backend-authoritative |

## Geoapify facts used by the submission

Verified against official documentation on 2026-11-29/30; map tile and `flutter_map` facts were
re-verified on 2026-12-03. Re-verify before relying on provider details.

- **Places search:** `POST /v2/places` with mapped hierarchical `categories` (OR semantics), a
  Tagaytay inline polygon filter, optional `name`, bounded `limit`, optional proximity `bias`.
  `limit` max 500, default 20; app cap is 50.
- **Place Details:** `GET /v2/place-details` by `id`; omit `features` so default `details` applies.
  Response properties include name, address, categories, `lat`/`lon`, optional website,
  opening-hours text, description, and optional `wiki_and_media` fields. `wiki_and_media.image` is a
  single image URL when the source data has one; `wikimedia_commons` is a reference, not a URL. The
  image is not guaranteed and no gallery, author, or image-specific license is supplied.
- **Commons fallback:** the MediaWiki Action API supports `list=search` in namespace 6 and
  `prop=imageinfo` with `url|mime|size|extmetadata`. D-033 uses a bounded search and one metadata
  request when Geoapify has no safe image, requiring a Commons file page, creator, license name/URL,
  supported MIME, and conservative title/location evidence. No credential is used.
- **No documented ratings, review counts, reviews, price level, galleries, or multiple photos.** Do
  not fabricate. One optional image is exposed under D-031/D-033.
- **Routing:** `GET /v1/routing` with `mode=walk` or `drive`, `waypoints=lat,lon|lat,lon`,
  `format=geojson`, and `units=metric`. GeoJSON geometry is a `MultiLineString` in `[lon, lat]`
  order; distance is meters and time is seconds. The backend normalizes it to one `LineString`.
  Routing reuses the Places key; no separate credential is required.
- **Attribution:** "© OpenStreetMap contributors" always; "Powered by Geoapify" on the Free plan.
  Preserve the image's supplied Wikimedia reference and `datasource` attribution; never present the
  OSM datasource license as the photograph's license. Commons images must carry their own creator,
  license name, license URL, and file page. Show the route/place attribution supplied by the backend.
- **Credits:** Free plan 3,000/day, about 5 requests/second; Places about 1 credit per 20 results;
  Details 1 credit for `details`.
- **Map tiles:** Geoapify `osm-carto` raster tiles at
  `https://maps.geoapify.com/v1/tile/osm-carto/{z}/{x}/{y}.png`, zoom 0–20. Free-plan attribution:
  "Powered by Geoapify" and "© OpenStreetMap contributors". `osm-carto` does not use OpenMapTiles,
  so no OpenMapTiles credit is required for this style.
- **Keys:** backend Geoapify Places/details and Gemini keys stay private. The map uses a **separate
  public** `GEOAPIFY_MAP_API_KEY` supplied to Flutter through `--dart-define`; it is extractable and
  must never be the backend Places key. A missing key produces a configuration message, not a crash.

Geocoding, autocomplete, turn-by-turn navigation, route history, multiple destinations, circle/
radius filtering, and the nearby endpoint are **deferred** and must not be added to submission
flows. Existing nearby code remains but is not a product surface. Interactive map/list discovery is
in scope under D-027, foreground location with straight-line distance labels under D-029, and one
explicit walking/driving route under D-032. Do not extend them into navigation, background tracking,
or location-based search ordering.

## Gemini status

- The submission uses the maintained `google-genai` Python SDK via `client.aio.models`.
- The default model is `gemini-3.5-flash-lite`, verified on 2026-12-01 as image-capable with
  structured outputs. It is configurable through `AI_MODEL`.
- Images are passed as inline bytes (`types.Part.from_bytes`) with a 30-second default call budget.
- Structured output uses a Pydantic `ImageClues` schema; the result is re-validated and treated as
  untrusted.
- Gemini supplies clues only, never addresses, coordinates, hours, or candidate facts.
- Calls stay backend-only; provider failures become `ai_error` without provider text.
- Do not send Geoapify/OSM place records to Gemini for derivative content without updated terms and
  decision-log approval.
- Live Search and Place Details passed on 2026-12-01. One live Identify smoke test also passed with
  a synthetic sign image; real-photo accuracy remains unverified. See `PROJECT_SETUP.md`.

## Backend dependency additions

`google-genai` supplies the maintained Gemini SDK and structured output support. `Pillow` decodes
and verifies uploaded images; accepting a declared MIME type alone would be unsafe. Both were added
through `uv add` and locked in `uv.lock`. `python-multipart` is already provided by
`fastapi[standard]` for multipart uploads.

## Flutter dependency policy

Current dependencies include `flutter`, `cupertino_icons`, `http`, `http_parser`, `image_picker`,
`shared_preferences`, `flutter_map`, `latlong2`, `geolocator`, and dev/test lints. The retained flows
need camera/gallery access, local key-value storage, map rendering, and opt-in foreground location.
`geolocator` is the maintained Flutter Favorite with Android FusedLocationProvider support and the
permission/settings distinctions this slice needs; no second location plugin is installed. Each
addition requires:
1. A concrete need in the current vertical slice.
2. A stated reason and simpler alternative.
3. Developer approval.
4. A note here and in the decision log when it has architectural consequences.

Do not add turn-by-turn navigation, geocoding, recommendation, database, authentication,
state-management, or Google Maps frameworks for the submission.

## Avoid in the submission

- Firebase, Supabase, PostgreSQL, SQLite, ORM, Redis, Docker.
- Authentication frameworks.
- A second backend HTTP client or second test framework.
- Google Maps SDK/API, turn-by-turn navigation, route history, geocoding, nearby UI, radius filters.
- AI chat, agents, fine-tuning, natural-language search.
- Generic abstractions, event buses, microservices, or codegen without a current need.
