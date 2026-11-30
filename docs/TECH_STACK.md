# Technology Stack and Decision Status

This document records chosen and proposed tools, and why. Treat status as tentative until the
project validates API terms, availability, and implementation constraints. Each `Pending` item must
be settled in the slice that needs it, with the outcome recorded in [`DECISIONS.md`](DECISIONS.md).

**Provider decision:** **Geoapify** replaces Google Maps/Places as the place and geocoding provider
(Google billing verification is unavailable to the developer). Geoapify's place data is
OpenStreetMap-based, so provider capabilities differ from Google's — see the comparison notes below.

| Area | Technology | Status / rationale |
|---|---|---|
| Geographic scope | Tagaytay City, Philippines | **Accepted.** Enforced by the backend, not just the provider query |
| Mobile | Flutter + Dart | Accepted; cross-platform framework, Android-first |
| Backend | FastAPI + Python 3.12 (`uv`) | Accepted and installed; typed API and integration boundary |
| Backend database | None in MVP | Deliberately excluded; no persistence requirement |
| Curated backend data | JSON | Small app-owned data, version-controlled |
| Boundary data | Checked-in GeoJSON polygon + provenance note | **Accepted** (D-013): OSM relation 1491134, ODbL 1.0; no hand-written coordinates |
| Places / Geocoding / Place Details | **Geoapify API** | Accepted; OpenStreetMap-based POIs, forward geocoding, details |
| Maps (rendering) | Geoapify raster map tiles (or `style.json` vector) | **Pending renderer package.** Client-side public key required |
| AI vision | Gemini API (candidate) | **Pending.** Provider/model, structured-output support, pricing, data-use terms unverified |
| HTTP client (Flutter) | Not yet chosen (`package:http` or `dio`) | Pending; decide in the first API-client slice |
| HTTP client (backend) | `httpx` (async) | **Accepted** as a direct dependency; used by the Geoapify Places client with explicit timeouts |
| Location | Geolocator | Candidate for foreground device location |
| Flutter state | Plain `StatefulWidget`/`ChangeNotifier` first; Riverpod only if shared state demands it | Pending; avoid a framework before the need exists |
| Navigation | GoRouter (candidate) | Pending; decide with the app-shell slice |
| Local storage | `shared_preferences` initially; SQLite/Drift only if complexity warrants | Keep MVP light |
| Image picking | Image Picker or camera package | Pending; choose from camera/gallery MVP behaviour |
| Backend validation | Pydantic v2 + pydantic-settings | Accepted; contracts, config, AI output validation |
| Backend test tooling | pytest (+ `TestClient`, `httpx.MockTransport`) | **Accepted**; suite is offline and credential-free |
| Tests | Flutter test; pytest | Standard testing tools |
| Containerization | None initially | Docker not needed for a local academic demo |

## Geoapify considerations

Verified against official Geoapify documentation on **2026-11-29** and re-verified for Place
Details and nearby discovery on **2026-11-30**. Re-verify before each integration slice; provider
docs, pricing, and limits change.

### APIs used
- **Places API** — `GET /v2/places` (and `POST /v2/places` for an inline polygon filter, used by
  place search and nearby). `categories` is required, accepts 1–100 hierarchical keys, and
  matches any of them (OR); a parent key includes its children. At least one spatial control
  (`filter` or `bias`) is required. `filter` supports
  `circle:lon,lat,radiusMeters` (radius in metres), `rect:lon1,lat1,lon2,lat2`, `place:<placeId>`,
  `geometry:<id>`, `countrycode:<codes>`, and inline polygons via POST. `bias=proximity` orders by
  distance and adds `properties.distance` in metres; other biases prioritise without excluding.
  `limit` ≤ 500; credits are charged per results returned (1 credit for up to 20). Nearby keeps the
  inline polygon and applies its radius locally because a POST body accepts one structured filter.
- **Geocoding API** — `GET /v1/geocode/search` (free-text or structured), and
  `GET /v1/geocode/autocomplete` for partial text. Both accept `filter`/`bias` and `countrycodes`.
