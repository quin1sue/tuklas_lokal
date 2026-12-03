# Feature Catalog — Frozen Submission

**Status:** Frozen 2026-12-01, amended 2026-12-03 for map/list discovery and location/distance.
Canonical scope is [`MVP.md`](MVP.md); the decisions are D-021, D-027, and D-029.
Provider: Geoapify Places/Place Details via FastAPI. AI: Gemini clues only. Area: Tagaytay City only.

## Mandatory submission features

| ID | Feature | Pillar | Priority | Current status |
|---|---|---|---|---|
| F-01 | App shell and simple navigation | Foundation | Must | Four-destination shell, theme, and all four destinations implemented |
| F-02 | Backend health check | Foundation | Must | Verified offline |
| F-03 | Tagaytay scope enforcement (backend) | Foundation | Must | Verified offline + live Search/Details smoke; reused by Identify |
| F-04 | Name search | Discover | Must | Backend live smoke passed; Flutter Search implemented and tested offline |
| F-05 | Browse eight app categories | Discover | Must | Implemented with an All + eight-category chip bar, category-only and name+category search, and preserved List/Map state; tested offline |
| F-06 | List results | Discover | Must | Flutter Search list implemented |
| F-07 | Place details | Discover | Must | Backend live smoke passed; Flutter Details with compact location map implemented and tested offline |
| F-08 | Provider attribution display | Foundation | Must | Displayed in Flutter Search, map tiles, Place Details, Identify candidates, Favorites, and Compare |
| F-09 | Camera/gallery photo input | Identify | Must | Flutter implemented with system camera/photo picker; no device test |
| F-10 | Image preview, retake, replace | Identify | Must | Flutter implemented and tested offline; no device test |
| F-11 | Upload to FastAPI + Gemini clue extraction | Identify | Must | Backend implemented; synthetic-image smoke passed; Flutter multipart upload implemented and tested offline |
| F-12 | Geoapify candidate retrieval + Tagaytay filtering | Identify | Must | Backend implemented; live Search/Identify retrieval passed; real-photo test pending |
| F-13 | Deterministic candidate matching/ranking | Identify | Must | Backend implemented, verified offline |
| F-14 | Honest matched/possible/insufficient/no_matches states | Identify | Must | Backend implemented; Flutter views implemented and tested offline |
| F-15 | Local Favorites add/remove/view/persist | Personal | Must | Implemented with `shared_preferences`; tested offline; no device test |
| F-16 | Local Compare 2–3 places | Decide | Must | Implemented with shared in-memory selection (max 3), cross-tab count, shared Details cache, per-place retry, and Distance row; tested offline; no device test |
| F-17 | Opt-in foreground location + straight-line distance | Discover | Must | Implemented with `geolocator`, shared `LocationStore`, permission/service/error states, and tested offline; real GPS/device permission unverified. Search ordering remains deferred |
| F-18 | Loading/error/retry/missing-data states | Foundation | Must | Search, Place Details, Identify, Favorites, Compare, map, and location states implemented |
| F-19 | Map/list discovery with marker selection | Discover | Must | Implemented with `flutter_map` and Geoapify `osm-carto` tiles; offline-tested; live tiles/device positions pending a public map key |

## Required behaviour notes

- **No nearby feature.** `GET /api/v1/discover/nearby` exists in code but is implemented and deferred;
  do not build UI for it or extend it.
- **No geocoding/address search/manual-area search.** Search is by name or category.
- **Categories are app-owned and static.** Flutter uses the `AppCategory` enum that mirrors the
  backend contract; no category-list endpoint or provider call exists. Selecting a category issues
  the existing Search request with `category`; selecting All omits it. A text query can be combined
  with a category, clearing text keeps the category, and All with empty text returns to the initial
  prompt instead of requesting an unbounded nationwide list.
- **Maps are map/list discovery only.** No routing, turn-by-turn navigation, nearby UI, or invented
  coordinates. Tiles use a separate public `GEOAPIFY_MAP_API_KEY`; all place data still comes
  through FastAPI.
- **Location is opt-in and foreground-only.** Device location powers straight-line distance labels
  in Discover, Details, and Compare; it is memory-only, never sent to the backend, never persisted,
  and never tracked in the background. Coarse/fine permissions are declared; no background location.
- **Distances are straight-line estimates.** Never label them walking or driving distance. Missing
  or invalid coordinates produce an honest unavailable state, not zero.
- **Map attribution is mandatory.** The `osm-carto` style requires "Powered by Geoapify" and
  "© OpenStreetMap contributors" whenever tiles are displayed.
- **No Favorites/Compare backend.** Both are local-only. Favorites persist across app restarts; Compare selection is in-memory and resets when the app process ends.
- **No AI-invented place facts.** AI supplies clues; Geoapify supplies displayed place fields.
- **No confidence percentages.** Use outcome labels and deterministic match reasons.
- **No accounts/database/cloud sync.**

## Deferred / post-MVP

- Nearby discovery UI and endpoint expansion.
- Routing, turn-by-turn navigation, route calculation, location-based search ordering.
- Geocoding, autocomplete, address/manual-area search, radius filters.
- Interests, personalized recommendations, curated Featured/Hidden Gems.
- Native sharing, onboarding extras, collections, visited/recent history.
- Ratings, rating counts, price level, reviews, user photos, provider photos.
- Favorites/Compare backends, authentication, database, cloud persistence.
- Pagination, caching, rate-limiting infrastructure.
- AI chat, multi-agent workflows, fine-tuning, complex ranking.
- Additional cities, iOS/web polish, offline maps/search.
