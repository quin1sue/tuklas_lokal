# AGENTS.md — FastAPI backend

Read the root [`../AGENTS.md`](../AGENTS.md) first. This file adds backend-specific rules.
If the two conflict, the root file's scope and security rules win.

## Stack
- Python 3.12 (pinned in `.python-version`), managed with `uv` and `uv.lock`.
- FastAPI + Pydantic v2; `pydantic-settings` for configuration.
- `httpx` (async) for outbound HTTP. Do not add `requests`; do not add a second HTTP client.
- No database, no ORM, no migrations, no Docker in the MVP.
- `pytest` (+ `httpx`/`ASGITransport` or `TestClient`) when the first test is written; add it then,
  not before.

Add a dependency only when the current slice needs it, and explain why.

## Architectural boundaries
Request path: **router → schema → service → integration**, with `core/` for configuration and
cross-cutting concerns, and `content/` for checked-in JSON/GeoJSON.

| Layer | Owns | Must not |
|---|---|---|
| `routers/` | HTTP method, path, status codes, dependency wiring, error → response mapping | Build provider URLs, parse GeoJSON, contain business rules |
| `schemas/` | Pydantic request/response models, validation, field docs | Perform I/O |
| `services/` | Orchestration, scope enforcement, normalization, ranking, confidence policy | Know auth headers or provider URL formats |
| `integrations/` | Geoapify and AI clients, HTTP calls, timeouts, provider DTO parsing | Decide product policy (e.g. whether a place is in scope) |
| `core/` | Settings, logging, shared error types | Import routers |
| `content/` | Curated JSON, boundary GeoJSON + provenance notes | Contain secrets |

> Layout is settled (D-016): the package is `api/src/api/` with the ASGI app in
> `src/api/main.py` (`api.main:app`), settings in `src/api/core/config.py`, `routers/`,
> `schemas/`, and `tests/` at the backend root. Do not create a second layout and do not add a
> `main.py` at `api/`. `services/`, `integrations/`, and `content/` are added only when a slice
> needs them.

## FastAPI responsibilities
Expose application-specific endpoints; validate and bound input; enforce the Tagaytay area; call
Geoapify and the AI provider; normalize provider data into app-owned schemas; translate failures;
return structured responses. Keep handlers thin and testable.

## Configuration and secrets
- All configuration through `pydantic-settings`; read from environment and local `.env`.
- Required settings fail loudly at startup. Never provide a default that looks like a real key.
- Expected backend variables (names may be adjusted in the configuration slice, but must stay
  consistent across `.env.example`, settings, and docs):
  - `APP_ENV`, `LOG_LEVEL`, `API_HOST`, `API_PORT`
  - `GEOAPIFY_PLACES_API_KEY`, `GEOAPIFY_GEOCODING_API_KEY`, `GEOAPIFY_PLACE_DETAILS_API_KEY`
  - `AI_API_KEY` (vision provider; provider/model still `Pending`)
- `.env` is git-ignored; `.env.example` holds empty placeholders and no realistic sample values.
- Never log settings, keys, or full outbound URLs (Geoapify takes the key as a query parameter).
- Do not add a backend `map_tiles_key`: map tiles are fetched by Flutter with a public client key.
  No tile proxy belongs in the backend.
- `GEOAPIFY_PLACES_API_KEY` is required at startup; the lifespan fails loudly when it is missing.
  `GEOAPIFY_PLACE_DETAILS_API_KEY` is optional: when set it is used for Place Details, otherwise
  details falls back to the Places key (a Geoapify project key works across its APIs). Geocoding and
  AI keys remain optional until their integration slices make them required.

## Geoapify integration
Verified against official docs on 2026-11-29; category keys and nearby filtering re-verified
2026-11-30. Re-check before relying on details.
- Places: `GET /v2/places` (or `POST` for an inline polygon filter). `categories` is required and at
  least one spatial control (`filter` or `bias`) is required.
  - `filter` forms: `circle:lon,lat,radiusMeters` (results inside the circle; radius in metres),
    `rect:lon1,lat1,lon2,lat2`, `place:<id>`, `geometry:<32-hex id>`, `countrycode:<codes>`,
    inline `Polygon` via POST. The Places reference/OpenAPI documents no circle-radius maximum;
    its schema requires only a radius greater than zero.
  - `bias=proximity:lon,lat` orders by distance and adds `properties.distance` in metres; circle
    and rectangle biases prioritise without excluding. Bias never enforces a maximum distance.
  - `limit` ≤ 500 (default 20), `offset` paging, `name` for place-name matching.
  - A POST body accepts one structured filter and one structured bias. Nearby therefore keeps the
    Tagaytay polygon filter and enforces its radius locally instead of adding a circle filter.
