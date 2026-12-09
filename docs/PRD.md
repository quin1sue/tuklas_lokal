# Product Requirements Document (PRD)
## Tuklas Lokal

**Status:** Submission scope frozen 2026-12-01 and amended 2026-12-03 for map/list discovery and
foreground location/distance, then 2026-12-06 for walking/driving routes to a selected place.
**Product type:** Android-first Flutter application with a local FastAPI backend; academic project.
**Geographic scope:** Tagaytay City, Philippines only.
**Accounts / database / public hosting:** None.

**Revision note:** This PRD replaces the original full-product baseline with the submission MVP.
The original vision is preserved only where it explains the product or a still-relevant design rule.
The submission now prioritizes one complete, demonstrable workflow — AI photo identification —
followed by search, place details, local Favorites, and local Compare. Map/list discovery and a
compact Details map were reintroduced on 2026-12-03 with a separate public map-tile key, opt-in
foreground location with straight-line distance labels was added under D-029, and one explicit
walking/driving route to a selected place was added under D-032. Nearby discovery, geocoding,
turn-by-turn navigation, recommendations, and curated content remain deferred. See
[`DECISIONS.md`](DECISIONS.md) D-021 for the scope freeze, D-027 for the map amendment, D-029 for
location/distance, and D-032 for routing.

The detailed acceptance checklist lives in [`MVP.md`](MVP.md); implementation order lives in
[`ROADMAP.md`](ROADMAP.md). This document defines the product and its requirements.

## 1. Product summary

Tuklas Lokal helps a user identify and explore places inside Tagaytay City. The user can photograph
a storefront, establishment, landmark, or attraction; the backend extracts visual clues with Gemini,
finds real candidate places through Geoapify, checks them against the Tagaytay boundary, ranks them
deterministically, and returns app-owned candidate data. The user can also search by name or browse
supported categories, open provider-backed place details, save local favorites, and compare a small
number of places using only available data.

The app is deliberately small: one city, no accounts, and no cloud persistence. Map tiles render
in Flutter with a public map key; place facts still come only from Geoapify through FastAPI, and AI
output is treated only as uncertain clues.

## 2. Problem and target users

A visitor may have a photo of a place but not know its name. A resident or visitor may want to find
places by name or category and compare a few options without opening several unrelated apps.

Target users:
- Visitors and residents exploring Tagaytay.
- Users holding a photo of a Tagaytay place who do not know its name.
- Users choosing between a few places using factual attributes.
- Academic evaluators demonstrating the system.

Not targeted: business owners, administrators, public reviewers, or multi-city users.

## 3. Submission goals

1. Deliver a working end-to-end AI photo-identification flow.
2. Provide name search, category browsing, list and map results, reusable place details, and a
   compact Details map.
3. Keep Favorites and Compare useful while storing all personal state on the device.
4. Enforce the Tagaytay boundary in the backend for every place-returning path and every route
   destination.
5. Display only provider-backed place facts and handle missing fields honestly.
6. Show one real walking or driving route on the Details map when the user explicitly asks.
7. Keep the implementation explainable and stable enough to demo in two days.
8. Protect provider and AI credentials by keeping them backend-only.

## 4. Frozen submission scope

### 4.1 Retained — mandatory

| Area | Required behaviour |
|---|---|
| AI Identify | Camera or gallery image, preview/replace/retake, upload to FastAPI, Gemini clue extraction, Geoapify candidate retrieval, Tagaytay filtering, deterministic ranking, candidate results, honest insufficient-evidence/no-match/error states |
| Discover | Name search and category browsing using the existing backend search endpoint; list and map views over the same results; opt-in foreground location for straight-line distance labels without changing the search contract; place-details navigation |
| Place Details | Fetch details by the opaque provider id; display supported fields only when present; compact location map; straight-line distance when shared location is available; one explicit walking/driving route with provider geometry, distance, duration, and attribution |
| Favorites | Add/remove and view locally saved places; device-only persistence; no backend |
| Compare | Select 2–3 places; compare only available backend fields and straight-line distance; shared session-only local state; cached Details; honest missing values; no backend |
| Cross-cutting | Tagaytay enforcement, normalized app-owned contracts, provider/AI error handling, loading/retry states, OSM/Geoapify attribution |

