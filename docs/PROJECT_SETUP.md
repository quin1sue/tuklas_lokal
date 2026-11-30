# Project Setup Notes

Verification log for the local development environment. Commands and versions below were
observed by running them on the developer machine; anything not run is marked **Unverified**.

## Prerequisites
- Flutter SDK and Dart SDK.
- Android Studio or Android SDK tools (cmdline-tools, platform, build-tools).
- Android emulator or Android device with developer options/USB debugging.
- Python 3.12 environment for the FastAPI backend, managed with `uv`.
- A Geoapify account and a Places API key. `GEOAPIFY_PLACES_API_KEY` is **required** for backend startup; Place Details uses it too unless the optional `GEOAPIFY_PLACE_DETAILS_API_KEY` is set. The Geocoding key is still unused.
- Git.

## Verified environment (2026-11-23)

| Tool | Version | Command run | Status |
|---|---|---|---|
| Flutter | 3.47.9 stable (framework `c197ca5199`) | `flutter --version` | Verified |
| Dart | 3.13.7 | `dart --version` | Verified |
| Python (system) | 3.14.10 | `python3 --version` | Verified |
| Python (backend venv) | 3.12.14 | `uv run python -c "import sys; print(sys.version)"` | Verified |
| uv | 0.13.8 | `uv --version` | Verified |
| FastAPI | 0.165.0 | `uv run python -c "import fastapi; print(fastapi.__version__)"` | Verified |
| Java (system JDK) | 27.0.1 | `java -version` | Verified, unsupported for AGP |
| Git | 2.56.1 | `git --version` | Verified |
| Gradle wrapper | 9.3.1 | `app/android/gradle/wrapper/gradle-wrapper.properties` | Configured |
| AGP / Kotlin | 9.1.0 / 2.4.0 | `app/android/settings.gradle.kts` | Configured |
| Android SDK / `adb` | — | `flutter doctor -v` | **Missing (blocker)** |
| Android emulator/device | — | `flutter doctor -v` | **Missing (blocker)** |

### Compatibility notes
- The backend pins Python 3.12 via `api/.python-version`; `pyproject.toml` requires `>=3.12`.
  The system Python 3.14 is only used by `uv` to create the 3.12 environment, not to run FastAPI.
- AGP 9.1 is tested against JDK 17–21. The system JDK 27 is likely incompatible; once Android
  Studio is installed, point Flutter at its bundled JDK
  (`flutter config --jdk-dir=/path/to/android-studio/jbr`). **Unverified** until an Android build runs.
- Gradle 9 + AGP 9.1 + Kotlin 2.4 is a new combination; the first
  `flutter build apk --debug` is the real compatibility test. **Not yet run.**

## Android setup blocker

`flutter doctor -v` currently reports `✗ Unable to locate Android SDK` and no `adb`. Until an SDK,
platform tools, and an emulator/device exist, no Android build or run can be verified. Desktop
Linux builds are available but are not the product target and were not required by Phase 0.

`app/android/local.properties` is machine-local and git-ignored. It must keep `flutter.sdk=<path>`;
Gradle reads it in `settings.gradle.kts`.

## Repository layout and Git
- Single Git repository at the project root (`main` branch).
- No nested repositories. `api/.git` was removed after confirming it had no commits.
- Root `.gitignore` is the source of truth for secrets and generated output; `app/.gitignore`
  and `api/.gitignore` add package-specific rules.
- App identity: Dart package `tuklas_lokal`, Android `applicationId`/`namespace`
  `ph.tuklaslokal.app`, display label "Tuklas Lokal".
- Platform folders for iOS, Linux, macOS, web, and Windows were removed in Phase 0: the product
  is Android-first. Re-add later only if a platform becomes an explicit target
  (`flutter create --platforms=<name> .`).

## Backend setup commands

