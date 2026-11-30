# Roadmap — Vertical Slices

Build in small, demonstrable increments. Each slice should have an observable result, acceptance criteria, tests where practical, and a brief learning checkpoint.

## Phase 0 — Project decisions and environment
- Confirm Flutter/Dart versions and Android development environment.
- Confirm backend Python version and package manager.
- **Select provider: Geoapify** (Places, Geocoding, Place Details, map tiles) and record its verified
  capabilities, credits, and attribution obligations.
- Fix geographic scope to **Tagaytay City** and record the enforcement rule.
- Align PRD, architecture, stack, MVP, decision log, and root/subproject `AGENTS.md`.
- Create repository, docs, and `.gitignore`; create basic app and backend skeleton only when ready.

**Exit:** App and backend run locally; no secrets committed; provider and scope decisions are
documented and internally consistent.

## Phase 1 — App shell (vertical slice)
- Flutter app starts.
- Theme/branding baseline.
- Main navigation.
- Placeholder feature destinations with minimal useful layout.
- Backend health endpoint and client connectivity.
- Backend settings module reconciled with `.env.example` (Geoapify key names, AI key, no tile key).

**Exit:** User can launch app, navigate, and see backend connectivity status.

## Phase 2 — Place search foundation
- ~~Geoapify provider client (async HTTP, timeouts, error translation).~~ Done 2026-11-30.
- ~~Typed, app-owned place-search contract.~~ Done.
- ~~Search by name/category, mapped from app categories to Geoapify category keys.~~ Done
  (`GET /api/v1/places/search`, D-017, D-018).
- ~~Verify and refine the mapping against Geoapify's published category enum.~~ Done 2026-11-30
  (D-018): added food courts, everyday/souvenir shopping, and OSM-tagged attractions; separated
  cultural attractions from social hangouts.
- Display results in a basic list. **Pending** (Flutter slice).
- ~~Backend error/empty handling, including provider failure and quota errors.~~ Done; client
  loading/error UI still Pending.

**Exit:** Backend search path is complete and offline-tested. The phase is not finished until the
app displays results with loading/empty/error states against the real backend.

## Phase 3 — Place details
- ~~Detail contract, provider retrieval, normalized response, and backend scope enforcement.~~ Done
  2026-11-30 (`GET /api/v1/places/{provider_place_id}`, D-019).
- Detail screen. **Pending** (Flutter slice).
- Attribution. Backend supplies it; display **Pending** (Flutter slice).
- Add to comparison action. **Pending** (Flutter slice).
- ~~Test unavailable fields and provider errors.~~ Done offline (provider, service, and API tests).

**Exit:** A user opens a search result and sees a valid provider-backed detail. Backend half is
complete; the phase finishes when Flutter renders the detail screen.

## Phase 3.5 — Tagaytay boundary enforcement (can precede or fold into Phase 2/4)
- ~~Obtain and check in a sourced Tagaytay boundary GeoJSON with provenance notes.~~ Done
  2026-11-29 (OSM relation 1491134, D-013).
- ~~Point-in-polygon utility plus unit tests with known in/out test points.~~ Done.
- ~~Backend rejects out-of-scope coordinates with an explicit error code.~~ Done
  (`services.scope.ensure_in_scope`, `out_of_scope`); result filtering lands with search.
- ~~Provider-side spatial filter added as an optimization.~~ Done 2026-11-30: search posts the
  boundary as an inline polygon filter (D-017); local point-in-polygon remains authoritative.

**Exit:** Partially met: `GET /api/v1/scope/check` reports in/out of area explicitly,
`GET /api/v1/places/search` rejects out-of-scope origins and filters every provider result, and
`GET /api/v1/discover/nearby` validates both origin and returned places (D-020). Identify does not
exist yet, so its exit criteria remain open.

## Phase 4 — Nearby Discover
- ~~Backend nearby search bounded to Tagaytay, with local radius enforcement and nearest-first
  distance ordering.~~ Done 2026-11-30 (`GET /api/v1/discover/nearby`, D-020).
- ~~Backend optional category filter reusing the verified app-category mapping.~~ Done.
- Foreground location permission. **Pending** (Flutter slice).
- Radius selection UI using the backend’s 100–10,000 m range, default 1,000 m. **Pending** (Flutter
  slice).
- Category browse UI. **Pending** (Flutter slice).
- Map/list view with a client-side public tile key and required attribution. **Pending**.
- Manual area fallback restricted to supported Tagaytay areas. **Pending**.

**Exit:** Backend half is complete: the endpoint validates origin and places, enforces radius,
category, distance, and ordering locally. The phase finishes when Flutter provides location/manual
origin, radius/category controls, and map/list presentation.

## Phase 5 — Local preferences
- Interest selection.
- Persist interests on device.
- Deterministic ranking/reordering using selected interests and supported fields.
- Favorites persistence.

**Exit:** Interests and favorites survive app restart and affect app experience.

## Phase 6 — Compare
- Add/remove compare candidates.
- Limit to 2–3.
- Side-by-side fields.
- Missing-data handling and truthful comparison highlights.

**Exit:** User can compare selected places and understand differences.

## Phase 7 — AI Scanner (vertical slice)
- Verify AI provider/model capabilities before wiring it in (D-015).
- Image picker/camera.
- Upload notice.
- Backend image upload endpoint.
- Vision-model clue extraction.
- Geoapify place search bounded to Tagaytay.
- Candidate ranking.
- Confidence/no-match policy.
- Candidate result UI.
- Tests with mocked AI/provider clients.

**Exit:** End-to-end photo identification demo works with failure/uncertainty paths.

## Phase 8 — Curated discovery (time permitting)
- Curated JSON schema and sample data independently sourced/created.
- Featured/Hidden Gems endpoint.
- UI section.
- Editorial labels and data source handling.

**Exit:** Curated items render and can link to valid place details where appropriate.

## Phase 9 — Stabilization and presentation
- Accessibility and UI polish.
- Error states.
- API quota and cost safeguards.
- Demo script and test checklist.
- Verify Android build.
- Document setup, environment, limitations, and known issues.

## Post-MVP backlog (not to implement unless approved)
- Additional cities (requires a new boundary, scope rules, and product decision).
- Ratings/reviews/photos if a provider that supplies them is ever adopted.
- Natural-language discovery query.
- Discovery Trails.
- Events.
- Community submissions/reviews/tips.
- Collections beyond basic local favorites.
- Visited/recent history.
- Offline features.
- Challenges/gamification.
- Additional platforms.
