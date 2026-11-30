# Decision Log

Use this file to record approved architectural/product decisions. Update entries when a decision changes and include date, context, choice, alternatives, and consequences.

## D-001 — No user accounts
**Status:** Accepted
**Context:** This is a class project, not a publicly hosted social product. Account-based personalization/sync is unnecessary.
**Decision:** No accounts, login, authentication, profiles, or cloud sync.
**Consequences:** Personal data is device-local; uninstall/clear-data can remove it; no cross-device sync.

## D-002 — Local backend; no public deployment
**Status:** Accepted
**Context:** Project is intended for classroom/demo use.
**Decision:** Run FastAPI locally during development/demo. Do not plan public hosting.
**Consequences:** App needs backend reachable on developer computer for backend-powered flows; external APIs still require internet.

## D-003 — No backend database in MVP
**Status:** Accepted
**Context:** Personal data is local and external place data is retrieved live. Curated content is small initially.
**Decision:** No PostgreSQL or backend SQLite in MVP. Use JSON for small app-owned curated content. Personal data stays on device.
**Consequences:** JSON is sufficient for simple curated content; revisit if editing, relationships, querying, or persistent backend-owned data becomes substantial.

## D-004 — AI scanner identifies clues, provider verifies place records
**Status:** Accepted
**Context:** Vision AI can infer signage/category but may hallucinate a location or business.
**Decision:** AI extracts clues; place-provider search supplies candidate listings; deterministic matcher ranks them; low confidence yields alternatives/no-match.
**Consequences:** Scanner requires both AI and place-provider integrations. It cannot guarantee identification.

## D-005 — Deterministic recommendations initially
**Status:** Accepted
**Context:** AI recommendations would add cost, opacity, and potential factual errors.
**Decision:** Initial nearby recommendations and compare highlights use deterministic logic over available provider/curated data and device-local interests.
**Consequences:** Easier testing and explanation. More sophisticated recommendation techniques may be considered later.

## D-006 — Vertical-slice and project-based learning
**Status:** Accepted
**Context:** Developer wants to learn concepts and build understanding, not receive opaque code dumps.
**Decision:** Implement one small end-to-end capability at a time; explain design and concepts; tests and verification are part of each slice.
**Consequences:** Slower than bulk generation but more understandable and maintainable.

## D-007 — Provider choices are provisional
**Status:** Superseded by D-011 (place/geocoding provider) and D-015 (AI provider still pending).
**Context:** Google Maps/Places and Gemini were recommended at project start, but current terms, pricing, quotas, and course constraints needed review.
**Decision (historical):** Keep Google Maps/Places and Gemini as likely candidates, but verify current APIs, billing, terms, field costs, and key restrictions before integration.
**Consequences:** The original intent — verify provider terms before integration and keep provider access behind a backend boundary — remains valid and carries into D-011.

## D-008 — Single root Git repository; Android-only platform folders
**Status:** Accepted
**Date:** 2026-11-23
**Context:** The project had no repository at its root, while `api/` contained an empty nested Git repository created by `uv init`. The Flutter scaffold also generated five platforms the product does not target.
**Decision:** Use one Git repository at the project root (`main`). Remove `api/.git` (it had no commits) and remove the iOS, Linux, macOS, web, and Windows platform folders from `app/`.
**Alternatives:** Keeping per-directory repositories (rejected: splits history and complicates project-wide ignores); keeping all Flutter platforms (rejected: noise in every diff, no current target).
**Consequences:** One history and one root `.gitignore`. Non-Android platforms can be regenerated with `flutter create --platforms=<name> .` if a later task approves them. Any future subproject must not run `git init`.

## D-009 — Verified backend toolchain: Python 3.12, uv, FastAPI
**Status:** Accepted (toolchain only; framework versions may be upgraded deliberately)
**Date:** 2026-11-23
**Context:** Phase 0 needed a reproducible local backend environment with no database, no Docker, and no provider credentials.
**Decision:** Use `uv` with `api/.python-version` = 3.12 and `api/uv.lock` for a locked environment; FastAPI 0.165.0 is installed. No ASGI app, routes, settings module, or test tooling were added in Phase 0.
**Alternatives:** pip + requirements.txt or virtualenv (rejected: slower, weaker locking); adding pytest/ruff immediately (deferred until the first backend test exists, to avoid unused dependencies).
**Consequences:** Backend setup is `uv sync --locked`. The Phase 1 slice adds the FastAPI entrypoint and health route, and will introduce `pytest` at that point.