```bash
cd api
uv sync --locked                      # create/refresh .venv from uv.lock
uv run uvicorn api.main:app --reload  # serve at http://127.0.0.1:8000
curl http://127.0.0.1:8000/health      # {"status":"ok","service":"tuklas-lokal-api","version":"0.1.0"}
uv run pytest                         # offline, credential-free tests
curl 'http://127.0.0.1:8000/api/v1/places/search?name=Picnic%20Grove'
```

The ASGI app lives in `api/src/api/main.py` and creates `app` through `create_app()`. The package
layout decision is recorded in [`DECISIONS.md`](DECISIONS.md) D-016. `GET /health` only proves the
API process is responding; it makes no provider calls, so it does not verify Geoapify, the vision
AI provider, or internet access.

### Phase 1 foundation verification (2026-11-29)

| Check | Command | Result |
|---|---|---|
| Tests | `cd api && uv run pytest` | Verified — 5 passed |
| Server starts | `uv run uvicorn api.main:app --host 127.0.0.1 --port 8000` | Verified — startup log, `Application startup complete` |
| Health endpoint | `curl http://127.0.0.1:8000/health` | Verified — `200` with `{"status":"ok","service":"tuklas-lokal-api","version":"0.1.0"}` |
| Unknown route | `GET /api/v1/nope` | Verified — FastAPI default `404` |
| Shutdown | `SIGTERM` to the uvicorn process | Verified — lifespan shutdown log then `Application shutdown complete` |

No linter or type checker is configured yet: `ruff` was intentionally not added in this slice
(it has no approved need yet). Formatting is left to the developer's editor for now.

### Tagaytay boundary and scope verification (2026-11-29)

- Artifact: `api/src/api/content/geo/tagaytay_city_boundary.geojson` — OSM relation 1491134,
  ODbL 1.0, 579 positions, retrieved 2026-11-29. Provenance: `tagaytay_city_boundary.SOURCE.md`
  beside it; decision: D-013.
- Loaded and validated once at startup (`Loaded boundary Tagaytay City ... points=579` in the log);
  a missing or malformed file stops the process instead of silently marking everywhere out of scope.
- `GET /api/v1/scope/check` verified with `curl`: Olivarez Plaza → `in_scope: true`; Alfonso town
  centre → `in_scope: false`; latitude 999 → `422` `invalid_request` envelope.
- Tests: `tests/test_geo.py` (predicate edge cases), `tests/test_scope.py` (artifact metadata plus
  five independently geocoded landmarks), `tests/test_scope_api.py` (endpoint and envelope).
- Landmark checks were validated against Nominatim on 2026-11-29; re-run them if the artifact is
  replaced (procedure in `SOURCE.md`).

### Place search, details, and nearby verification (2026-11-30)

| Check | Command | Result |
|---|---|---|
| Tests | `cd api && uv run pytest` | Verified — 218 passed in 0.92s |
| Endpoints (offline) | `TestClient` with an injected fake provider client | Verified — nearby, search (including every app category), and details: success, empty, validation, out-of-scope, radius/category filtering, quota, timeout, and provider-error paths |
| Provider clients (offline) | `httpx.MockTransport` | Verified — request shape, parsing, 400/429/timeout/transport/malformed payload mapping for search and details |
| Nearby distance/ordering | Service tests | Verified — haversine metres, nearest-first sorting, deterministic ties, exact-radius tolerance, invalid coordinates |
| Live Geoapify search/details/nearby | `curl` with a real key | **Not run** — no live provider call was made in these slices |

The suite remains deterministic, offline, and credential-free: `tests/conftest.py` sets an obvious
placeholder Places key, and no test opens a socket to Geoapify.

## Environment variables
- Backend template: `api/.env.example` (variable names and placeholders only, no realistic keys).
- Local file: `cp api/.env.example api/.env` — `.env` is git-ignored and must never be committed.
- Current variables: `APP_ENV`, `LOG_LEVEL`, `API_HOST`, `API_PORT`, `GEOAPIFY_PLACES_API_KEY`,
  `GEOAPIFY_GEOCODING_API_KEY`, `GEOAPIFY_PLACE_DETAILS_API_KEY`, `AI_API_KEY`. The runtime settings
  read all of them, but only `GEOAPIFY_PLACES_API_KEY` is enforced: the app **fails at startup**
  when it is missing, because place search depends on it. `GEOAPIFY_PLACE_DETAILS_API_KEY` is used
  for Place Details when set and otherwise falls back to the Places key; the Geocoding and AI keys
  remain unused until their slices.
