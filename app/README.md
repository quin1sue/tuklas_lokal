# Tuklas Lokal — Flutter App

Android-first Flutter client for the frozen two-day submission. Project scope and architecture live
at the repository root.

- Client rules: [`AGENTS.md`](AGENTS.md)
- Frozen MVP: [`../docs/MVP.md`](../docs/MVP.md)
- Architecture: [`../docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md)
- Setup and Android networking: [`../docs/PROJECT_SETUP.md`](../docs/PROJECT_SETUP.md)

## Current state

The app shell, Discover name/category search with list/map views, Place Details with a location map,
AI Identify, local Favorites, and local Compare are implemented:

- Persistent four-destination bottom navigation: Discover, Identify, Favorites, Compare. The shell
  uses `NavigationBar` and an `IndexedStack`, so Discover keeps its query, results, and scroll
  position when the user switches tabs.
- Discover: search input, category selection, empty-input validation, clear, loading, results,
  empty, error, and retry states, a screen header, result cards, Tagaytay scope note, and
  backend-supplied Geoapify/OpenStreetMap attribution. An All + eight-category chip bar uses the
  app-owned `AppCategory` enum; selecting a category searches immediately, a text query can be
  combined with it, clearing text keeps the category, and All removes the restriction. A List/Map
  toggle shows the same results on an interactive Geoapify map, keeps the query and results, fits
  the camera to provider coordinates, and opens a
  compact selected-place card and the shared Details screen. An opt-in location control requests a
  one-shot foreground position and shows straight-line distances on result and selected-map cards;
  search continues to work if location is denied or unavailable.
- Place Details: tap a Discover result or map marker to open a dedicated screen that loads
  `GET /api/v1/places/{provider_place_id}`. It has loading, success, error, and retry states, renders
  an optional single provider image with source attribution/loading/missing/failure states, name,
  category, address, description, website, opening hours, coordinates, a straight-line distance row,
  a compact location map, and attribution, and shows "Not available" for missing optional fields.
  A Route card offers Walking or Driving only after an explicit tap. It reuses the shared foreground
  location, sends the request through the backend, and draws the real route polyline with
  origin/destination markers, provider distance and estimated time, loading/retry/no-route states,
  and a Clear action. Back returns to the preserved Discover query, results, selected marker, and
  scroll position.
- Identify: take a photo or choose one from the gallery, preview it, retake/replace it, then submit
  to `POST /api/v1/identify`. Loading, request errors, and the four honest outcomes
  (`matched`, `possible_matches`, `insufficient_evidence`, `no_matches`) each have their own view.
  Match reasons and attribution come from the backend; candidates open the shared Place Details
  screen. The app does not save the photo.
- Favorites: save/remove a place from Discover results or Identify candidates with the heart action,
  and view saved places in the Favorites tab. Favorites are stored on the device with
  `shared_preferences`, use the opaque provider id as the key, survive restarts, and never
  synchronize between devices or users. Saved places open the shared Details screen.
- Compare: select up to three unique places from Discover, Identify, or Favorites. The Compare tab
  shows each selected place's cached Details image or a placeholder, name, category, address,
  coordinates, straight-line distance, and Details-backed description, opening hours, and website,
  with an empty-state link back to Discover.
  Selection is shared in memory across tabs, capped at three, and resets when the app process ends;
  it is not saved to the device or synchronized. Details responses and per-place loading/errors are owned by the shared
  Compare store, cached for the app session, and invalidated when a place is removed.
- A shared theme (`lib/theme/app_theme.dart`) defines the palette, spacing, radii, typography, and
  component styles used by every screen.
- Typed models for the app-owned Search response.
- One API client for Search, Details, Identify, and Routes; widgets do not build URLs or call HTTP.
- Offline model, API-client, and widget tests. Image selection is injectable, so the suite never
  needs a camera, gallery, or live provider call.

Place Details is opened from Discover, Identify, Favorites, and Compare.

Flutter dependencies beyond the SDK:
- `package:http` — injectable client with `MockClient` support for offline tests.
- `image_picker` — maintained system camera/gallery picker; Android needs no camera or storage
  permission because it delegates to the system apps.
- `http_parser` — declares the image MIME type on the multipart part (already a transitive `http`
  dependency).
- `shared_preferences` — the lightest adequate device-local store for Favorites; no database or
  backend endpoint.
- `flutter_map` + `latlong2` — raster map rendering, route polylines, markers, and camera fitting
  without the Google Maps SDK. Tiles come from Geoapify with a separate public map key; place and
  route data still come from the backend.
- `geolocator` — maintained foreground location provider behind an injectable service. Permission is
  requested only from an explicit user action; no background location or position stream is used.
  Straight-line distance is computed locally with the shared haversine formatter.

Navigation uses Flutter's built-in widgets; no navigation/routing package, image-processing, or
state-management package was added. `geolocator` is used only for opt-in foreground location.

## Commands

```bash
cd app
flutter pub get
flutter analyze
flutter test
```

Run against the Android emulator default:

```bash
flutter run --dart-define=GEOAPIFY_MAP_API_KEY=<public-map-key>
```

`GEOAPIFY_MAP_API_KEY` is a **separate public** Geoapify map-tile key. It is extractable from the
app by design, must not be the backend Places key, and is never logged. Without it, list search still
works and the map view shows a configuration message. See the root README and
[`../docs/PROJECT_SETUP.md`](../docs/PROJECT_SETUP.md).

The default backend URL is `http://10.0.2.2:8000`, which maps from the emulator to the host's
loopback. To use a physical device, bind the backend beyond loopback and pass the host's LAN address:

```bash
# Terminal 1, from the repository root
cd api
uv run uvicorn api.main:app --host 0.0.0.0 --port 8000

# Terminal 2
cd app
flutter run \
  --dart-define=BACKEND_BASE_URL=http://192.168.1.20:8000 \
  --dart-define=GEOAPIFY_MAP_API_KEY=<public-map-key>
```

Replace the example LAN address with the host's actual address. Both devices must be on the same
network, and the port must be allowed through the host firewall.

Android networking:

- `INTERNET` is in the main manifest, so debug and release builds can reach the backend.
- `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION` support opt-in foreground distances; no
  background location permission is declared.
- The debug manifest permits cleartext HTTP for local development.
- Release builds do not allow cleartext HTTP; do not use a local `http://` backend in a release build.
- Native Android does not need CORS.

## Status

- Flutter foundation: four-destination shell and shared theme implemented.
- Name/category search, results list, and Place Details: implemented. Category filtering uses the
  existing Search endpoint; no category-list request is made. Place Details and Compare show at
  most one optional backend-supplied image (Geoapify or the conservative Commons fallback), with
  attribution/license/source and Flutter's built-in image cache; Flutter never calls either provider.
- AI Identify: camera/gallery, preview, retake/replace, multipart upload, four outcome views, error
  retry, and candidate-to-Details navigation implemented.
- Favorites: local add/remove/list/persistence implemented with `shared_preferences`.
- Compare: shared in-memory selection of up to three places, cross-tab count, empty/one/two/three
  layouts, cached Details with independent retry, removal, clear-all, and Details navigation.
- Map/list discovery: toggle, provider-coordinate markers, camera fit, marker selection, compact
  card, Details navigation, invalid-coordinate and missing-key states, tile-error banner, and visible
  Geoapify/OpenStreetMap attribution. Details has a compact centered map.
- Opt-in foreground location and straight-line distance: shared `LocationStore`, permission/service
  states, Android settings recovery, and consistent Discover/Details/Compare formatting. Automated
  tests use a fake provider; real GPS and permission prompts remain device-unverified.
- Walking and driving routes: explicit Details action, profile choice, location permission recovery,
  typed request/response models, real polyline and route bounds, origin/destination markers, route
  distance and duration distinct from straight-line distance, cancel/stale-response protection,
  no-route and retry states. Offline-tested; no physical-device route was verified.
- Offline Flutter suite: **230 tests pass**; map tests inject an in-memory tile provider, location
  tests inject a fake device provider, image tests inject in-memory or failing providers, and route
  tests inject backend responses and never call Geoapify.
- Place Details: implemented from Discover, Identify, Favorites, and Compare, with typed contract
  and ID handling documented in `docs/DECISIONS.md` D-023 and D-026.
- Android build: `flutter build apk --debug` succeeds. Live map tiles/device positions remain
  unverified: no public map key was supplied, and the Infinix device disconnected before the map
  build could be installed.
