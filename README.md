# Tuklas Lokal

**Identify Tagaytay places from photos. Search them. Route to them. Save and compare them.**

Tuklas Lokal is an Android-first Flutter application with a local FastAPI backend, built for
**Tagaytay City, Philippines**. It is a class project, not a public service. Scope was frozen on
2026-12-01 for a roughly two-day submission.

## Submission MVP

- **Identify (mandatory):** capture or choose a photo, preview/replace it, upload to FastAPI, extract
  visual clues with Gemini, retrieve candidates from Geoapify, enforce the Tagaytay boundary, rank
  deterministically, and show candidates or an honest no-match/insufficient-evidence state.
- **Discover:** search by place name, browse eight app categories, view list or map results, open
  details. Map markers use provider coordinates and preserve the search when switching views. An
  opt-in, foreground-only location action can show straight-line distances; location is not sent to
  search and does not order results. There is no radius filter, nearby endpoint, geocoding, or
  turn-by-turn navigation.
- **Place Details:** provider-backed fields only, missing optional values shown honestly, one
  optional image (safe Geoapify media first, then a conservative Commons fallback), with
  attribution/license/source and loading/missing/fallback states, compact location map,
  straight-line distance when available, attribution, and an explicit Walking or Driving route
  action.
- **Walking and driving routes:** one route to the selected place through FastAPI/Geoapify, with
  real polyline geometry, route distance, estimated time, origin/destination markers, loading,
  retry, no-route, and permission outcomes. The route is never requested automatically.
- **Favorites:** add/remove and view places; stored locally on the device.
- **Compare:** select 2–3 places and compare available fields plus straight-line distance; shared
  session-only local state.

There are no accounts, backend database, cloud sync, Favorites/Compare APIs, reviews, ratings,
provider photo galleries, or multiple images. See [`docs/MVP.md`](docs/MVP.md) for the frozen scope and status.

## Current state

| Area | Status |
|---|---|
| FastAPI foundation, health, errors, Tagaytay scope | Backend verified offline |
| Geoapify name/category search and Place Details | **Live Search and Details passed 2026-12-01**; normalized results and Tagaytay scope verified |
| AI identification (Gemini + candidates) | **Backend implemented; live smoke passed with a synthetic image**; real-photo quality unverified |
| Flutter app | Four-destination shell, Discover name/category search, Place Details with routes, AI Identify, local Favorites, and local Compare implemented with typed API client and offline tests |
| Favorites | Implemented in Flutter with device-local `shared_preferences`; no sync |
| Compare | Implemented in Flutter as in-memory selection (maximum 3); no persistence or sync |
| Map/list discovery and Details map | Implemented with `flutter_map` + Geoapify `osm-carto` tiles; offline tests pass. Live tiles pending a separate public map key |
| Category browsing | All + eight app-owned category chips, category-only and name+category search, stale-response protection, and List/Map synchronization; offline-tested |
| Optional place image | Safe Geoapify `wiki_and_media` image first, then a conservative cached Commons fallback with creator/license/source validation and visible metadata; offline-tested. Live Commons retrieval, Tagaytay coverage, and text-match accuracy unverified |
| Foreground location and distance | Implemented with `geolocator` and shared opt-in state; offline-tested. Real permission prompts and GPS distance remain device-unverified |
| Walking and driving routes | Backend and Flutter implemented; offline-tested. A live provider route was checked separately; physical-device route and permission flow remains unverified |
| Nearby discovery | Implemented in backend but deferred; not a submission feature |

The backend suite is offline and credential-free: **326 tests pass**. Live Geoapify Search and Place
Details calls passed on 2026-12-01. A live Identify smoke test with a synthetic sign image also
passed; real-photo Identify accuracy remains unverified. One live Geoapify Routing check on
2026-12-06 returned both walking and driving routes; physical-device routing remains unverified.

## Architecture

```
Flutter (Android) → FastAPI backend → Geoapify Places (search/details)
                                   → Geoapify Routing (walking/driving)
                                   → Gemini (image clue extraction only)
                                   → Wikimedia Commons (conservative image fallback)
```

FastAPI keeps provider/AI credentials private, enforces the Tagaytay boundary, validates inputs,
normalizes provider data, and returns app-owned schemas. Flutter never calls Geoapify Places,
Routing, Gemini, or Wikimedia Commons directly; it only fetches Geoapify raster map tiles with a
separate public map key. Favorites and Compare are device-local. Current location stays in Flutter memory except for the
origin of an explicitly requested route, which is sent to the local backend and not logged or
stored. No database or authentication exists.

## Stack

- Flutter + Dart, Android-first.
- FastAPI + Python 3.12, managed with `uv`.
- Geoapify for Places search, Place Details, walking/driving routing, and raster map tiles.
- `flutter_map` + `latlong2` for map rendering; no Google Maps SDK.
- Gemini for image clue extraction (implemented; real-photo accuracy unverified).
- Device-local storage for Favorites. Compare selection is in-memory and resets on restart.
- `geolocator` for opt-in, one-shot foreground location. Straight-line distances are calculated
  locally; route distance and time come only from Geoapify through FastAPI.
- Checked-in GeoJSON boundary with OSM provenance; no backend database.

## Development

- Backend: `cd api && uv sync --locked && uv run uvicorn api.main:app --reload`.
- Tests: `cd api && uv run pytest`.
- Flutter: `cd app && flutter pub get && flutter analyze && flutter test`.
- Live maps require a separate public key:
  `flutter run --dart-define=GEOAPIFY_MAP_API_KEY=<map-key>`.
- Android emulator reaches the host at `10.0.2.2:8000`; a physical device needs the host LAN address.
  See [`docs/PROJECT_SETUP.md`](docs/PROJECT_SETUP.md) for networking gaps, API keys, and the current
  Android blocker.
- Never commit `.env` or real provider/AI keys.

## Documentation

- [`docs/PRD.md`](docs/PRD.md) — submission product requirements
- [`docs/MVP.md`](docs/MVP.md) — frozen scope, status, acceptance checklist
- [`docs/ROADMAP.md`](docs/ROADMAP.md) — two-day implementation order
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — responsibilities and API flows
- [`docs/AI_SCANNER.md`](docs/AI_SCANNER.md) — implemented AI contract and offline verification status
- [`docs/TECH_STACK.md`](docs/TECH_STACK.md) — tools and provider limits
- [`docs/PROJECT_SETUP.md`](docs/PROJECT_SETUP.md) — setup, verification, blockers
- [`docs/DECISIONS.md`](docs/DECISIONS.md) — decision log (D-021 scope freeze, D-027 map amendment,
  D-029 foreground location/distance, D-030 category browsing, D-031 optional place image,
  D-032 walking/driving routes, D-033 Commons image fallback)
- [`api/README.md`](api/README.md), [`app/README.md`](app/README.md) — subproject details

Read [`AGENTS.md`](AGENTS.md), then [`api/AGENTS.md`](api/AGENTS.md) or
[`app/AGENTS.md`](app/AGENTS.md) before changing code. Keep work vertical and within the frozen
scope.
