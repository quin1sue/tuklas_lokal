# Roadmap — Two-Day Submission

**Status:** Updated 2026-12-06. This is a deadline-oriented order, not the original full-product
roadmap. Scope is in [`MVP.md`](MVP.md) and [`PRD.md`](PRD.md); D-021 records the scope freeze,
D-027 reintroduces map/list discovery, D-029 adds foreground location/distance, and D-032 adds one
explicit walking/driving route.

Work in small vertical slices. The AI identification path is the highest priority. Do not start a
new feature while a mandatory flow is incomplete. Do not schedule deferred features as milestones.

## 1. Documentation and scope freeze — in progress / mostly done

- Freeze the submission MVP across PRD, MVP, architecture, decisions, setup, stack, README, feature
  catalog, AI scanner, and AGENTS files.
- Preserve stable completed code and historical decisions.
- Mark nearby discovery as implemented-but-deferred, not as a submission feature.
- Record AI identification as mandatory and the next backend priority.

**Exit:** Every specification describes the same reduced scope and the same backend status.

## 2. AI identification backend — implemented, synthetic-image live smoke passed

- [x] Verify the maintained Gemini SDK, image input, structured output, and a suitable model.
- [x] Add a thin Gemini client, validated clue schema, and configurable model.
- [x] Add `POST /api/v1/identify` with decoded-image validation and upload limits.
- [x] Reuse the existing Geoapify search client and Tagaytay boundary.
- [x] Add deterministic candidate matching and outcomes: matched, possible matches, insufficient
  evidence, no matches.
- [x] Map `invalid_image`, `ai_error`, provider timeout/quota, and malformed output to the existing
  error contract.
- [x] Add offline tests with fake Gemini and Geoapify clients; no live calls in the default suite.
- [x] Run one controlled live smoke test with real credentials. (synthetic sign image, 2026-12-01)

**Exit:** Offline flow and the live SDK/provider plumbing are verified. A real-photo accuracy test
remains outstanding before claiming production-level verification.

## 3. Backend integration readiness — partially complete

- Freeze the Search and Details contracts already implemented; do not redesign them.
- Confirm the AI request/response contract and keep it app-owned.
- Add CORS only if a browser/Flutter-web client will call the backend; native Android does not need
  it.
- For Android: ensure `INTERNET` permission is present in the release manifest, configure local
  cleartext HTTP for development, document emulator `10.0.2.2` and physical-device LAN addresses,
  and bind the local server appropriately.
- Live Search and Place Details passed on 2026-12-01. Use the provider id from the active response
  rather than assuming Search and Details ids are identical.

**Exit:** Flutter has stable URLs, payloads, error codes, and a reachable backend on the target
Android environment.

## 4. Flutter foundation and navigation — partially complete

Current state: the four-destination shell, shared theme, Discover search, Place Details, Identify,
local Favorites, local Compare, map/list discovery, and foreground location/distance exist.

- [x] Replace the scaffold with a theme and the Discover Search screen.
- [x] Add the four-destination navigation shell: Discover, Identify, Favorites, Compare.
  All four destinations are functional.
- [x] Add a reusable Place Details route opened from Discover and reused by Identify and Favorites.
- [x] Add a thin Search API client with base URL configuration, timeouts, error mapping, and models.
- [x] Add Search loading, empty, error/retry, validation, and attribution states.
- [x] Extract shared state widgets when a second screen needs them.
- Keep state management minimal; add a package only when justified and approved.

**Exit:** App launches, navigates, and can call `/health`/search against the local backend.

## 5. AI image input, upload, and results — implemented offline, on-device demo pending

- [x] Add camera/gallery support with preview, retake, and replace.
- [x] Explain external AI processing.
- [x] Upload to `POST /api/v1/identify` as multipart field `image`.
- [x] Render matched, possible-match, insufficient-evidence, and no-match outcomes.
- [x] Handle upload/AI/provider timeouts and retry.
- [x] Open candidate details.

**Exit:** End-to-end photo identification demo works on Android, including failure states.
Automated offline tests pass; a real Tagaytay photo on a device/emulator has not been run.

## 6. Discovery/search, map, and details — implemented

- [x] Name search field and submit flow. (Debounce is not needed for explicit submission.)
- [x] All + eight category chips, horizontally scrollable and responsive on narrow screens.
- [x] Category-only and category+name searches; changing category replaces stale requests, clearing
  text keeps the category, and All removes the category restriction.
- [x] List results with loading/empty/error states.
- [x] List/Map toggle preserving query/results, provider-coordinate markers, camera fit, marker
  selection, compact card, invalid-coordinate/missing-key/tile-error states, and map attribution.
- [x] Compact Details map centered on provider coordinates.
- [x] Reusable details screen with optional fields and attribution.
- [x] Local favorite/compare actions from results (list and candidate cards); Details actions.

## 6a. Foreground location and distance — implemented

