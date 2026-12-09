# AGENTS.md — Flutter App

Read the root [`../AGENTS.md`](../AGENTS.md) first. Scope and security rules there win.

## Frozen submission screens

1. **Discover** — name search, eight category chips/list, list and map results, open details.
2. **Identify** — camera/gallery, preview, retake/replace, upload, candidate results, no-match/error.
3. **Favorites** — local saved places, add/remove, persistence.
4. **Compare** — local 2–3 place comparison using available fields.
5. **Place Details** — reusable route from Discover, Identify candidates, Favorites, and Compare,
   including one explicit walking or driving route to the selected place.

Keep navigation simple: four destinations plus details. Map/list is a Discover view toggle, not a
fifth destination. No nearby/radius, geocoding, turn-by-turn navigation, interests, curated content,
onboarding extras, or extra tabs. Do not add a Favorites/Compare backend.

## Current state

- Flutter 3.47.x / Dart 3.13.x, Android-first; package `tuklas_lokal`, app id
  `ph.tuklaslokal.app`.
- The four-destination shell exists: `HomeShell` (`NavigationBar` + `IndexedStack`),
  `DiscoverScreen`, `PlaceDetailsScreen`, `IdentifyScreen`, `FavoritesScreen`, `CompareScreen`,
  shared theme, `BackendApiClient`, typed Search/Details/Identify models, and centralized
  `ApiConfig`. Favorites and Compare are implemented locally.
- Favorites use `FavoritesStore` (`ChangeNotifier`) with `SharedPreferencesFavoritesRepository`.
  One store is created in `HomeShell` and passed to Discover, Identify, and Favorites.
- Compare uses `CompareStore` (`ChangeNotifier`) with an in-memory selection capped at three. One
  store is created in `HomeShell` and passed to all four destinations. The store also owns the
  Details cache, per-place loading/error state, de-duplication, and retry; removing or clearing a
  place invalidates its cache. It is intentionally not persisted, so it resets when the app process
  ends. `HomeShell` shows the selection count in the Compare navigation badge, and the Compare
  empty state links to Discover.
- Discover has an All + eight-category chip bar backed by the app-owned `AppCategory` enum, plus a
  List/Map toggle. Category selection is an immediate Search with `category`; text may be combined,
  clearing text keeps the category, and All omits `category`. `PlaceMap` renders Geoapify `osm-carto`
  tiles and backend-provided coordinates with `flutter_map`; Place Details embeds the same widget. Map tiles use the separate
  public `GEOAPIFY_MAP_API_KEY` and show Geoapify/OpenStreetMap attribution.
- Place Details and Compare show at most one optional backend-supplied image through `PlacePhoto`.
  Flutter uses the built-in network image cache; no image package or client-side image provider was
  added. The backend may supply either Geoapify or a D-033 Commons image.
  Missing, loading, and failed images have explicit neutrals, and source attribution remains visible.
- Identify uses `image_picker` through `PlaceImagePicker`/`DevicePlaceImagePicker`, which delegates
  to the Android system camera and photo picker. No `CAMERA` or storage permission is declared.
- Current dependencies: Flutter SDK, `cupertino_icons`, `http`, `image_picker`, `http_parser`,
  `shared_preferences`, `flutter_map` 8.4.x, `latlong2` 0.10.x, and `geolocator` 14.1.x; dev:
  `flutter_test`, `flutter_lints`. Each further addition needs a stated reason, a simpler
  alternative, developer approval, and a note in `docs/TECH_STACK.md`.
- `flutter_map` renders Geoapify raster tiles with a separate public `GEOAPIFY_MAP_API_KEY`; `latlong2`
  supplies its coordinate type. The key is not a backend secret and must never be the Places key.
- `geolocator` provides opt-in, one-shot foreground location. Routing uses the existing backend
  client and `flutter_map` polyline support; no routing package, image-processing package, or
  state-management package is installed. Navigation uses built-in Flutter widgets; Favorites,
  Compare, and Location state use `ChangeNotifier`.