- **Place Details API** — `GET /v2/place-details`; one lookup method: `id` (3–2048 chars,
  recommended), `lat`+`lon`, or `osm_id`+`osm_type`; `features` defaults to `details`. The response
  is a GeoJSON `FeatureCollection`; `properties` include `place_id`, name, address, categories,
  `lat`/`lon`, and optional `website`, `opening_hours`, `description`. Implemented backend-side by
  provider id (D-019).
- **Map tiles** — raster `/v1/tile/{style}/{z}/{x}/{y}@2x.png`; `style.json` for vector clients.

### Capability gaps versus the original Google assumption
- No documented **ratings**, **rating counts**, **review text**, or **place photos** in Places or
  Place Details. These product fields are therefore out of MVP scope.
- Category keys are OSM-derived and hierarchical (833 keys verified 2026-11-30), so our eight app
  categories use an explicit mapping layer (`services/categories.py`). Broad parents are chosen for
  recall and leaves for precision; the mapping is not a guarantee of exact place type.
- Opening hours, contact details, and facilities exist only where OSM has them — often missing.
- Coverage/accuracy in Tagaytay depends on OpenStreetMap volunteers, so empty results mean "not in
  the data", not "does not exist".

### Usage, cost, and access
- Free plan: **3,000 credits/day**, up to **5 requests/second**; requests over the limit may be
  refused with HTTP 429. Exceeding usage repeatedly can lead to plan enforcement.
- Places: ~1 credit per 20 places returned (so keep `limit` small). Place Details: 1 credit for
  `details` plus 1 per extra feature. Geocoding: 1 credit per request.
- Placing API requests among multiple accounts/projects to stay inside a cheaper plan is prohibited
  by Geoapify's terms.
- A credit card is not required to start on the Free plan.

### Attribution (required, not optional)
- **© OpenStreetMap contributors** (ODbL) — always, for any OSM-derived place or map data.
- **Powered by Geoapify** — required on the Free plan.
- **© OpenMapTiles** — for map styles built on the OpenMapTiles schema (i.e. not `osm-carto`).
- `style.json`-initialized maps add attribution automatically; if hidden or replaced, we must render
  it ourselves. Place responses include a `datasource` block with attribution text to surface.

### Caching and retention
- Geoapify's Places documentation currently advertises "cache/store results with no limits", unlike
  Google Places' storage restrictions. **Re-verify before designing any caching feature**, and keep
  ODbL attribution/share-alike obligations for derived data in mind.
- The MVP does not cache provider place data on the backend; in-session reuse only.

### Key security
- Backend keys: keep in `api/.env` (git-ignored), restrict to server IP addresses where possible.
- Client map key: separate key, public by nature, supplied via `--dart-define`.
- Geoapify documents **IP address, HTTP referrer, and allowed origin** restrictions. There is no
  documented Android app-package restriction, so a mobile tile key cannot be bound to the app and
  must be treated as extractable. Do not describe it as secure.
- Keys are not API-scoped: any project key works with any Geoapify API. Separate keys exist for
  restriction and rotation, not capability.

## Gemini (AI provider candidate — Pending)
- Verify the current stable model ID, image input support, structured output support, quotas,
  pricing, and data-use terms at implementation time. None of that is established by this document.
- Keep AI calls in the backend; validate output against a Pydantic schema; treat model output as
  untrusted.
- Vision model extracts clues; it never determines a verified address or coordinates.
- Do not send provider (OSM/Geoapify) place records to the model to generate derivative content
  unless current terms allow it and `DECISIONS.md` is updated.

## Avoid in MVP
- Firebase, Supabase, PostgreSQL, backend SQLite, ORM, Redis, Docker.
- Authentication frameworks.
- A second HTTP client or a second test framework.
- Complex event buses or microservices.
- Generic repository abstractions that do not solve an actual problem.
- Google Maps/Places SDKs — no longer the provider.
