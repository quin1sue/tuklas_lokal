# Tuklas Lokal — Submission MVP

**Status:** Frozen 2026-12-01, amended 2026-12-03 for map/list discovery, the Details map,
foreground location/distance, and one optional provider image, 2026-12-06 for one explicit
walking/driving route, and 2026-12-09 for the conservative Commons image fallback. See
[`PRD.md`](PRD.md) for product requirements, [`ROADMAP.md`](ROADMAP.md) for order, D-021 for the
scope freeze, D-027 for maps, D-029 for location/distance, D-031/D-033 for place images, and D-032
for routing in [`DECISIONS.md`](DECISIONS.md).

## Objective

Deliver a demonstrable Android-first app for **Tagaytay City only**, backed by a local FastAPI
service. The mandatory centerpiece is AI photo identification. Search, place details, local
Favorites, local Compare, map/list discovery, and one explicit walking/driving route complete the
demo. There are no accounts, database, cloud sync, nearby discovery UI, geocoding, turn-by-turn
navigation, or recommendation engine.

The backend is authoritative for the Tagaytay boundary and for all place facts. Gemini supplies
image clues only. Geoapify supplies candidate/place records.

## Priority classes

### Mandatory submission requirements

- **A. AI identification**
  - Camera capture and gallery selection.
  - Preview, retake, and replace before upload.
  - Upload to FastAPI.
  - Gemini clue extraction, schema-validated by the backend.
  - Geoapify candidate retrieval, bounded to Tagaytay.
  - Local boundary filtering and simple deterministic ranking.
  - Candidate results, plus honest insufficient-evidence, no-match, loading, and error states.
  - No AI-invented place facts and no unsupported confidence percentages.

- **B. Discover/search**
  - Name search through `GET /api/v1/places/search`.
  - Browse the eight existing app categories with an All option. Categories are static app-owned
    values; selecting one searches immediately, and a text query can be combined with it. Clearing
    text keeps the category, All removes the restriction, and All with empty text returns to the
    initial prompt rather than requesting every place.
  - List and interactive map views of the same results; open reusable place details.
  - Map markers use provider coordinates, fit the camera to available results, and show a selected
    place card. Map/List switching preserves the query and results.
  - Opt-in foreground location may show straight-line distances on results. It is not sent to the
    search endpoint, does not order results, and is never required. No nearby endpoint is used;
    there is no radius control, routing from Discover, or geocoding.

- **C. Place details**
  - `GET /api/v1/places/{provider_place_id}`.
  - Display only fields the backend supplies; missing optional fields are honest.
  - Display at most one optional image: a safe Geoapify place-media image first, otherwise the
    conservative, cached Wikimedia Commons fallback under D-033, with source/attribution/license,
    loading, missing, and failed states. No galleries or client-side provider calls.
  - Display a compact location map centered on provider coordinates and a straight-line distance
    when shared location is available.
  - Offer a user-initiated Walking or Driving route. Reuse the shared foreground location, request
    permission only after that action, call `POST /api/v1/routes`, draw the real route on the map
    with origin/destination markers, and show route distance, estimated duration, profile, loading,
    retry, no-route, permission, and clear states. Keep route distance distinct from straight-line
    distance.
  - Display OSM/Geoapify attribution for place data, routes, and map tiles.

- **D. Favorites — local only**
  - Add/remove and view saved places.
  - Persist on the device.
  - No backend, account, or cloud sync.

- **E. Compare — local only**
  - Select up to three unique places from Discover, Identify, or Favorites.
  - Share the selection, Details cache, and current-location distance across tabs for the app
    session only.
  - Show empty, one-place, two-place, and three-place states; link the empty state to Discover.
  - Compare only backend-available fields and straight-line distance; show missing values honestly.
  - No comparison API, database, or persistence.

- **Cross-cutting**
  - Backend validation, Tagaytay enforcement, normalized contracts, provider error handling,
    attribution, and offline tests.

### Important but time-dependent

These improve the demo but must not displace the mandatory flows:
- Additional permission-recovery and GPS-accuracy polish on a physical device.
- Showing a short, factual match reason for AI candidates.
- Supporting three comparison items rather than two.
- Extra polish for image preview, retry, and empty/error states.
- Accessibility polish and a rehearsed demo script.

If time runs short, cut polish and breadth before cutting A–E.

### Deferred / out of scope

- Turn-by-turn or voice navigation, route history, multiple destinations, offline routing,
  geocoding, and location-based search ordering.
- Nearby discovery as a product surface. The existing code is **implemented but deferred**; no UI,
  no new work, and no milestone.
- Geocoding, address search, manual location search, radius/distance filters.
- Interest preferences, recommendation engine, curated Featured/Hidden Gems.
- Favorites/Compare backends.
- Authentication, accounts, database, cloud persistence.
- Pagination and rate-limiting infrastructure. The only cache is the bounded in-memory Commons
  image-selection cache from D-033.
- Reviews, ratings, price levels, user photos, image galleries, and multiple provider images. The
  single optional image from D-031/D-033 is in scope.
- AI chat, multi-agent workflows, fine-tuning, complex ranking.
- Public hosting, iOS/web polish.

## Backend status — verified against code on 2026-12-09