- Settings are loaded once through `get_settings()` (`pydantic-settings`), from environment
  variables with an optional local `.env`. Real environment variables win over `.env`. Credentials
  use `SecretStr`, so logging the settings object cannot print a key.
- **Resolved in Phase 1 (superseded note):** the old settings module declared
  `places_api_key`/`geocoding_api_key`/`place_details_api_key`/`map_tiles_key` at `api/core/config.py`
  and had no AI field. Settings now use the Geoapify/`AI_API_KEY` names above, omit `map_tiles_key`
  (tiles are a client concern), and live at `api/src/api/core/config.py`.
- Flutter has no env file. Client configuration uses `--dart-define`, for example
  `BACKEND_BASE_URL` and a public `MAP_TILES_KEY`. Only the map-tile key is a credential, and it is
  public by nature (see below); the backend base URL is not a secret.

## Local backend access
- Android emulator generally reaches the host machine through `10.0.2.2`; confirm the emulator type.
- A physical device needs the host's LAN address and the same network; use a development-only
  binding and understand the firewall/network exposure. Do not expose the backend publicly.
- Expected base URLs once a route exists: `http://10.0.2.2:8000` (emulator),
  `http://<host-lan-ip>:8000` (device), `http://127.0.0.1:8000` (desktop/tests).

## External credentials
Before configuring any provider:
1. Check official current API docs.
2. Verify the needed endpoints and model IDs (AI model availability is still provisional).
3. Review terms, data retention, attribution, pricing, quotas, and free-tier limitations.
4. Keep the mobile map key separate from backend keys and apply the restrictions Geoapify actually
   supports (IP/referrer/origin). Geoapify documents **no** Android app-package restriction, so treat
   the tile key as public and extractable rather than assuming app identity protects it.
5. Keep backend-only credentials in `api/.env`.
6. Configure budget alerts/quotas where supported.
7. Never paste credentials into agent prompts or commit them.

Provider choice is **Accepted: Geoapify** (`docs/DECISIONS.md`, D-011). Tagaytay-only scope is
**Accepted** (D-012) with an accepted boundary source (D-013); Places search (D-017), Place
Details (D-019), and nearby discovery (D-020) are implemented. Geocoding and the AI provider/model
(D-015) remain future slices.

### Geoapify specifics
- Keys are not API-scoped: any project key works with any Geoapify API, so separate keys exist for
  restrictions and rotation, not capability.
- Documented key restrictions are allowed IP addresses, HTTP referrers, and allowed origins. There
  is **no documented Android package restriction**, so the Flutter map-tile key cannot be bound to
  the app and must be treated as public/extractable.
- Free plan: 3,000 credits/day, up to 5 requests/second; keep `limit` small while testing.
- Required attribution when data is shown: "© OpenStreetMap contributors" always; "Powered by
  Geoapify" on the Free plan; "© OpenMapTiles" for styles other than `osm-carto`.

## Setup acceptance status
- Flutter app resolves dependencies, analyzes cleanly, and passes its existing widget test: Verified
  (see task report for command output).
- Backend environment installs from `uv.lock` and imports FastAPI: Verified.
- Backend server starts and serves a health check: Verified (2026-11-29, see Phase 1 table above).
- Tagaytay boundary artifact exists with recorded provenance and the scope check classifies known
  in-area and out-of-area landmarks correctly: Verified (2026-11-29).
- Place search is bounded to Tagaytay, normalizes provider results, and handles provider failures:
  Verified offline with tests (2026-11-30). A live Geoapify request is **not yet verified**.
- Flutter app builds for Android: **Not yet** — blocked by missing Android SDK.
- Git repository contains no credentials: Verified by ignore checks and inspection.