- [x] Explicit Discover action; no launch-time permission request.
- [x] Foreground permission, permanent denial, disabled services, requesting, unavailable, and error
  states; retry and Android settings actions.
- [x] One-shot high-accuracy position with no streams, background permission, history, or persistence.
- [x] Shared WGS84 validation and tested haversine meters.
- [x] Meters below 1 km and kilometers at/above 1 km, consistently formatted.
- [x] Distances in Discover cards, Place Details, and Compare; honest fallback when unavailable.
- [ ] Verify permission prompts, GPS accuracy, and distance values on Android.

Search ordering, nearby/radius behavior, and turn-by-turn navigation remain deferred.

**Exit:** A user can find a place by name or category and open provider-backed details or its map
location. Automated map tests pass; live tiles/device positions await a public map key.

## 6b. Optional provider place image — implemented

- [x] Parse the documented `wiki_and_media.image` from the existing Place Details response; no extra
  image-provider request.
- [x] Expose at most one optional image with source/attribution fields; omit absent, malformed, or
  non-HTTPS image metadata without breaking Details.
- [x] Show the image near the top of Place Details with loading, missing, and failure states, plus
  visible source attribution.
- [x] Reuse the cached Compare Details image and show a placeholder when absent.
- [ ] Verify an actual Tagaytay provider image on a device. No image was present in the sampled
  Tagaytay Details responses; a global live response confirmed the provider field shape.

**Exit:** A normalized provider image renders with honest attribution and fallbacks, without a new
image dependency or source.

## 6c. Walking and driving routes — implemented

- [x] Verify current Geoapify Routing modes, waypoints, GeoJSON geometry, units, and errors.
- [x] Add `POST /api/v1/routes` with finite WGS84 validation, `walking`/`driving`, and destination-
  only Tagaytay enforcement; permit an origin outside the city.
- [x] Reuse the backend Geoapify credential and shared HTTP client; no credential in Flutter.
- [x] Normalize provider `MultiLineString` to one validated `LineString`, with actual distance and
  duration and attribution.
- [x] Add Flutter route action, profile choice, location permission recovery, loading/no-route/retry/
  clear states, stale-response protection, and duplicate-request prevention.
- [x] Draw the real polyline with origin/destination markers, fit route bounds, and keep map
  attribution and existing map behavior.
- [x] Keep straight-line distance visibly distinct from route distance/duration.
- [x] Add offline backend and Flutter tests, including log and response redaction.
- [ ] Verify the route on a physical Android device with real permission prompts and GPS.

**Exit:** A user can explicitly route from their current location to a Tagaytay place, with honest
provider values and recoverable failures. No navigation, tracking, history, or multi-stop behavior.

## 7. Local Favorites — implemented

- [x] Add/remove favorite from results and Identify candidates.
- [x] Favorites list screen with loading, empty, error/retry, and remove states.
- [x] Device persistence with `shared_preferences` and restart behavior.
- [x] Corrupt-store and invalid-record fallback.
- [x] No backend.

**Exit:** Favorites persist locally and can reopen details. Automated offline tests pass; on-device
restart verification remains outstanding.

## 8. Local Compare — implemented

- [x] Add/remove places from Discover, Identify, and Favorites, with a three-place maximum,
  duplicate prevention, and a visible selection count across tabs.
- [x] Empty, one-place, two-place, and three-place comparison states; the empty state links to
  Discover.
- [x] Shared Details cache, independent loading/error state, and per-place retry.
- [x] Side-by-side comparison of available summary and Details fields.
- [x] Each comparison column reuses the cached optional Details image and shows a placeholder when
  absent.
- [x] Missing-value handling and no invented place facts.
- [x] Local in-memory state only; no backend, persistence, or AI scoring.

**Exit:** User can compare selected places truthfully. Automated offline tests pass; on-device
verification remains outstanding, and selection intentionally resets on process restart.

## 9. Android integration testing and demo preparation — in progress

- Run all mandatory flows on emulator/device against the local backend.
- Test no-key, no-network, denied-location, permanently-denied, services-off, no-match, error, and
  restart cases.
- Verify map/list switching, marker positions, panning/zooming, Details map, map attribution, and the
  missing-map-key state on the device.
- Verify location opt-in, Android permission prompts, settings recovery, straight-line distances,
  and both walking/driving routes on the device.
- Verify attribution, secrets, and backend scope messages.
- Prepare demo script and fallback screenshots/fixtures for external-service failure.
- Record actual commands/results and remaining limitations honestly.

**Exit:** A rehearsed two-day demo runs without touching deferred features.

## Deferred backlog — do not implement for submission

- Nearby Discovery UI or further endpoint work (code already exists; leave stable).
- Turn-by-turn or voice navigation, route history, multiple destinations, offline routing,
  location-based search ordering.
- Geocoding, address search, manual-area search, radius filters.
- Interests, recommendations, curated content, sharing.
- Favorites/Compare backends, authentication, database, cloud sync.
- Pagination, caching, rate limiting, AI chat, fine-tuning.
