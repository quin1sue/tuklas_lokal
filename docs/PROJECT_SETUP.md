# Project Setup and Verification

**Status:** Updated for the frozen two-day submission on 2026-12-01; amended through the route slice
on 2026-12-06. Scope is in [`MVP.md`](MVP.md); decisions are in [`DECISIONS.md`](DECISIONS.md).

This is a local academic setup. There is no public hosting, database, or authentication. Commands
below are the supported path; anything not run is marked **Unverified**.

## Prerequisites

- Flutter SDK / Dart SDK.
- Android SDK, platform tools, emulator or physical device.
- Python 3.12 with `uv`.
- A Geoapify Places API key.
- A Gemini API key for `POST /api/v1/identify` (default `gemini-3.5-flash-lite`).
- A **separate public Geoapify map-tile key** for live maps (optional; list mode works without it).
- Git.

No database, Docker, or geocoding key is required for the submission. Routing reuses the backend
Places key; Geoapify project keys work across its APIs. Never use the backend Places key as the
Flutter map-tile key.

## Verified environment

These versions were recorded on 2026-11-23; re-check before the demo.

| Tool | Version | Status |
|---|---|---|
| Flutter | 3.47.9 stable | Verified at that time |
| Dart | 3.13.7 | Verified at that time |
| Python (backend) | 3.12.14 | Verified |
| `uv` | 0.13.8 | Verified |
| FastAPI | 0.165.0 | Verified |
| Git | 2.56.1 | Verified |
| Android device | Infinix X6837, Android 13 (API 33) | Detected over ADB on 2026-12-03; disconnected before map installation |
| System JDK | 27.0.1 | Unsupported for AGP; use Android Studio JDK 17–21 |

On 2026-12-03 `flutter build apk --debug` completed and produced a debug APK. A physical Infinix
Android 13 device was detected but disconnected before installation. Live map verification also
requires a separate public Geoapify map-tile key; without it, only the missing-key state can be
checked.

## Repository

- Single root Git repository; no nested repositories.
- App identity: Dart `tuklas_lokal`, Android `ph.tuklaslokal.app`, label "Tuklas Lokal".
- Flutter has the four-destination shell, shared theme, Discover search with list/map views, Place
  Details with a compact map, AI Identify, local Favorites, and local Compare. All planned MVP
  destinations are functional.
- Backend package: `api/src/api/`, entry point `api.main:app`.
- Boundary artifact: `api/src/api/content/geo/tagaytay_city_boundary.geojson` with provenance in the
  adjacent `.SOURCE.md`.
- `.env` is git-ignored; `.env.example` is placeholder-only.

## Backend setup

```bash
cd api
uv sync --locked
cp .env.example .env                 # fill keys locally; never commit
uv run uvicorn api.main:app --reload # http://127.0.0.1:8000
uv run pytest                        # 396 offline tests
curl http://127.0.0.1:8000/health
curl 'http://127.0.0.1:8000/api/v1/places/search?name=Picnic%20Grove&limit=10'
```

`GEOAPIFY_PLACES_API_KEY` is required at startup and is also used for Routing.
`GEOAPIFY_PLACE_DETAILS_API_KEY` is optional and falls back to the Places key.
`GEOAPIFY_GEOCODING_API_KEY` is unused. `AI_API_KEY` is required for
Identify; without it the endpoint returns `ai_error` while the rest of the backend still starts.
`WIKIMEDIA_COMMONS_API` is credential-free and defaults to the Commons Action API. `AI_MODEL`
defaults to `gemini-3.5-flash-lite`.

No linter/type checker is configured; `pyproject.toml` configures pytest only. Formatting is manual.

### Backend verification status

| Check | Result |
|---|---|
| Full test suite | **326 passed** offline on 2026-12-06 (latest observed run) |
| Health and error envelope | Verified offline |
| Tagaytay scope check | Verified offline; boundary loaded/validated |
| Search contract and boundary filtering | Verified offline + live smoke passed 2026-12-01 |
| Place Details contract and scope check | Verified offline + live smoke passed 2026-12-01 |
| Nearby discovery | Implemented and tested, but **deferred** from submission |
| AI identification | **Implemented; offline suite plus one live smoke** including image, AI, retrieval, ranking, and errors |
| Walking/driving routes | **Implemented; offline suite plus one live provider check**; physical-device route pending |
| Live Geoapify Places Search | **Passed** 2026-12-01 (`Picnic Grove`, limit 3) |
| Live Geoapify Place Details | **Passed** 2026-12-01 (first Search result) |
| Live Geoapify Routing | **Passed** 2026-12-06 for both `walk` and `drive`; walking 5,018 m and driving 5,243 m, 192/199 geometry points |
| Live Gemini / Identify | **Passed** 2026-12-01 with a synthetic sign image; real-photo accuracy unverified |
| CORS | **Not configured** |