### 4.2 Deferred or removed from the submission

- Turn-by-turn navigation, route history, multiple destinations, offline routing, and geocoding.
- The Nearby Discovery endpoint as a product surface. The backend code exists from an earlier slice
  but is **implemented and deferred**; it is not a submission feature and must not be extended or
  scheduled.
- Geocoding, address search, manual location search, and radius controls.
- Interest preferences, personalized recommendations, and curated Featured/Hidden Gems.
- Reviews, comments, user-generated photos, image galleries, multiple provider images, ratings, and
  price level. One optional image is in scope (D-031/D-033).
- Authentication, accounts, profiles, cloud sync, backend persistence, and cross-device sync.
- Favorites or Compare backend endpoints.
- Pagination, caching, rate-limiting infrastructure, AI chat, multi-agent workflows, fine-tuning,
  and complex ranking or recommendation algorithms. The only cache is the bounded in-memory Commons
  image-selection cache in D-033.
- Unnecessary architecture refactoring or deletion of stable deferred code.

## 5. User workflows and requirements

### 5.1 Identify — mandatory and highest priority

**Story:** As a user, I want to photograph a Tagaytay place and see plausible real listings so that I
can identify it.

Flow:
1. Open Identify.
2. Take a photo or choose one from the gallery.
3. Preview the image; retake or replace it before upload.
4. Confirm that the image will be sent to an external AI service.
5. Flutter uploads the image to FastAPI.
6. Gemini extracts structured visual clues; it does not assert a verified place.
7. Backend searches Geoapify using usable clues, bounded to Tagaytay.
8. Backend filters results against the Tagaytay boundary and ranks them deterministically.
9. Flutter displays likely candidate(s), possible matches, insufficient evidence, or no match.
10. User can open a candidate's place detail.

Requirements:
- Camera and gallery are both available.
- The image is previewed and can be retaken or replaced.
- Image type/size is validated before or during upload.
- Gemini output is schema-validated and treated as untrusted.
- AI output must not supply displayed addresses, coordinates, hours, or other place facts.
- Candidate place fields come only from Geoapify responses.
- Ranking is deterministic, explainable, and testable; no unsupported confidence percentages.
- A no-match message says no matching listing was found in the supported Tagaytay area, not that the
  place does not exist.
- Insufficient visual evidence is a distinct, honest state and may skip the provider call.
- Loading, upload failure, AI failure, provider failure, timeout, and retry are handled without
  crashing.
- No image is stored beyond the request unless a later approved requirement explicitly adds it.

### 5.2 Discover and search

**Story:** As a user, I want to find Tagaytay places by name or category and open their details.

Requirements:
- Search by place name using `GET /api/v1/places/search`.
- Browse the eight supported app categories through an All option plus horizontally scrollable
  category chips. The categories are app-owned and mirror the backend enum; no category-list
  endpoint is needed.
- Selecting a category searches immediately without requiring text. A text query can be combined
  with the selected category. Clearing the text keeps the category; selecting All removes the
  category restriction. With All selected and empty text, the screen returns to its initial prompt
  rather than requesting an unbounded list.
- Display results as a list and on an interactive map; the toggle preserves the query and results.
- Map markers use only provider coordinates. Fit the initial camera to available results, allow pan
  and zoom, and select a marker to show a compact card that opens Details.
- Provide an explicit, opt-in location action that shows straight-line distances on result cards
  when a current position is available. Location is optional and never blocks search or map
  browsing. It is not sent to the search endpoint, does not order results, and does not use the
  nearby or routing endpoints. No radius filter or nearby endpoint is used.
- Open a reusable Place Details screen from a result or map marker.
- Show required Geoapify and OpenStreetMap attribution on the map. A missing public tile key, empty
  results, invalid coordinates, and detectable tile failures must be explained honestly.
- Handle empty, out-of-scope, network, provider, quota, timeout, and unexpected-response states.
- Show the supported area when an empty or scope result could otherwise confuse the user.
- Do not promise an exact place type: OSM coverage and tagging vary.

