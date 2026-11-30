# Tuklas Lokal

**Discover local places. Find your next experience.**

Tuklas Lokal is an Android-first, AI-assisted local discovery mobile app for **Tagaytay City,
Philippines**: identifying places from photos, discovering nearby places by interest, and comparing
destinations. It is a class project and is not intended for public hosting. Scope is deliberately
limited to one city, and the FastAPI backend enforces that boundary.

## Core experiences
- **Identify:** Scan/upload an image and find plausible real-world place matches.
- **Discover:** Explore nearby places, categories, interests, and curated recommendations.
- **Decide:** Compare selected places using factual attributes.

## Intended MVP
See [`docs/MVP.md`](docs/MVP.md) and [`docs/PRD.md`](docs/PRD.md).

## Architecture
```
Flutter (Android) → FastAPI backend → Geoapify (Places, Geocoding, Place Details) + vision AI
```
The backend owns all private provider and AI credentials, enforces the Tagaytay area, and normalizes
Geoapify's GeoJSON into app-owned response schemas. Flutter never calls private provider APIs; the
only direct external call is fetching **map tiles** with a separate public client key.

## Stack
- Flutter + Dart mobile app (Android-first)
- FastAPI + Python 3.12 local backend, managed with `uv`
- **Geoapify** for place search, geocoding, place details, and map tiles
- Vision AI for image clue extraction (provider/model pending verification)
- Geolocator (candidate) for foreground location
- Device-local preferences and data; no account system
- Curated editorial content and the Tagaytay boundary in JSON/GeoJSON; no backend database in MVP

Provider notes worth knowing up front: Geoapify data is OpenStreetMap-based, so ratings, review
counts, reviews, and place photos are not available and are out of MVP scope. Attribution is
required ("© OpenStreetMap contributors" always, "Powered by Geoapify" on the Free plan). See
[`docs/TECH_STACK.md`](docs/TECH_STACK.md).

## Development environment
- Backend runs locally on the developer machine.
- Android emulator can reach host backend using `10.0.2.2` (Android emulator convention); confirm environment configuration.
- Physical Android device can reach host backend via the computer's LAN address while both are on the same network; do not assume the address is fixed.
- External APIs require internet and appropriate API credentials; backend keys go in `api/.env`
  (see `api/.env.example`), never in the Flutter app or Git.
- No Docker requirement for MVP.

## Docs
- `docs/PRD.md`: product requirements, scope, architecture responsibilities, security policy
- `docs/MVP.md`: MVP scope, exclusions, and acceptance criteria
- `docs/ARCHITECTURE.md`: system architecture and data flow
- `docs/TECH_STACK.md`: technologies and decision status
- `docs/AI_SCANNER.md`: scanner workflow and confidence handling
- `docs/ROADMAP.md`: staged vertical slices
- `docs/DECISIONS.md`: decision log
- `docs/PROJECT_SETUP.md`: verified local environment, commands, and known blockers

## Agent instructions
Read root [`AGENTS.md`](AGENTS.md) before implementing, then the subproject file for the area you
are changing: [`api/AGENTS.md`](api/AGENTS.md) or [`app/AGENTS.md`](app/AGENTS.md). Keep work
vertical, small, testable, and educational. Do not generate the full app in one pass.