The tests are deterministic, offline, and credential-free; no test opens a socket to Geoapify or
Gemini.

### Live smoke observations (2026-12-01)

- Search for `Picnic Grove` with `limit=3` returned `200`, two normalized places, and
  `area="Tagaytay City"`; both coordinates passed the local boundary check.
- Place Details for the first Search result returned `200`, the same name/address, and null optional
  website, opening-hours, and description fields.
- Geoapify returned a different opaque provider id for that same Picnic Grove listing in Search and
  Details. Flutter should use the id from the response currently being displayed and must not assume
  Search-id equals Details-id until this identity behavior is settled.
- Identify with a generated `PICNIC GROVE / TAGAYTAY CITY` sign returned `matched` for Picnic Grove.
  No real Tagaytay photograph exists in the repository, so real-photo accuracy is still unverified.

## Android-to-backend networking

### Emulator

Use `http://10.0.2.2:8000` from the Android emulator; it maps to the host's loopback. The backend
command above binds `127.0.0.1`, which is sufficient for the emulator through that mapping.

### Physical device

Use the host computer's LAN address (for example `http://192.168.1.20:8000`) and ensure both devices
are on the same network. Bind uvicorn beyond loopback explicitly:

```bash
cd api
uv run uvicorn api.main:app --host 0.0.0.0 --port 8000
```

Allow the port through the host firewall and do not expose the service to the public internet. The
`API_HOST`/`API_PORT` settings are declared, but the documented uvicorn command is what actually
chooses the bind address.

### Android configuration status

1. **`INTERNET` permission:** present in `app/android/app/src/main/AndroidManifest.xml`, so debug and
   release builds can access the network.
2. **Cleartext HTTP:** the debug manifest sets `android:usesCleartextTraffic="true"` for local
   development. Release builds do not inherit it, so local `http://` is development-only.
3. **CORS:** no middleware exists. Native Android is not subject to browser CORS; add CORS only if a
   Flutter-web/browser client is actually used.
4. **Image/camera permissions:** `image_picker` 1.2.4 delegates to the system camera app and the
   Android Photo Picker, so no `CAMERA` or storage permission is declared. The plugin requires
   Android SDK 24+; the debug APK builds successfully with the project's Flutter defaults. Photos
   are kept in the app cache only and are not persisted by Tuklas Lokal.
5. **Location permissions:** `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION` are declared for
   foreground-only distance and route origins. No background location permission is declared.
   Android asks at runtime only after the user taps Discover's location action or chooses Walking/
   Driving on Details; denial leaves search, maps, details, Favorites, and Compare usable. Permanent
   denial and disabled services offer Android settings actions. No position stream or background
   tracking is used. A route origin is sent only to the local backend, never logged or stored.

## Flutter setup

```bash
cd app
flutter pub get
flutter analyze
flutter test
```

Current state: the four-destination shell, Discover name search with list/map views and opt-in
distances, Place Details with a compact map, distance row, and explicit walking/driving routes, AI
Identify (camera/gallery, preview, multipart upload, four outcome views), local Favorites, and local
Compare exist. Favorites persist
with `shared_preferences` on the device only. Compare selection is in-memory and resets when the app
process ends. `geolocator` provides foreground-only current location; no permission is requested
until the user chooses a location action, and map browsing never requests location. Run the
emulator/default configuration with
`flutter run --dart-define=GEOAPIFY_MAP_API_KEY=<public-map-key>`; for a physical device use:

```bash
flutter run \
  --dart-define=BACKEND_BASE_URL=http://192.168.1.20:8000 \
  --dart-define=GEOAPIFY_MAP_API_KEY=<public-map-key>
```

Replace the example with the host's LAN address and a separate public Geoapify map-tile key.
Flutter tests are offline, use `MockClient`, inject an in-memory tile provider, and inject a fake
location provider; no Geoapify, Gemini, GPS, or runtime permission request is made by the suite.