### 5.3 Place details

**Story:** As a user, I want factual details for a place I selected.

Requirements:
- Fetch one place with `GET /api/v1/places/{provider_place_id}`.
- Display name, category, address, coordinates or location text, website, opening-hours text, and
  description only when the backend supplies them.
- Treat missing optional fields as "Not available"; never fabricate or zero-fill.
- Do not derive open/closed status from opening-hours text.
- Display at most one optional image near the top when the backend supplies a safe HTTPS URL. The
  backend prefers Geoapify's documented place media metadata, then may use a conservatively matched
  Commons file under D-033. Show a neutral placeholder when absent, a loading state during download,
  and a fallback if loading fails. Keep source, attribution, and license visible. Never substitute a
  stock image, generated image, arbitrary web search result, or gallery.
- Display provider attribution supplied by the backend.
- Show a compact map centered on the place's provider coordinates, with a marker and map attribution.
  Show a straight-line distance row based on the shared current location when available; otherwise
  show an honest unavailable state. Do not infer the user's location.
- Offer a clearly labelled route action. After the user taps it and chooses Walking or Driving, reuse
  the shared foreground location (requesting permission only then), call the backend, and draw the
  real route on the existing map with origin and destination markers. Show the route profile, route
  distance, estimated duration, route attribution, loading, no-route, error/retry, and clear states.
  Route distance must remain visibly distinct from the straight-line distance. Never request a route
  automatically.
- Allow local favorite and compare actions.
- Handle `no_results`, `invalid_request`, `out_of_scope`, `quota_exceeded`, `provider_timeout`, and
  `provider_error`.

### 5.4 Favorites — local only

- Add or remove a place from Favorites.
- View saved favorites.
- Persist on the device across app restarts.
- No accounts, backend persistence, cloud sync, or cross-device sync.
- Store opaque provider ids plus only the minimum display data needed; refresh place facts from the
  backend when possible. Handle corrupt or missing local storage without crashing.

### 5.5 Compare — local only

- Select up to three unique places from Discover, Identify, or Favorites. The same session-only
  selection is shared across those tabs and the Compare tab; it resets when the app process ends.
- Show an empty explanation with a route to Discover, a one-place prompt, and readable two- and
  three-place comparison columns on phone screens.
- Compare fields supplied by Search and Place Details: the optional cached image or its placeholder,
  name, category, address, coordinates, straight-line distance, website, opening hours, and
  description. Details are fetched through the existing endpoint, cached per selected place for the
  session, and retried individually after failure. Distance uses the shared device location and
  never requires another Details request. Images come only from the cached Details record, not from
  another API or a separate fetch.
- Keep comparison state local to Flutter and show "Not available" for absent optional values.
- Do not claim a universal "best" from incomplete data.
- No comparison backend, database, account, or cross-device synchronization.

## 6. Architecture and responsibilities

```
Flutter (Android) → FastAPI backend → Geoapify Places (search/details)
                                     → Geoapify Routing (walking/driving)
                                     → Gemini (image clues)
                                     → Wikimedia Commons (conservative image fallback)
Flutter (Android) → Geoapify raster map tiles (separate public map key)
```

- **Flutter** owns UI, navigation, camera/gallery, permissions, map rendering, upload, local
  Favorites, local Compare, API calls to our backend, and loading/error/empty states.
- **FastAPI** owns validation, upload limits, Gemini orchestration, clue validation, Geoapify
  Places/Routing integration, Commons image retrieval/relevance, Tagaytay enforcement, candidate
  matching/ranking, route normalization, and provider errors.
- **Geoapify** supplies place records for search, details, and identification candidates, plus
  raster map tiles rendered directly in Flutter.
- **Gemini** analyzes the submitted image and returns clues only.
- **No** database, authentication, backend persistence, geocoding, turn-by-turn navigation, or
  direct Places/Routing/Gemini calls from Flutter.

Detailed module boundaries and request flows are in [`ARCHITECTURE.md`](ARCHITECTURE.md).