- Place Details: `GET /v2/place-details`; one lookup method only — `id`, `lat`+`lon`, or
  `osm_id`+`osm_type`. `features` defaults to `details`; extra features cost extra credits.
  - Used by the app with `id` (the search result's `place_id`, documented 3–2048 characters) and no
    `features` parameter. The response is a `FeatureCollection`; read coordinates from
    `properties.lat`/`lon`, **not** geometry, which can be a Polygon or other type.
  - Documented useful fields we expose: name, address, categories, coordinates, website,
    `opening_hours`, description. `contact`/`facilities` are groups whose inner keys are not
    enumerated, so their sub-fields are not part of our contract. No ratings, review counts, price
    level, or photos.
  - Geoapify documents `400` (not `404`) for an invalid identifier; treat `400`, `404`, and an empty
    `features` list as "place unavailable" (`no_results`), not as `provider_error`.
- Geocoding: `GET /v1/geocode/search` (free `text` XOR structured fields), `type=city` etc.;
  `GET /v1/geocode/autocomplete` for partial text.
- Coordinate order: Geoapify spatial params are **lon,lat**; GeoJSON coordinates are `[lon, lat]`.
  Convert once, in one place, and test it.
- Category mapping lives in `services/categories.py`; every key must be in Geoapify's published
  `PlaceCategory` enum (833 keys on 2026-11-30). Parents match their children, so choose a broad
  parent for recall (`natural`, `catering.cafe`) or a leaf for precision
  (`natural.mountain.peak`, `catering.cafe.coffee_shop`) deliberately. Category requests send the
  mapped keys as a union (OR); the explicitly requested app category wins in normalized results,
  otherwise declaration order decides the display category.
- Normalize into app schemas; preserve `place_id` as the opaque `provider_place_id`, plus the
  `datasource` attribution fields needed for display.
- No ratings, review counts, reviews, or photos are documented for Places/Place Details. Do not
  fabricate them or add fields the provider cannot fill.

## Tagaytay geographic enforcement
- The backend is the authority. Validate the search or nearby origin, then point-in-polygon test
  every returned place, before responding. Place Details has no provider-side filter: a `place_id`
  is not proof of location, so its `properties.lat`/`lon` must pass the same check.
- Nearby enforces its radius locally after the provider query. A place inside the radius but outside
  the city must still be rejected; a radius is never a substitute for the boundary.
- The boundary is `src/api/content/geo/tagaytay_city_boundary.geojson` (OSM relation 1491134,
  ODbL 1.0, D-013) with source, retrieval date, licence, and validation notes in the adjacent
  `tagaytay_city_boundary.SOURCE.md`. **Never hand-write or guess coordinates**, and do not replace
  the geometry without re-running the landmark validation in that file.
- If the file is missing or malformed, the application must fail at startup — do not substitute an
  approximate circle, bounding box, or partial polygon.
- Never present a radius or bounding box as the city boundary in code comments, docs, or API text.
- Out-of-scope input returns an explicit `out_of_scope` error/hint (`services/scope.py`), not a
  silent empty list.
- Keep the polygon available to services through `content/loader.py` (cached, validated once); do
  not read files in route handlers and do not re-read per request.

## API design
- Versioned paths (`/api/v1/...`) and RESTful naming; `GET` for reads, `POST` only where a body is
  needed (identify, inline-polygon search). A dynamic place route is declared **after** the literal
  `/search` route so FastAPI does not treat `search` as a provider id, and provider ids are bounded
  and restricted to URL-safe characters.
- App-owned request/response schemas. Raw Geoapify payloads are never the public contract.
- One error envelope with `code` (stable string), `message` (user-safe), optional `details`.
- Validate ranges: latitude/longitude bounds, nearby `radius_m` 100–10,000, `limit` cap (≤50 for
  app endpoints), allowed category list, image size/type. Nearby returns straight-line metres and
  sorts nearest first with a deterministic tie-break.
- Return attribution data so the client can satisfy OSM/Geoapify credit requirements.
- Document each endpoint with `response_model`, examples, and its error codes.

## Error handling, timeouts, limits
- `httpx.AsyncClient` with explicit connect/read timeouts; retry only idempotent GETs, bounded, with
  jitter. No retries on 4xx other than 429 policy.
- Translate provider failures into the app error taxonomy (see `../docs/ARCHITECTURE.md`). Never
  leak provider messages, keys, or stack traces to the client. An unknown/invalid provider place id
  is `no_results` (404); an identifier that fails our local format check is `invalid_request` (422)
  and must not reach the provider.
- Treat unexpected/malformed provider JSON as `provider_error`; log field-level detail server-side
  without secrets.
- Apply a simple in-process rate limiter for the demo and keep the server bound to loopback/LAN.
- Watch credit use: small `limit`, no speculative calls, no loops over categories.

## Logging
Structured, key=value or JSON. Log request id, route, latency, outcome code, provider status class.
Never log keys, full provider URLs, image bytes, or precise coordinates at default levels.

## Testing
- `pytest`; pure functions (scope, ranking, normalization, category mapping) get unit tests.
- Provider clients are injected and replaced with fakes/fixtures; no live API calls in the default
  suite.
- Cover success, no-results, out-of-scope origin, provider timeout, 429/quota, and malformed
  payload. Assert error codes, not provider text. Nearby additionally covers radius boundaries,
  distance ordering, invalid coordinates, category mismatch, and a place outside Tagaytay but
  inside the radius.
- Run `uv run pytest` and `uv run ruff check .` (once ruff is added) for the touched slice.

## Code style
- Type hints everywhere; `async def` for I/O; no blocking calls in async paths.
- Small modules with one responsibility; explicit dataclasses/Pydantic models over dicts.
- Module-level constants for provider limits and category mappings.
- No bare `except:`; catch specific exceptions; no silent swallowing.
- Prefer standard library and existing dependencies over new packages.

## Change discipline
- Never edit `uv.lock` by hand; use `uv add` / `uv lock`.
- Do not commit generated environments (`.venv`) or secrets.
- Keep `.env.example`, settings, `docs/PROJECT_SETUP.md`, and `docs/TECH_STACK.md` in sync when
  configuration changes.
- Record architecture-level changes in `../docs/DECISIONS.md`.

## Workflow and mentoring
Follow the root vertical-slice workflow. Before coding: state the slice, the endpoints/contracts it
needs, the boundary behaviour, and the error cases. After coding: report files changed, commands
run with real output, known limitations, and the next slice. Explain the reasoning behind provider
query construction, scope checks, and normalization — the developer must be able to defend them.