Before running an Android build, install the Android SDK/platform tools and configure Flutter to use
a compatible JDK (Android Studio's bundled JDK 17–21 is the intended path). Then run:

```bash
flutter doctor -v
flutter build apk --debug
```

Record the actual result; do not assume the build passes.

## Environment variables

Backend template: `api/.env.example`.

| Variable | Submission use |
|---|---|
| `APP_ENV`, `LOG_LEVEL` | Runtime configuration |
| `API_HOST`, `API_PORT` | Declared settings; uvicorn bind is set by the command |
| `GEOAPIFY_PLACES_API_KEY` | **Required** for search and routing at startup |
| `GEOAPIFY_PLACE_DETAILS_API_KEY` | Optional; falls back to Places key |
| `GEOAPIFY_GEOCODING_API_KEY` | Unused/deferred |
| `WIKIMEDIA_COMMONS_API` | Optional HTTPS Commons endpoint; credential-free |
| `AI_API_KEY` | Gemini credential; required for Identify |
| `AI_MODEL` | Gemini model; default `gemini-3.5-flash-lite` |
| `AI_TIMEOUT_SECONDS` | Gemini request budget; default 30 |
| `AI_MAX_IMAGE_BYTES` | Image byte cap; default 8 MiB |
| `AI_MAX_IMAGE_PIXELS` | Decoded pixel cap; default 40 MP |

Flutter configuration uses `--dart-define` for the backend base URL (`BACKEND_BASE_URL`) and the
separate public map-tile key (`GEOAPIFY_MAP_API_KEY`). The map key is public/extractable by design;
never put a private Geoapify Places, Geocoding, or Gemini key in Flutter. A missing map key shows a
configuration message in the map view and does not affect list search.

## Manual live Identify smoke test

Run this only with your own credentials. It sends the chosen image to Gemini and query text to
Geoapify; do not use a private photo you are unwilling to upload.

1. Put real values in `api/.env`:
   ```dotenv
   GEOAPIFY_PLACES_API_KEY=...
   AI_API_KEY=...
   AI_MODEL=gemini-3.5-flash-lite
   ```
2. Start the backend from `api/`:
   ```bash
   uv run uvicorn api.main:app --host 127.0.0.1 --port 8000
   ```
3. Confirm startup and basic provider access:
   ```bash
   curl -i http://127.0.0.1:8000/health
   curl -i 'http://127.0.0.1:8000/api/v1/places/search?name=Picnic%20Grove&limit=3'
   ```
4. Send a clear Tagaytay place photo:
   ```bash
   curl -i -X POST http://127.0.0.1:8000/api/v1/identify \
     -F 'image=@/absolute/path/to/photo.jpg'
   ```
5. Expected: HTTP 200 with `outcome` one of `matched`, `possible_matches`,
   `insufficient_evidence`, or `no_matches`; matches contain only Geoapify-backed place fields and
   deterministic reasons. No score or confidence is present.
6. Check errors without exposing secrets:
   - Corrupt/unsupported image → 422 `invalid_image`.
   - Missing `AI_API_KEY` → 502 `ai_error`.
   - Geoapify quota → 429 `quota_exceeded`; timeout → 504 `provider_timeout`; other provider failure
     → 502 `provider_error`.
7. Record the date, model, image type, HTTP status, and outcome. Do not paste keys or full image data
   into logs, reports, or chat.

A successful live request is **not** covered by automated tests; do not claim it until you observe
the response yourself.

## Setup acceptance status

- Backend installs from `uv.lock`: Verified previously.
- Backend tests: **326 passed** on 2026-12-06.
- Search, details, scope: Search and Details passed live smoke tests; scope enforcement is verified
  offline and both live result coordinates passed the boundary check.
- Routing: **Implemented and offline-tested** for walking/driving, destination-only scope, geometry,
  no-route, and provider errors. One live provider route was checked on 2026-12-06; no physical-
  device route or real permission flow was verified.
- AI identification backend: **Implemented; 326 tests pass offline**. Live Gemini and Geoapify
  Identify flow passed on 2026-12-01 with a synthetic sign image; real-photo accuracy is unverified.
- Flutter screens: **shell, Discover name/category search with list/map and distance labels,
  Place Details with map, optional image, and routes, Identify, Favorites, and Compare
  implemented** with 229 offline tests.
  On-device map/tile and location/permission verification remains outstanding until a public map
  key and a stable Android device are available.
- Android build/run: **debug APK builds**; the Infinix Android 13 device disconnected before the
  map build could be installed. No public map key was available during this run, so live tiles and
  marker positions remain unverified.
- Secrets in Git: no real keys observed in tracked files; `.env` remains ignored.