## 7. Tagaytay City enforcement

Tagaytay is the only supported area, and the backend is authoritative.

1. Every search origin and AI candidate query is bounded to the checked-in Tagaytay polygon.
2. Every returned place is point-in-polygon tested locally before it reaches Flutter.
3. Place Details has no provider-side spatial filter, so its `properties.lat`/`lon` must pass the
   same local check; a provider id is not proof of location.
4. Out-of-scope input returns an explicit `out_of_scope` response, not a silent nationwide result.
   For a route, the destination is checked; the origin may be outside because the user can travel
   into Tagaytay.
5. A radius, bounding box, or provider filter is never presented as the city boundary.
6. The boundary is the OSM relation 1491134 artifact with recorded provenance and ODbL attribution;
   coordinates are never hand-written or guessed.

Nearby radius/distance code remains in the repository but is outside the submission surface.

## 8. AI truth and guardrails

- Gemini extracts clues such as visible business name, visible text, place type, and search keywords.
- Gemini never supplies verified coordinates, addresses, opening hours, or candidate facts.
- AI output is validated by backend schemas before use.
- Candidate matching uses name/text similarity, category compatibility, and deterministic tie-breaks.
- Do not expose unsupported confidence percentages. Use outcome labels such as matched, possible
  matches, insufficient evidence, and no match.
- Do not send Geoapify/OSM place records to Gemini for summarization or derivative generation unless
  provider and ODbL terms allow it and the decision log is updated.
- If evidence is weak, show alternatives or no-match rather than selecting a false positive.
- The UI states that the photo is sent to an external AI service.

## 9. Place data and missing fields

Geoapify data is OpenStreetMap-based. Current Places/Place Details documentation supplies name,
address, coordinates, categories, and some optional fields such as website, opening-hours text, and
description. It also documents an optional `wiki_and_media` object, including a single `image` URL
when the source data has one. D-033 adds a backend-only Commons fallback when that image is absent
or unsafe; it requires creator and image-specific license metadata and uses text/location matching,
not visual verification. Geoapify does **not** document ratings, review counts, reviews, price level,
or an image gallery. Those fields are out of scope and must not be invented or approximated.

Opening hours are provider text; the app must not parse them into a guaranteed open/closed status.
Attribution is mandatory: "© OpenStreetMap contributors" always and "Powered by Geoapify" on the
Free plan.

## 10. Local data and privacy

- Favorites and comparison selections live only on the device.
- The public map key is extractable from the app by design; it is not a user secret.
- No accounts, profiles, analytics identity, or cloud sync.
- Clearing app data or uninstalling may remove local state.
- Current location is opt-in, foreground-only, and held in memory for the app session. It is sent to
  the local backend only as the origin of an explicitly requested route; the backend does not log or
  persist it. It is never sent to Search or used to order results.
- Do not persist precise location or route history.
- Do not log image bytes, secret keys, full provider URLs containing keys, or precise coordinates at
  default levels.

## 11. Credentials and security

- Geoapify and Gemini keys are backend-only, supplied through `api/.env`; `.env` is git-ignored.
- `.env.example` contains placeholders only.
- Flutter never contains backend provider or AI credentials.
- Flutter contains only a **separate public map-tile key** via `GEOAPIFY_MAP_API_KEY`; it is public by
  design and must never be the backend Places key. Missing keys produce a clear configuration error.
- Provider and AI errors are translated into app-owned codes and user-safe messages; provider text,
  stack traces, and secrets never reach the client.
- The local backend must not be exposed publicly.

## 12. Non-goals

- Public deployment, commercial launch, or production hardening.
- Multi-city or nationwide coverage.
- Accounts, authentication, social features, messaging, or cloud data.
- A backend database or persistence for place/personal data.
- Turn-by-turn navigation, voice navigation, route history, multiple destinations, offline
  routing, nearby discovery UI, geocoding, address search, radius filters, or location-based search
  ordering.
- Personalized recommendation engines or interest ranking.
- Ratings, reviews, price levels, provider photo galleries, or multiple images.
- AI chat, multi-agent workflows, fine-tuning, or natural-language search.
- iOS or web delivery.