## Responsibility boundary

Flutter owns presentation and device integration: screens, navigation, camera/gallery, image
preview, permissions, map rendering, upload, local Favorites/Compare, API calls to our backend, and
loading/error/empty/missing-data states.

Flutter does **not** own place retrieval, scope decisions, candidate ranking, AI calls, private
provider credentials, or provider facts. Map rendering may fetch Geoapify raster tiles directly
with the separate public map key.

### Hard prohibition

Never call Geoapify Places/Geocoding/Routing or Gemini directly. Never embed a private
Geoapify/Gemini key in code, assets, `--dart-define`, manifest, or Gradle. The only permitted
client-side Geoapify value is the public map-tile key `GEOAPIFY_MAP_API_KEY`, which must be a
separate key from the backend Places key and must never be logged.

## Backend integration

- One API client module; widgets do not construct URLs or call HTTP directly.
- Base URL via `--dart-define` (for example `BACKEND_BASE_URL`), defaulting to
  `http://10.0.2.2:8000` for the Android emulator. A physical device uses the host LAN address.
- `INTERNET` is present in the main manifest. The debug manifest allows local cleartext HTTP;
  release does not inherit that permission. Do not enable broad cleartext in release.
- Native Android does not need CORS. Do not add client work around CORS.
- Consume app-owned backend contracts, not Geoapify JSON.
- Map backend error `code` values to typed client errors; handle timeout, offline, 422, 429, 502, 504,
  and malformed JSON.

## Backend contracts

- Search: `GET /api/v1/places/search` with `name`/`category`, optional `latitude`+`longitude` pair,
  `limit`. At least one of name/category required. Returns `places`, `count`, `area`, `attribution`.
- Details: `GET /api/v1/places/{providerPlaceId}`. Returns one `place`, `area`, `attribution`.
  Request it with the exact opaque id from the active Search response. The live backend returned a
  different provider id in Search and Details for the same listing, so keep the Search id as the
  route identity and never assume the two ids are equal (D-023).
- Identify: `POST /api/v1/identify` multipart `image`; backend implemented and offline-verified.
  Outcomes are `matched`, `possible_matches`, `insufficient_evidence`, or `no_matches`; candidates
  contain a normalized place plus deterministic `match_reasons`. No confidence score. See
  `docs/AI_SCANNER.md`.
- Routes: `POST /api/v1/routes` with `origin`, `destination`, and `walking|driving`. Returns
  `profile`, `distance_meters`, `duration_seconds`, a GeoJSON `LineString`, and `attribution`.
  The destination is Tagaytay-restricted; an origin outside Tagaytay is allowed. No route is `404`.
- Nearby exists in backend but is deferred; do not call or build UI for it.

## Screen and state rules

- Use explicit states: initial/loading/data/empty/out-of-scope/error/permission-denied/missing-data.
- Reusable loading, error-with-retry, empty, and attribution widgets.
- Discover: cancel/ignore stale responses; category changes start a new request generation. Category
  data comes from the static enum, not a backend category-list call. With All and empty text, show
  the initial prompt instead of requesting an unbounded list. List/Map switching must reuse the
  current response and must not refetch. Location is optional and opt-in for straight-line distance
  labels; denial must not block name/category search. It is not sent to
  search, does not order results, and is never requested on launch.
- Details: render optional fields only when non-null; show "Not available" for important missing
  values; never fabricate open/closed status. Show at most one backend-supplied image near the top
  when it has a safe HTTPS URL, with visible source, attribution, and license metadata, a neutral
  missing state, a loading state, and a failure fallback. The backend may supply a conservatively
  matched Commons image under D-033. Never substitute a stock/generated image or call Commons/any
  image provider directly. Show a compact map only for provider coordinates that pass the client-side
  finite/WGS84 guard. Show a straight-line distance row labelled as straight-line, distinct from a
  route distance. Add a route action that asks for Walking or Driving only after the user taps it;
  never request location or a route on Details load.