## D-010 — App identity
**Status:** Accepted
**Date:** 2026-11-23
**Context:** The Flutter scaffold's placeholder identity (`name: app`, `com.example.app`, label "app") would later have to match a restricted Google Maps API key, making a late rename costly. (Historical reasoning: the project later moved from Google Maps to Geoapify, and Geoapify documents no Android package restriction — so the identity no longer protects a key, but it is still the app's real identity.)
**Decision:** Dart package `tuklas_lokal`; Android `applicationId` and `namespace` `ph.tuklaslokal.app`; display label "Tuklas Lokal".
**Alternatives:** Keeping `com.example.app` (rejected: not a real identity).
**Consequences:** The Kotlin `MainActivity` package and Dart test imports use the new identity. Changing it later requires updating the manifest, Gradle config, and Kotlin package path.

## D-011 — Geoapify is the place/geocoding provider
**Status:** Accepted
**Date:** 2026-11-29
**Context:** Google Maps/Places API access requires billing verification that the developer cannot complete. Geoapify provides Places, Geocoding, Place Details, and map tiles on a free plan without a credit card, based on OpenStreetMap data.
**Decision:** Use Geoapify for place search, forward geocoding/autocomplete, place details, and map tiles. All requests are made **from the FastAPI backend**, except map tile fetches, which happen in Flutter with a separate public client key.
**Alternatives:** Google Maps/Places (rejected: billing verification unavailable); Mapbox (viable but its free tier requires a card and its place data is also commercial-licensed, so no advantage here); self-hosted OSM/Nominatim (rejected: hosting burden and usage-policy limits for a class project).
**Consequences:** Provider data is OSM-derived, so **ratings, review counts, reviews, and photos are unavailable** and those MVP fields are dropped rather than faked. Attribution becomes a hard requirement (OpenStreetMap always, Geoapify on the Free plan, OpenMapTiles for non-`osm-carto` styles). Provider capabilities, credits, and limits must be re-verified before each integration slice. Google-specific rules in the docs are replaced by Geoapify equivalents.

## D-012 — Tagaytay City is the sole supported geographic area
**Status:** Accepted (boundary source accepted in D-013; search and nearby enforcement implemented 2026-11-30)
**Date:** 2026-11-29
**Context:** A nationwide directory is out of scope and impossible to verify at class-project scale. A single city makes coverage, data quality, and scope rules testable.
**Decision:** Every discovery, search, detail, and identify path is bounded to the supported Tagaytay City area. The **backend** validates the search origin and every returned place; provider-side spatial filtering is used as an optimization, not as the authority. Radius/bounding-box values are search aids and are never described as the city boundary.
**Alternatives:** Provider-only filtering (rejected: no control over our own API surface); radius-only scope (rejected: a circle is not a municipal boundary and silently includes other municipalities); no scope enforcement with UI warnings (rejected: turns the product into a nationwide search).
**Consequences:** A boundary artifact and a point-in-polygon check are required before nearby/search can ship. Out-of-scope input must produce an explicit error/hint, and tests must include out-of-scope fixtures.