## 13. Acceptance criteria

The submission is acceptable only when:
- A user can capture/select, preview, replace, and upload an image, and receive real candidate places
  or an honest no-match/insufficient-evidence state.
- AI never supplies displayed place facts; candidate fields are provider-backed.
- Name search and category browsing return results in list or map views, preserve the query when
  switching views, and open details.
- Map markers use provider coordinates and the required Geoapify/OpenStreetMap attribution; invalid
  coordinates and a missing map key are handled honestly.
- Place Details displays only available fields, a compact location map, attribution, an optional
  provider image with honest source and fallback states, and a user-initiated walking/driving route
  with real geometry, distance, duration, and retry/no-route/permission states.
- Favorites and Compare work locally and survive restart where applicable.
- Out-of-scope places never reach the client via search, details, or identification, and every
  route destination is checked against Tagaytay.
- Loading, empty, error, retry, and missing-data states are usable.
- Backend tests are offline, deterministic, and credential-free.
- No secret is committed or embedded in Flutter.
- Claims in the demo match what was actually run and verified.

The precise checklist is in [`MVP.md`](MVP.md).

## 14. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Two-day deadline | Freeze scope; AI first; cut polish, not mandatory flows |
| Gemini model/API uncertainty | Verify official model and structured-output support before wiring it; keep a mockable client and label unverified facts |
| AI false identification | Clues only; provider candidate list; deterministic ranking; honest no-match |
| No real-photo provider test | Live synthetic smoke passed; run a real-photo test before demo and report unverified paths |
| OSM coverage gaps | Say "not in our data"; never invent places |
| Out-of-scope leakage | Local boundary checks on every place-returning path |
| Quota exhaustion | Small limits; avoid retries/loops; monitor usage |
| Android networking | Configure INTERNET and local HTTP access; test on emulator/device |
| Scope creep | D-021 and the frozen MVP list; stop and ask before adding features |

## 15. Pending and unverified items

- Gemini model/SDK and structured output: **Verified**; implemented with `gemini-3.5-flash-lite`.
- AI image limits: **Implemented** at 8 MiB and 40 MP, configurable.
- Match thresholds/outcomes: **Implemented and tested offline**; see D-022.
- Live Geoapify Search and Place Details: **Passed** on 2026-12-01; normalized results and
  Tagaytay scope checks were observed. Live walking and driving routing: **Passed** through the
  backend integration on 2026-12-06; physical-device routing remains **Unverified**.
- Live Gemini/Geoapify Identify workflow: **Passed once** with a synthetic sign image (`matched`
  outcome); real-photo accuracy remains **Unverified**.
- Flutter Identify UI: **Implemented and tested offline**; real-device and real-photo verification pending.
- Android SDK/device availability: **Physical Infinix Android 13 device detected**; map device run
  pending a public map key.
- Map/list discovery and Details map: **Implemented and tested offline**; live tiles and device
  marker positions pending a public map key.
- Foreground location and straight-line distance: **Implemented and tested offline** with injected
  location providers; real permission prompts, GPS accuracy, and device distances remain
  **Unverified**.
- Category browsing: **Implemented and tested offline** with app-owned categories, category-only and
  combined searches, stale-response protection, and List/Map synchronization. No new backend route
  was needed; the existing Search endpoint already accepted `category`.
- Walking/driving routes: **Implemented and tested offline** through `POST /api/v1/routes`, with
  app-owned request/response schemas, destination-only Tagaytay enforcement, Geoapify `walk`/`drive`
  modes, LineString normalization, and explicit location/permission/no-route/retry states. One live
  Geoapify Routing request was checked on 2026-12-06; a physical-device route flow remains
  **Unverified**.
- Place images: **Implemented and tested offline** from the documented
  `wiki_and_media.image` field in Place Details, with a conservative Commons fallback (D-033). The
  provider included no such image in the sampled Tagaytay places, and no live Commons lookup was
  performed, so real Tagaytay image availability and rendering remain **Unverified**. Text matching
  is not visual verification. No scraper or client-side provider request is used.