- Discover map: one Map/List toggle; list behavior unchanged; markers use provider coordinates; fit
  the initial camera to available results; selecting a marker shows a compact card; open the same
  Details screen. Empty, all-invalid, missing-key, and tile-error states are explicit. Never invent a
  coordinate or fallback location.
- Map attribution is always visible on rendered tiles: "Powered by Geoapify · © OpenStreetMap
  contributors" for the `osm-carto` style. Do not crop or hide it.
- Map browsing must not require device location. A current-location marker is allowed only at the
  start of an explicitly requested route. Draw real route geometry as a polyline, include origin and
  destination markers, fit the camera to the route, and never draw a straight line as a route.
- Identify: preview image before upload; allow retake/replace; show AI-processing notice; handle
  invalid image, AI failure, provider failure, timeout, insufficient evidence, no match, retry.
  Never display AI text as place fact.
- Favorites/Compare: local state only, no backend; missing values honest; corrupt storage falls back
  safely.

## Local persistence

- Favorites and Compare are device-only. Favorites use `shared_preferences` (`favorites.v1` JSON
  array); Compare is memory-only and resets on process restart. No database.
- Store opaque provider ids plus minimal display data. Favorites keep id, name, category, address,
  and place coordinates; distance is omitted. Refresh details from the backend when shown.
- Compare keeps `PlaceSummary` selections (maximum three) and caches Details per selected id in
  `CompareStore` for the current app session. Missing optional fields display "Not available";
  failed Details fields display "Unavailable" with a per-place retry.
- No accounts, cloud sync, analytics identity, or cross-device sync.
- Current device coordinates are memory-only and disappear on process exit. Do not persist precise
  coordinates or location history.

## Device location and permissions

- Foreground only and one-shot. Request only after an explicit distance or route action; never on
  launch, from every screen, or from a position stream. Never request background location.
- The shared `LocationStore` owns status and the current position. Screens read it; they do not call
  `geolocator` directly. Handle not-requested/requesting/available/denied/denied-forever/
  services-off/unavailable/error distinctly, with retry and Android settings actions where relevant.
- Search must remain usable if location is denied; no manual geocoding or nearby fallback exists.
- Use the shared finite/WGS84 guard and tested haversine formatter. Say "straight-line" and never
  label distance as walking or driving distance. Do not fabricate zero for missing data.
- Never log or persist precise coordinates. The only backend transmission is the origin of an
  explicit route request, and it is not logged or stored. Do not add location ordering,
  turn-by-turn navigation, or background tracking.

## Models

- Immutable Dart classes with explicit `fromJson`/`toJson`; tolerate missing optional fields.
- Never cast a nullable provider field into a non-null model field.
- Keep provider ids opaque.
- Catch `FormatException`/unexpected shapes into a user-facing error, not a crash.
- No codegen unless the model count becomes unwieldy and the developer approves.

## Testing and verification

- `flutter test` for models, API parsing, local Favorites/Compare, map/list states, and screen states.
- Mock the API and inject an in-memory tile provider; no live backend/tile network in default tests.
- `flutter analyze` after changes; report actual output.
- Manual Android checks: camera, gallery, upload, retry, network, restart persistence.
- Do not claim an Android build/run passed unless it was actually executed.

## UX, accessibility, style

- Legible text, adequate contrast, semantic labels, ≥48dp targets; don't use color alone.
- State the supported area where scope/empty results could confuse.
- Keep strings easy to find; full i18n is post-MVP.
- `flutter_lints`; no suppressed lints without a reason. Small widgets; const constructors.
- Do not regenerate platform folders or touch backend code in a Flutter slice.

## Workflow

Before coding: state the screen, states, exact backend contract, and permission/error behavior.
After coding: report files changed, commands with real output, limitations, next slice. Explain why a
state model/package/widget split was chosen. Follow the root vertical-slice workflow and stop after
the approved slice.
