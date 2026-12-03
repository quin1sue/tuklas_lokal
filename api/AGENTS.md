# AGENTS.md — FastAPI Backend

Read the root [`../AGENTS.md`](../AGENTS.md) first. Scope and security rules there win.

## Submission scope (frozen 2026-12-01)

Active backend work:
1. Existing foundation and health.
2. Existing Geoapify Search and Place Details.
3. Existing app-category mapping and Tagaytay scope enforcement.
4. **AI identification endpoint and workflow — implemented and offline-verified.**
5. Validation, provider errors, and offline tests for the above.
6. Only the networking configuration actually needed for Flutter to reach the local backend.

Do **not** add:
- Favorites or Compare APIs.
- Nearby Discovery work or endpoint expansion. `GET /api/v1/discover/nearby` exists and is
  **implemented but deferred**; preserve it as-is unless a test requires a compatibility fix.
- Geocoding, autocomplete, address search, maps, or radius filters.
- Authentication, accounts, database, ORM, migrations, cloud persistence, caching, pagination, or
  rate-limiting infrastructure.
- Reviews, ratings, price levels, photos, recommendations, curated content, AI chat, agents, or
  fine-tuning.
- New dependencies or architecture refactors without a current need and approval.

Implement minimally and purposefully. Do not claim unfinished work is complete.

## Stack and layout

- Python 3.12, `uv`, FastAPI + Pydantic v2, `pydantic-settings`, async `httpx`, pytest.
- No database, Docker, auth, or second HTTP/test client.
- Package: `api/src/api/`, entry point `api.main:app`.
- Layers: `routers/ → schemas/ → services/ → integrations/`; `core/`, `content/`, `utils/`.
- Routes stay thin. Services own business rules. Integrations own provider URLs/auth/parsing and do
  not decide scope. A missing/malformed boundary stops startup.

## Configuration and secrets

- Settings in `src/api/core/config.py`; env names must match `api/.env.example`.
- `GEOAPIFY_PLACES_API_KEY` is required at startup.
- `GEOAPIFY_PLACE_DETAILS_API_KEY` is optional and falls back to Places.
- `GEOAPIFY_GEOCODING_API_KEY` is unused/deferred.
- `AI_API_KEY` is optional until Identify exists; exact Gemini model/API is **Pending** (D-015).
- Never log settings, keys, full provider URLs containing keys, image bytes, or precise coordinates.
- No map-tile key or tile proxy belongs here.

## Geoapify rules

Verified 2026-11-29/30; re-check official docs before relying on details.

- Places search uses `POST /v2/places` with mapped hierarchical categories, an inline Tagaytay
  polygon filter, optional `name`/`bias`, and a bounded `limit`.
- Place Details uses `GET /v2/place-details` by `id`, omitting `features` so default `details`
  applies. Read coordinates from `properties.lat`/`lon`, not geometry.
- Provider `400`/`404`/empty features for Details mean unavailable (`no_results` 404), not
  `provider_error`.
- Use the shared async client, explicit timeouts, no blind retries. Map 429 to `quota_exceeded`,
  timeout to `provider_timeout`, other failures/malformed payloads to `provider_error`.
- Do not expose raw category keys, provider payloads, ratings, price levels, unsupported contact
  fields, or photos.
- Attribution: "© OpenStreetMap contributors" and "Powered by Geoapify" on the Free plan.

Nearby-specific Geoapify behavior (circle/proximity/radius) is historical and deferred. Do not use it
to justify new submission work.

## Tagaytay enforcement

- Backend is authoritative. Validate search origins; point-in-polygon test every returned place.
- Details has no spatial filter: a provider id is not proof of location; check its coordinates.
- AI must reuse this same boundary; never trust AI coordinates.
- Out-of-scope input returns explicit `out_of_scope`, not an empty nationwide result.
- Never replace the boundary with a radius, box, or guessed polygon. Do not hand-write coordinates.
- Boundary: `src/api/content/geo/tagaytay_city_boundary.geojson` (OSM 1491134, ODbL) with provenance;
  loaded/validated once at startup.

## API design and errors

- Versioned `/api/v1/...`; app-owned request/response schemas.
- One envelope: `{"error":{"code","message","details"}}`.
- Existing codes: `invalid_request`, `out_of_scope`, `no_results`, `provider_error`,
  `provider_timeout`, `quota_exceeded`, `ai_error`, `invalid_image`, `rate_limited`,
  `internal_error`.
- Validate ranges; cap search `limit` at 50; keep Identify image type/byte/pixel limits and decode checks enforced.
- Return attribution in place responses.
- Native Android does not need CORS. Add CORS only if a browser/Flutter-web client actually calls the
  backend.

## AI Identify — implemented, live verification pending

The contract is in `../docs/AI_SCANNER.md`. Preserve the offline-tested behavior while fixing or
integrating it; do not redesign completed Search/Details code.

- Gemini model/API/structured-output facts are verified in D-015; keep the model configurable.
- Keep Gemini backend-only behind a thin injectable client; validate clues with Pydantic.
- Gemini returns clues only. Never use AI-generated addresses, coordinates, hours, or place facts.
- Return `insufficient_evidence` without a provider call when no usable clue exists.
- Reuse the existing Search service/client and Tagaytay boundary; keep provider calls at two or fewer.
- Rank deterministically; no confidence percentages. Use `matched`, `possible_matches`,
  `insufficient_evidence`, or `no_matches`.
- Test with mocked Gemini and Geoapify clients; no live calls in the default suite.
- Do not remove image decoding or size limits to simplify an integration.

## Testing

- `uv run pytest` for every touched backend slice. Suite must remain offline and credential-free.
- Cover success, no-results, out-of-scope, timeout, 429, malformed payload, and AI invalid output.
- Assert app error codes, not provider text.
- Preserve existing search/details/scope behavior and tests. Nearby tests may remain; do not expand
  nearby behavior.
- No linter/type checker is currently configured. Do not claim one passed.

## Change discipline

- Never edit `uv.lock` by hand; use `uv add`/`uv lock` only with approval.
- Keep `.env.example`, settings, setup, stack, README, and AGENTS in sync.
- Record architecture-level changes in `../docs/DECISIONS.md`.
- Report files changed, commands with real results, limitations, and next slice. Stop after the
  approved slice.
