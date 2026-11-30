# Tuklas Lokal — FastAPI backend

The backend boundary for Tuklas Lokal. It exposes application-specific REST endpoints, validates
requests, enforces the Tagaytay City scope, calls Geoapify and the vision AI provider with private
credentials, and returns app-owned response schemas to the Flutter client.

Read [`AGENTS.md`](AGENTS.md) before changing anything here; scope and security rules live in
[`../AGENTS.md`](../AGENTS.md).

- Architecture and provider constraints: [`../docs/ARCHITECTURE.md`](../docs/ARCHITECTURE.md)
- Stack and decision status: [`../docs/TECH_STACK.md`](../docs/TECH_STACK.md)
- Local setup and verified versions: [`../docs/PROJECT_SETUP.md`](../docs/PROJECT_SETUP.md)
- Decisions: [`../docs/DECISIONS.md`](../docs/DECISIONS.md)

## Status

Foundation, Tagaytay scope enforcement, bounded place search, normalized place details, and nearby
discovery: a runnable FastAPI app (`api/src/api/main.py`), environment-based settings, logging,
`GET /health`, the shared error envelope, a checked-in OSM boundary with provenance,
`GET /api/v1/scope/check`, `GET /api/v1/places/search`,
`GET /api/v1/places/{provider_place_id}`, and `GET /api/v1/discover/nearby`. Search and nearby call
Geoapify Places with the boundary as an inline polygon filter; details calls Geoapify Place Details
by the `place_id` from search. Search and details re-check provider coordinates locally. Nearby also
enforces its radius, category membership, and nearest-first ordering locally. There is no Geocoding,
AI, database, or authentication yet — those arrive in vertical slices.

The health endpoint proves the API **process** is responding. It does not call Geoapify, the vision
AI provider, or any other external dependency, so a green health check does not mean provider
credentials or internet access are working. Place search does call Geoapify and therefore needs a
valid `GEOAPIFY_PLACES_API_KEY` and internet access. Place details spends one Place Details credit
per request and uses the same Geoapify project key unless `GEOAPIFY_PLACE_DETAILS_API_KEY` is set.
Nearby uses one Places request; Geoapify charges Places credits per result returned (1 credit for up
to 20 places), so the app’s `limit` also bounds provider cost.

## Layout

```
api/
├── pyproject.toml, uv.lock     # dependencies, pytest config
├── .env.example                # variable names/placeholders only
├── src/api/
│   ├── main.py                 # entry point: create_app(), lifespan, app
│   ├── core/config.py          # Settings from environment/.env
│   ├── core/logging.py         # stdlib logging setup
│   ├── core/errors.py          # AppError, error envelope, exception handlers
│   ├── routers/                # health.py, scope.py, places.py, discover.py
│   ├── schemas/                # health, scope, place, errors, boundary contracts
│   ├── services/               # scope (Tagaytay authority), categories, places (search + nearby),
│   │                           # place_details
│   ├── integrations/geoapify.py # async Places + Place Details client, DTOs, error translation
│   ├── utils/geo.py            # point-in-polygon (stdlib only)
│   └── content/                # boundary loader + geo/ GeoJSON with .SOURCE.md provenance
└── tests/                      # pytest, offline; fixtures/ synthetic provider payloads
```

## Commands

```bash
uv sync --locked                 # create/refresh .venv
uv run uvicorn api.main:app      # serve at http://127.0.0.1:8000
curl http://127.0.0.1:8000/health
uv run pytest                    # 218 offline tests: nearby, search, details, clients, categories, scope, health
curl 'http://127.0.0.1:8000/api/v1/scope/check?latitude=14.1175&longitude=120.9620'
curl 'http://127.0.0.1:8000/api/v1/discover/nearby?latitude=14.1175&longitude=120.9620&category=cafes&radius_m=3000&limit=20'
curl 'http://127.0.0.1:8000/api/v1/places/search?name=Picnic%20Grove&limit=10'
curl 'http://127.0.0.1:8000/api/v1/places/<provider_place_id from search>'
```

Interactive docs are at `http://127.0.0.1:8000/docs` while the server runs. The scope check makes no
provider calls. Place search, nearby, and details spend Geoapify credits and return normalized data
plus "© OpenStreetMap contributors" and "Powered by Geoapify" attribution. Nearby requires an
in-scope origin, accepts an optional category, a radius of 100–10,000 m (default 1,000), and a limit
of 1–50; it returns straight-line distance in metres, nearest first. Place details returns `404`
with `no_results` for an unknown identifier and `422` with `out_of_scope` for a place whose provider
coordinates fall outside Tagaytay.

## Configuration

- Copy `.env.example` to `.env` and fill values locally. `.env` is git-ignored.
- Settings live in `src/api/core/config.py`. `GEOAPIFY_PLACES_API_KEY` is required at startup; a
  missing key raises a clear startup error. `GEOAPIFY_PLACE_DETAILS_API_KEY` is optional and, when
  set, is used only for Place Details; otherwise details falls back to the Places key. Geocoding and
  AI keys remain optional until their slices.
- Private Geoapify and AI credentials belong only here, never in the Flutter app, Git, logs, or
  error responses.
- Map tiles are fetched by the client with a separate public key; there is no tile key or tile proxy
  in the backend.