| Capability | Status | Evidence / limitation |
|---|---|---|
| FastAPI foundation, settings, logging, error envelope | **Verified offline** | App creates, health route exists, tests pass |
| Tagaytay boundary + `GET /api/v1/scope/check` | **Verified offline** | Checked-in OSM polygon, point-in-polygon, tests |
| `GET /api/v1/places/search` | **Verified offline + live smoke** | Name/category search, boundary enforcement, normalized results, and errors; live `Picnic Grove` request passed |
| `GET /api/v1/places/{provider_place_id}` | **Verified offline + live smoke** | Provider-id details, boundary check, normalized fields, optional Geoapify image plus conservative cached Commons fallback, and errors; live Details request passed |
| `GET /api/v1/discover/nearby` | **Implemented, deferred** | Code and tests exist, but it is outside the submission and must not be extended |
| `POST /api/v1/identify` + AI workflow | **Implemented; offline suite + live smoke** | Image validation, Gemini clue schema/client, bounded Geoapify retrieval, deterministic ranking, and errors; live smoke used a synthetic sign image, so real-photo accuracy is unverified |
| `POST /api/v1/routes` | **Implemented; offline suite + live provider check** | Walking/driving profiles, destination-only Tagaytay check, normalized LineString, distance/time, attribution, no-route and provider errors; physical-device route unverified |
| CORS middleware | **Not configured** | Native Android does not require CORS; needed only for a browser/Flutter-web client |
| Android local-network readiness | **Configured; device run unverified** | `INTERNET` is in the main manifest; debug permits local cleartext HTTP and release does not; see setup |

The backend test suite is **326 passed** offline as of 2026-12-06. It covers search, details, scope,
AI image validation, Gemini output parsing and failures, candidate retrieval/ranking, Identify API
outcomes, walking/driving route validation and normalization, nearby (deferred), categories, and
provider errors. Separately, one live Identify smoke
test passed with real Gemini and Geoapify credentials on 2026-12-01 using a synthetic sign image;
real-photo accuracy remains unverified.

## Acceptance checklist

### AI identification — mandatory
- [ ] User can take a photo. (Flutter pending)
- [ ] User can select a gallery image. (Flutter pending)
- [ ] User can preview and retake/replace the image. (Flutter pending)
- [ ] Upload disclosure is shown. (Flutter pending)
- [x] Backend accepts a validated image and calls Gemini. (offline suite; live smoke passed)
- [x] Gemini output is validated; no place facts are accepted from it.
- [x] Geoapify candidates are bounded to Tagaytay and locally filtered.
- [x] Candidates are deterministically ranked.
- [x] Matched, possible-match, insufficient-evidence, and no-match states are honest.
- [ ] Loading, upload, AI, provider, and timeout failures have retry/error UI. (Flutter pending)
- [x] Candidate details use provider-backed fields only.
- [x] Live Gemini + Geoapify smoke test. (synthetic sign image on 2026-12-01; real-photo accuracy pending)

### Discover and details — mandatory
- [x] User can search by name. (Flutter Search slice; offline tests pass)
- [x] User can browse all eight categories with All selected by default. Category selection,
  category+text search, clearing text while keeping the category, and returning to All are tested
  offline.
- [x] Results appear in a list. (Flutter Search slice)
- [x] Results appear on a map with provider coordinates, marker selection, and preserved List state.
  (offline tests; live tiles pending a public map key)
- [x] User can open a reusable Place Details screen.
- [x] Optional location shows straight-line distances on results without changing search; search
  still works when location is denied. (offline tests; device prompts pending)
- [x] Details show only supplied fields, a compact location map, straight-line distance, and provider
  attribution.
- [x] Details show one optional image when supplied, with source attribution/license and loading,
  missing, and failure fallbacks; Compare reuses the same cached image. (offline tests with mocked
  Geoapify and Commons; live Tagaytay Commons coverage and rendering unverified)
- [x] An explicit Details action offers Walking or Driving, reuses or requests foreground location
  only after that choice, draws the provider route with origin/destination markers, and shows route distance,
  duration, loading, no-route, retry, and clear states. (offline tests; physical-device route pending)
- [x] Route distance is labelled separately from straight-line distance.
- [x] Route destination scope is enforced in the backend without rejecting an origin outside
  Tagaytay. (offline tests)
- [x] Search empty, network, timeout, quota, and provider-error states are handled. (Flutter Search slice; other flows pending)

### Favorites and Compare — mandatory, local only
- [x] User can add/remove a favorite.
- [x] Saved favorites are viewable and persist across restart.
- [x] User can add/remove 2–3 comparison items.
- [x] Comparison uses available fields only and marks missing data.
- [x] No Favorites or Compare backend is used.
- [x] Compare shows a straight-line Distance row when location is available and an honest fallback
  otherwise.

### Device location and distance — mandatory
- [x] Location permission is requested only after an explicit distance or route action.
- [x] Denied, permanently denied, services-disabled, requesting, unavailable, and error states are
  distinct.
- [x] Only foreground coarse/fine location permissions are declared; no background tracking.
- [x] Device and destination coordinates are validated before distance calculation.
- [x] Straight-line meters/kilometers display consistently in Discover, Details, and Compare.
- [ ] Real permission prompts, GPS accuracy, and distances verified on an Android device.

### Reliability and security
- [ ] No API key is committed or embedded in Flutter.
- [ ] Backend and AI keys remain in local environment configuration.
- [ ] Tagaytay remains backend-authoritative.
- [ ] Attribution is displayed where place data appears.
- [ ] Default tests are offline and credential-free.
- [ ] Android demo runs on an emulator or device.
- [ ] Claims in the presentation match verified results; unverified paths are labelled.

## Definition of done

The submission is done when the mandatory A–E flows and one explicit walking/driving route work
end-to-end in a stable Android demo, the AI path uses Gemini plus Geoapify without inventing place
facts, local Favorites and Compare survive normal use, the Tagaytay boundary is enforced by the
backend, and the documented setup/tests match the code. Backend Search, Details, Identify, and
Routing plumbing are live-verified; Flutter flows are implemented and offline-tested. An Android
device run and a real-photo Identify accuracy test are still required and must not be described as
complete.