## D-013 — Boundary data custody and format
**Status:** Accepted (2026-11-29: source chosen and artifact checked in; provider-side filter added to search under D-017)
**Date:** 2026-11-29
**Context:** D-012 requires a boundary, but no authoritative Tagaytay polygon had been obtained, and coordinates must not be invented.
**Decision:** Use the **OpenStreetMap administrative boundary of Tagaytay City**, OSM relation [1491134](https://www.openstreetmap.org/relation/1491134) (`boundary=administrative`, `admin_level=6`, `official_name=City of Tagaytay`, OSM object version 42). Retrieve it as GeoJSON through Nominatim and check it in at `api/src/api/content/geo/tagaytay_city_boundary.geojson` with source, OSM object id/version, retrieval date (2026-11-29), and licence **ODbL 1.0** recorded in the adjacent `tagaytay_city_boundary.SOURCE.md`. Keep full OSM fidelity (579 positions, no simplification). The backend parses it once through a cached loader, validates rings (closed, in-range, ≥4 positions) at startup, and enforces scope with a standard-library point-in-polygon check. Provider-side spatial filtering was deferred to the search slice and is now implemented as an inline polygon filter (D-017).
**Alternatives:** A PSA/government boundary export (no readily retrievable, provenance-bearing file was available; would need to be sourced and licence-checked later); a bounding box or radius (rejected: explicitly forbidden by PRD §7.1 and D-012 — neither is a municipal boundary); a hand-digitised polygon (rejected: invented coordinates).
**Why OSM:** openly licensed, machine-retrievable with stable object ids and versions, and the same underlying data Geoapify serves, so our check and provider results agree instead of disagreeing about the same places.
**Consequences:** Attribution "© OpenStreetMap contributors" is required wherever the boundary drives displayed information; the scope-check response therefore carries it. The OSM boundary is community-maintained and may lag or differ from the legal municipal boundary, so UI wording stays "within our supported Tagaytay area". Scope decisions are WGS84-only, with no geodesic buffer, projection, or antimeridian handling. Refreshing requires re-running the landmark validation recorded in `SOURCE.md`. Verified on 2026-11-29 against three Tagaytay landmarks (inside) and Alfonso/Talisay town centres (outside).

## D-014 — Secrets and the public map-tile key
**Status:** Accepted (renderer choice pending — see PRD open decisions)
**Date:** 2026-11-29
**Context:** A private key in a mobile app is extractable, so backend-mediated access is the only way to keep Geoapify and AI credentials private. Map tiles, however, must be fetched by the client.
**Decision:** Backend Geoapify and AI keys live only in `api/.env`, git-ignored, with `.env.example` holding empty placeholders. Flutter never contains them. Map tiles use a **separate** Geoapify key injected via `--dart-define`, documented as public. Never log keys or provider URLs containing `apiKey`.
**Alternatives:** Proxying tiles through FastAPI (rejected: bandwidth, latency, and pointless coupling); shipping one shared key for everything (rejected: one leak compromises the private backend integration).
**Consequences:** Geoapify documents only IP/referrer/origin restrictions — no Android package restriction — so the tile key is assumed extractable and its exposure is limited by the Free plan's daily quota and rotation, not by app identity.

## D-015 — AI provider remains unverified
**Status:** Pending
**Date:** 2026-11-29
**Context:** The scanner needs a vision model that returns structured clues. Gemini was the original candidate, and the provider replan (D-011) did not change the AI decision.
**Decision:** Keep AI calls backend-only behind a thin provider client with a validated Pydantic output schema. Do not commit to a model ID, pricing, or data-use terms until the scanner slice verifies them against official documentation.
**Consequences:** The scanner slice starts with provider/model verification and a mocked-client design so the rest of the pipeline can be built and tested before a real model is wired in.

## D-016 — Backend package lives in `api/src/api/`; entry point is `api.main:app`
**Status:** Accepted
**Date:** 2026-11-29
**Context:** The backend was transitional: `api/core/config.py` sat at the backend root while `api/src/api/__init__.py` still held the `uv init` placeholder, and `[project.scripts]` pointed at a `main` that did not exist. `api/AGENTS.md` required the first backend slice to settle one layout.
**Decision:** Use the `uv_build`/`src` layout the build backend already assumes: the importable package is `api/src/api/`, configuration moves to `api/src/api/core/config.py`, and the ASGI app is created in `api/src/api/main.py` (`uv run uvicorn api.main:app`). The placeholder console script was removed.
**Alternatives:** A flat `api/` package with `main.py` at the backend root (rejected: fights the `uv_build` default, mixes `pyproject.toml`/`.env` with importable modules). Keeping both layouts (explicitly forbidden by `api/AGENTS.md`).
**Consequences:** Imports are `api.*`; `uv run` and `pytest` work from `api/` without extra path setup. New backend modules (`routers/`, `schemas/`, `services/`, `integrations/`, `content/`) belong under `api/src/api/`. Phase 0 docs that described `api/core/config.py` are superseded.

## D-017 — Places search uses a POST inline-polygon filter
**Status:** Accepted
**Date:** 2026-11-30
**Context:** D-012 requires provider-side filtering as a credit/payload optimization, and D-013 left the request shape open until the search slice. Geoapify supports an inline GeoJSON `Polygon`/`MultiPolygon` only through `POST /v2/places`; the documented inline limits are 10,000 positions, 100 rings, and 102,400 bytes, comfortably above the checked-in boundary (579 positions, 1 ring).
**Decision:** Search calls `POST /v2/places` with the Tagaytay boundary as `filter: {type: "polygon", geometry: ...}`, mapped `categories`, an optional `name`, a bounded `limit`, and an optional proximity `bias`. No buffer is added. Every returned feature is still point-in-polygon tested locally; the provider filter is never authoritative. The call is not retried: it is a POST, and Geoapify's retry guidance covers idempotent GETs. HTTP client timeouts are connect 5 s / read 10 s, 429 maps to `quota_exceeded`, timeouts to `provider_timeout`, and other transport/non-200/malformed outcomes to `provider_error`.
**Alternatives:** A stored `geometry:<id>` filter (rejected: adds a provider-side artifact and setup step for no local benefit); `filter=place:<id>` or a radius/rectangle (rejected: not our boundary); GET with `filter=place:<id>` (rejected: depends on the provider's boundary, not ours).
**Consequences:** The backend now requires `GEOAPIFY_PLACES_API_KEY` at startup and fails loudly if it is missing; tests inject an obvious placeholder and a fake client. The boundary coordinates are sent to Geoapify as part of the request body, which is the same openly licensed OSM data the provider already serves.

## D-018 — Provisional eight-category app taxonomy
**Status:** Provisional
**Date:** 2026-11-30
**Context:** The MVP lists candidate categories, but the final product taxonomy is not settled. Raw Geoapify category keys must not become our API contract.
**Decision:** Expose `AppCategory` values `food`, `cafes`, `nature`, `scenic_spots`, `shopping`, `attractions`, `study_spots`, and `hangout`, mapped explicitly in `services/categories.py` to verified Geoapify category keys. A name-only search queries the union of mapped keys without exact duplicates. Reverse mapping returns the first matching app category, with specific categories declared before broad ones (`scenic_spots` before `nature`). Explicitly requested categories override reverse mapping in results.
**Refinement (2026-11-30):** All 17 original keys were valid against Geoapify's published 833-key `PlaceCategory` enum, but relevance gaps remained. `food` gained `catering.food_court`; `shopping` gained `commercial.supermarket`, `commercial.department_store`, and `commercial.gift_and_souvenir`; `attractions` gained `entertainment.museum`, `entertainment.zoo`, `entertainment.theme_park`, `entertainment.water_park`, and `entertainment.culture`; `hangout` replaced `entertainment.culture` with `entertainment.cinema`, `entertainment.amusement_arcade`, and `entertainment.bowling_alley`. `nature` remains the broad `natural` parent plus `leisure.park` for recall; `scenic_spots` stays narrow to viewpoints/peaks/volcanoes; `study_spots` stays narrow to libraries and coffee shops. All new keys were checked against the official OpenAPI enum on 2026-11-30.
**Alternatives:** Accept arbitrary provider category keys (rejected: leaks provider vocabulary and broadens the contract); provider-side category discovery (rejected: unnecessary provider calls and unstable output); a single catch-all category (rejected: not useful for browse); adding the `commercial` parent to shopping (rejected: pulls in vehicle, gas, hardware, and other unrelated shops).
**Consequences:** Mapping changes are local and tested. Category searches use Geoapify's OR semantics across the mapped keys, then local Tagaytay filtering; a category search is not a guarantee that every result matches the user's mental model, because OSM tagging and coverage vary. The mapping remains best-effort display metadata: a place can have no mapped app category, and category coverage depends on OSM tagging. Revise this entry when the final taxonomy is approved.

## D-019 — Place Details by provider id, normalized and scope-checked locally
**Status:** Accepted
**Date:** 2026-11-30
**Context:** Search results carry an opaque Geoapify `place_id`; Phase 3 needs one place's details without exposing provider payloads or trusting provider data as proof of location. Geoapify documents `GET /v2/place-details` with `id`, `lat`+`lon`, or `osm_id`+`osm_type`; its `details` feature returns name, address, categories, `lat`/`lon`, and optional website/opening hours/description. It documents `400` for an invalid identifier and no `404`.
**Decision:** Expose `GET /api/v1/places/{provider_place_id}` with the id taken from search. Call `GET /v2/place-details` with `id`, omit `features` (documented default `details`), and read coordinates from `properties.lat`/`lon`, not geometry. Return an app-owned `PlaceDetail` plus area and attribution; do not expose raw category keys, datasource blocks, ratings, price level, or unenumerated contact/facility sub-fields. Map provider `400`/`404` and an empty `features` list to `no_results` (404); malformed success payloads to `provider_error` (502); 429 to `quota_exceeded` (429); timeouts to `provider_timeout` (504). Enforce Tagaytay with the same local point-in-polygon check used by search. Use `GEOAPIFY_PLACE_DETAILS_API_KEY` when set, otherwise the Places key.
**Alternatives:** Trust provider filtering (rejected: the endpoint has no spatial filter and an id is not proof of location); proxy raw Geoapify JSON (rejected: makes provider vocabulary our contract); require a separate details key (rejected: Geoapify keys are project-wide, so separate keys serve restrictions/rotation rather than capability); expose contact/facilities by guessing inner key names (rejected: not verified).
**Consequences:** The backend has a second Geoapify read path and one more credit-consuming endpoint (1 credit for `details`). The client must handle `no_results`, `invalid_request`, `out_of_scope`, `quota_exceeded`, `provider_timeout`, and `provider_error`. Distance is absent because details has no origin. Opening hours are provider text, not parsed into open/closed state, and may be missing. The key stays in the query string for consistency with search; Geoapify also documents an `x-api-key` header for server-to-server calls, which remains a future hardening step because query strings can appear in logs. A live provider call remains unverified; offline tests use tracked fixtures and `httpx.MockTransport`.

## D-020 — Nearby discovery computes radius and distance locally
**Status:** Accepted
**Date:** 2026-11-30
**Context:** Phase 4 needs a nearby capability with a selectable radius. Geoapify documents `filter=circle:lon,lat,radiusMeters` (results inside the circle, radius in metres) and `bias=proximity:lon,lat` (orders results by distance and adds `properties.distance` in metres). Its POST body can contain one structured filter and one structured bias. Search already uses the Tagaytay inline polygon as its structured filter. Provider ordering and distances are useful ranking hints, but they are not our contract, and a circle is not the municipal boundary.
**Decision:** Add `GET /api/v1/discover/nearby`. The origin is required and must be inside Tagaytay before any provider call. `category` is optional; without it, all eight app categories are queried through the existing union of verified keys. `radius_m` is an integer from 100 to 10,000 metres, default 1,000; `limit` is 1–50, default 20. Reuse the existing `POST /v2/places` path with the Tagaytay polygon filter, `bias=proximity`, no `name`, and the app `limit`. Do not add a provider circle filter in this slice: with one structured filter available, the city polygon is the more valuable constraint, and the radius is enforced locally. Locally reject candidates with invalid coordinates, places outside Tagaytay, category mismatches, and distances greater than the radius plus a 0.5 m tolerance. Compute haversine straight-line distance in metres from the exact origin, sort ascending with provider id as the deterministic tie-break, then apply the limit.
**Alternatives:** A provider circle filter instead of the polygon (rejected: it cannot replace local scope/radius, and near the city edge it spends candidate slots outside Tagaytay); trusting provider distance or order (rejected: not our contract); using a radius or bounding box as the city boundary (rejected: D-012); adding a geodesic dependency (rejected: haversine is sufficient at city scale and needs only the standard library); requiring a category (rejected: “what is nearby?” is a core MVP flow without a filter); pagination (deferred; not needed for this slice).
**Consequences:** Nearby results are straight-line distances, not walking or driving distances. Provider-side filtering is a candidate optimization only; local checks can return fewer than `limit` if provider data disagrees with our boundary or category tags. The radius is a search aid, never the city boundary. The 10 km maximum is an app product limit, not a documented Geoapify circle maximum; the provider documents only a radius greater than zero. Places credits are charged per results returned (1 credit for up to 20 places), so the provider limit is intentionally not inflated beyond the app limit.
