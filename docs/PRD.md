# Product Requirements Document (PRD)
## Tuklas Lokal

**Status:** Product baseline. Provider selected as **Geoapify**; geographic scope fixed to **Tagaytay City**.
**Product type:** Android-first mobile application / academic project
**Hosting:** No public deployment planned
**Accounts:** None

**Revision note (2026-11-29):** The place/geocoding provider changed from Google Maps/Places to
**Geoapify** because Google billing verification is unavailable to the developer. That is an
environment constraint, not a product reversal: the vision, user journeys, MVP scope, and
non-goals below are preserved. Where Google-specific behaviour was assumed (ratings, reviews,
photos, field costs), the text now separates "what the provider actually returns" from "what the
product wishes it had". Unverified provider capabilities are labelled rather than assumed.

## 1. Product vision
Tuklas Lokal helps people discover, identify, and choose local establishments, attractions, and
experiences **inside Tagaytay City, Philippines**. It combines place search and real provider data
with AI-assisted image understanding and curated discovery content.

The product is deliberately local: a small, well-covered area where a student team can build real
coverage, verify data quality, and explain the architecture, rather than a nationwide directory.

## 2. Problem statement
People may know they want to visit somewhere but do not know what nearby options exist, what a
place in a photo is called, or how to compare alternatives. Conventional map/search tools are
primarily query-driven. Tuklas Lokal emphasizes exploratory discovery, image-based identification,
interest-oriented recommendations, and decision support — for one city.

## 3. Target users
- Residents of Tagaytay City exploring their own city.
- Visitors to Tagaytay looking for establishments and attractions.
- Users who have a photo of a Tagaytay place but do not know its name.
- Users deciding between several candidate destinations.
- Academic/demo users evaluating the app.

The MVP does not target professional venue owners or business administrators.

## 4. Product goals
1. Identify a photographed establishment or landmark with transparent uncertainty.
2. Make nearby discovery approachable through categories, interests, and curated sections.
3. Present reliable place information sourced from a place provider.
4. Help users compare options without manually opening multiple place pages.
5. Work without accounts and keep personal selections on-device.
6. Demonstrate a coherent end-to-end product with a manageable student-project scope.
7. Respect the legal and attribution obligations of open map data (OpenStreetMap via Geoapify).

## 5. Non-goals
- Public production hosting or commercial launch.
- Account creation, login, authentication, profiles, or cloud synchronization.
- Social graph, follows, messaging, or account-based community.
- Business-owner dashboards or listing management.
- Public reviews submitted by users, public moderation, or public reputation.
- A nationwide or multi-city location search product.
- A permanent database of provider-derived content presented as an independent dataset.
- AI-generated factual claims about businesses not grounded in provider results.
- Full turn-by-turn navigation.
- Guaranteed offline maps or offline search.
- Building a comprehensive Philippine POI dataset.
- Multi-platform polish for iOS in the first delivery; Android-first, while avoiding unnecessary
  platform lock-in.

## 6. System architecture and responsibilities

### 6.1 Topology
```
Flutter (Android)  →  FastAPI backend  →  Geoapify (Places, Geocoding, Place Details)
                                      →  Vision AI provider (clue extraction only)
```

Flutter also contacts a **map tile service** directly for rendering (a documented, deliberate
exception — see §6.2). Personal preferences, favorites, and comparison selections are device-local.
There is no backend database in the MVP.

### 6.2 Flutter responsibilities
- UI, presentation, and navigation.
- User interaction and input validation that improves UX only.
- Device location permission flow and obtaining the user's coordinates (foreground only).
- Map rendering, markers, and map/list toggle.
- Displaying search, nearby, place-detail, comparison, and scanner results.
- Local persistence of interests, favorites, and comparison selections.
- Calling **our** FastAPI endpoints.
- Loading, empty, error, retry, and permission-denied states.
- Displaying provider attribution supplied by the backend.

Flutter **must not** hold private Geoapify or AI credentials, and **must not** call Geoapify Places,
Geocoding, Place Details, or any AI API directly. The single allowed direct external call is
fetching **map tiles**, which requires a separate client-side key that is inherently public. That key
is configured at build time, never committed, and reused for nothing else.

### 6.3 FastAPI responsibilities
- Application-specific REST endpoints and request/response contracts.
- Request validation and resource limits.
- Enforcing Tagaytay City geographic restrictions (see §7).
- Geoapify integration, request construction, and response normalization.
- Keeping server-side provider and AI credentials private.
- Error mapping, timeout handling, and logging without sensitive data.
- Image-identification workflow and AI-provider integration.
- Extracting clues from image analysis and matching them to real provider results.
- Deterministic candidate ranking.
- Loading curated JSON content.
- Returning structured, validated, app-owned response schemas.

Provider-specific logic belongs in an integration layer, not in route handlers, so routes stay
readable and provider calls stay mockable in tests.

### 6.4 What the backend returns
The backend normalizes Geoapify's GeoJSON `FeatureCollection` into app-owned schemas
(`PlaceSummary`, `PlaceDetail`, `CandidateMatch`, …). Raw provider payloads are not the app's
permanent contract; relevant provider identifiers are preserved so details can be re-fetched.

## 7. Geographic scope — Tagaytay City only

### 7.1 Rules
1. Nearby search returns only places inside the supported Tagaytay City area.
2. Search results are validated or filtered against the supported area where applicable.
3. Geocoding is used to resolve *places and areas within Tagaytay*, not to open nationwide search.
   A user typing "Manila" receives an out-of-scope response, not Manila results.
4. Location permission-denied fallback still operates inside the city (e.g. choose a preset
   Tagaytay area/landmark as the search origin).
5. A radius or bounding box is a *search aid*, never presented as the city boundary.
6. No Tagaytay boundary coordinates are invented. The boundary is a sourced, checked-in GeoJSON
   artifact with its origin and licence recorded (see §7.3).

### 7.2 Provider-side filtering vs backend validation
These are two independent layers, and the MVP uses both:

| Layer | What it does | Why it is not sufficient alone |
|---|---|---|
| Provider-side (`filter=place:<id>` or inline polygon in Geoapify Places) | Geoapify excludes places outside the given area, cheaply and at the data source | Depends on the provider's boundary; the boundary may be generalized or the filter may be omitted by mistake; does not constrain our own API surface |
| Backend validation (own point-in-polygon check + request checks) | Rejects out-of-scope origins/queries before spending credits; double-checks every returned place; owns the behaviour regardless of provider quirks | Costs a small amount of local computation; needs the polygon checked into the repo |

Backend validation is the authority. Provider filtering is an optimization that reduces credits and
payload size; it never substitutes for our own check. The local check is implemented against the
checked-in OSM polygon (D-013), and place search sends the same polygon to Geoapify as an inline
filter (D-017).

### 7.3 Boundary data
- **Chosen source (D-013):** the OpenStreetMap administrative boundary of Tagaytay City (OSM
  relation 1491134, ODbL 1.0), retrieved 2026-11-29. The backend enforces it with a local
  point-in-polygon check; place search also sends the polygon as a provider filter (D-017).
- The file, its source URL, OSM object version, retrieval date, and licence are recorded next to the
  data (`api/src/api/content/geo/tagaytay_city_boundary.SOURCE.md`).
- Boundaries get generalized at low zoom; the app will not claim legal accuracy. UI wording should
  say "within our supported Tagaytay area", not "legally inside Tagaytay City".

## 8. Credentials and security policy

- **Private by default.** The Geoapify key used for Places/Geocoding/Place Details and the AI
  provider key are backend-only, supplied through environment variables (`api/.env` locally).
- `.env` is git-ignored; `.env.example` holds placeholders only and must never contain a real key,
  a key fragment, or a realistic-looking sample.
- **Flutter never contains** the backend Geoapify key or the AI key.
- **Map tiles are the exception.** A tile request originates in the client, so its key is public by
  nature. It must be a *separate* Geoapify key, delivered via `--dart-define`, and restricted as far
  as the provider supports. Geoapify's documented key restrictions are IP addresses, HTTP referrers,
  and allowed origins — there is **no documented Android package restriction**, so a mobile tile
  key cannot be locked to the app identity and must be assumed extractable. Document that limitation
  instead of pretending the key is protected.
- Never print secrets in logs, error responses, screenshots, or debug output. Do not log raw request
  URLs, since Geoapify passes the key as a query parameter.
- A public academic demo is not a security exemption: keys are still rotated if leaked and quotas
  are monitored.
- Local development configuration: copy `api/.env.example` to `api/.env`, fill values locally, and
  never commit, paste into agent prompts, or screenshot the file.

## 9. Core pillars and user journeys

### 9.1 Identify
**User story:** As a user, I want to photograph a storefront, establishment, landmark, or attraction
in Tagaytay and see plausible place matches so that I can identify it.

Journey:
1. Open scanner from a clear app entry point.
2. Take a photo or select one from gallery.
3. Optionally provide current location or choose an area when location is unavailable/denied.
4. Backend analyzes image clues with vision AI.
5. Backend searches Geoapify using extracted text/category and geographic context inside the city.
6. Backend ranks candidates using transparent, deterministic logic.
7. App shows one likely match or multiple candidates with confidence/uncertainty.
8. User opens a candidate's place detail.

Requirements:
- Explain image upload/third-party AI processing in UI before or at first use.
- Request only permissions needed for the chosen flow.
- Do not treat visual AI as a source of verified address or GPS location.
- Do not invent or fabricate match data.
- Provide a clear no-match / low-confidence state.
- User can retry with another image or location context.
- Image size/type handling and request failures are user-friendly.
- Provide a loading/progress state and a cancel/retry path where feasible.

### 9.2 Discover
**User story:** As a user, I want to explore Tagaytay places nearby and browse by interest or
category so I can find options without knowing a place name.

Requirements:
- Search places by name or text **within Tagaytay**. Geoapify offers a place-name filter on Places
  and free-text geocoding/autocomplete; the exact mapping is a contract decision for the search
  slice, not something the UI assumes.
- Browse categories mapped from Geoapify's hierarchical category keys to app-owned categories
  (MVP list to be finalized; initial suggestions: food, cafe, nature, scenic, shopping, attractions,
  study, hangout).
- Nearby discovery based on device location and a selectable radius, always intersected with the
  Tagaytay area.
- Manual area/location fallback when location permission is denied or unavailable, restricted to
  supported areas.
- Interest selection stored locally.
- Discovery sections may include: Near You, Explore by Category, Recommended for Your Interests,
  Featured/Hidden Gems. Sections must be grounded in real provider data or independently curated
  content.
- Basic filters such as category and radius, plus provider-supported attribute filters (Geoapify
  exposes *conditions* such as accessibility and dietary attributes, and *categories*), where they
  are useful and verified.
- Empty, loading, permission-denied, offline, and API-error states.
- Place detail view.

Recommendations:
- Initial ranking is deterministic, explainable, and tested.
- AI is not required to rank nearby results.
- Ranking must not imply personal knowledge beyond locally stored preferences.
- Clearly distinguish curated/editorial content from provider content.

**Provider reality check (verified 2026-11-29):** Geoapify's place data is OpenStreetMap-based. Its
documented place properties cover name, address components, coordinates, categories, `place_id`,
`distance`, and a `datasource` block; Place Details adds contact, opening hours, and facilities per
place type. Ratings, review counts, price level, and place photos are **not** documented in the
current Places or Place Details reference. Features that need them are therefore out of the MVP
rather than faked.

### 9.3 Decide
**User story:** As a user, I want to compare a few Tagaytay places in one view so I can decide which
one fits my needs.

Requirements:
- Add/remove candidates to a comparison list from discovery or place details.
- Compare a small number of places (recommended limit: 2–3; confirm during UI implementation).
- Show common fields side by side when available: name, category, distance (if location available),
  address, opening hours/status (if provider supplies it), contact/website (if supplied), selected
  features/conditions, and app-owned curated tags.
- Handle missing values honestly (e.g. "Not available") instead of fabricating or silently treating
  missing values as zero.
- Highlight differences only when comparisons are valid and the meaning is clear.
- Do not claim a universal "best" based on incomparable or missing data.
- Comparison is client-side; it does not require a database or AI.

## 10. Place detail information
Display provider data when available and permitted:
- Place name
- Primary category (mapped from Geoapify category keys)
- Address (`formatted` / `address_line1` / `address_line2`)
- Map/location
- Distance from current or selected location (computed only with valid coordinates)
- Opening hours / open status (if Place Details supplies them)
- Contact details and website (if supplied)
- Provider attribution (`datasource.attribution`, e.g. "© OpenStreetMap contributors")
- Relevant curated tags/editorial notes clearly labeled as Tuklas Lokal content
- Actions: save favorite locally, add to compare, share place (native share sheet, if included)

Fields may be unavailable; UI must adapt. Ratings, review counts, price level, and reviews/photos are
not part of the MVP while the selected provider does not supply them.

## 11. Personalization without accounts
Personalization uses local device storage only:
- Interest/category preferences.
- Favorites.
- Optional recently viewed list.
- Optional visited-place marking.
- Optional collections if included in MVP.

No data synchronization between devices. Clearing app data/uninstalling may remove these records.
Provide appropriate explanation if needed.

## 12. AI requirements and guardrails
- AI is used for visual clue extraction and, if later approved, natural-language intent parsing.
- AI output must be structured and validated by backend schemas.
- AI identifies clues, not guaranteed locations.
- AI may extract visible business name/signage, text, category, visual characteristics, and search
  keywords.
- Matching against real listings uses Geoapify search and deterministic ranking.
- Candidate details such as address, coordinates, hours, and categories come from provider records.
- If matching is uncertain, show candidates and explain uncertainty rather than selecting a false
  positive.
- Do not feed provider content (including OpenStreetMap-derived place records) into AI to create
  derivative results unless current provider and ODbL terms allow it and the decision log is
  updated. Vision input is the user's own photo.
- Protect API keys and apply usage limits/rate limiting appropriate to local demo use.
- Avoid uploading sensitive/private images; scanner UX should state images are sent to an AI service
  for analysis.

## 13. Data sources and content
- Place data: live Geoapify queries (Places, Geocoding, Place Details). Geoapify's documentation
  currently advertises unlimited caching/storage of Places results; that claim must be re-checked
  before any caching feature is designed, and OpenStreetMap attribution (ODbL) still applies.
- Tuklas Lokal editorial/curated data: app-owned JSON initially.
- Personal data: local device only.
- User-generated public content: out of MVP.
- No backend database initially.

## 14. UX principles
- Discovery-oriented, friendly, locally relevant, clear and approachable.
- Prioritize concise place information over dense text.
- Consistent map/list toggle and map markers where useful.
- Do not overload the interface with feature tiles or AI gimmicks.
- Always provide a fallback for denied location permission.
- Show a clear "supported area: Tagaytay City" cue when a result is empty because of scope, rather
  than implying no places exist.
- Clearly label data sources and editorial/curated information.
- Honest empty, error, loading, and uncertainty states.
- Accessibility: legible text, adequate contrast, semantic controls, tap targets, and avoid
  conveying status only through color.

## 15. Success criteria for the MVP
Qualitative/demo criteria:
- A user can find nearby Tagaytay places without typing a specific name.
- A user can search by name/category inside Tagaytay and open a detail screen.
- Out-of-scope queries are handled gracefully instead of silently returning other cities.
- A user can scan a photo and receive real candidate listings with honest uncertainty.
- A user can compare 2–3 candidates in a useful format.
- Interests and favorites persist locally after app restart.
- Main flows work in a stable demo environment with configured API keys.
- API errors, no results, and denied location permissions do not crash the app.
- The architecture remains small enough for a student to explain and maintain.

## 16. Risks and mitigations
| Risk | Mitigation |
|---|---|
| Geoapify free-plan quota (3,000 credits/day, ~5 req/s) exhausted during a demo | Cache within a session, small `limit` values, debounce search input, monitor usage, avoid exploratory calls in UI |
| Provider field coverage is thinner than Google's (no ratings/reviews/photos) | Product copy and compare/detail UIs adjusted; do not simulate missing fields |
| Boundary inaccuracy or category gaps (OSM data quality) | Document boundaries and data source; treat empty results as "not in our data", not "does not exist" |
| Out-of-scope leakage (city becomes nationwide) | Backend validation on every origin and result; tested with out-of-scope fixtures |
| AI false identification | Candidate matching; confidence thresholds; show alternatives; no fabricated facts |
| Location permission denial | Manual area fallback inside Tagaytay |
| API availability/network | Error and retry states; curated sample content for demo fallback |
| Attribution non-compliance (ODbL) | Display OSM + Geoapify attribution in map and place views; keep provider `datasource` in responses |
| Secrets exposed in mobile app | Backend-only private keys; separate public tile key documented as extractable |
| Scope creep | MVP boundary, Tagaytay-only rule, staged roadmap |
| Student project time | Vertical slices; prioritize three pillars |

## 17. Open decisions
Recorded in [`DECISIONS.md`](DECISIONS.md). Must be resolved through research/implementation, not
silently assumed:
- **Map rendering approach and tile key handling** (e.g. `flutter_map` with Geoapify raster tiles vs.
  a vector style renderer). Pending.
- ~~**Boundary data source and custody**~~ — resolved 2026-11-29 (D-013): OSM boundary relation
  1491134, ODbL, local polygon validation. Whether to also use Geoapify `place:` filtering remains
  open for the search slice.
- **Text search mapping**: Geoapify Places `name` filter vs. forward geocoding/autocomplete, and how
  category browsing composes with it.
- **Category taxonomy** and its mapping from Geoapify category keys.
- **Compare maximum** (2 or 3).
- **Radius presets** and manual-location UX inside the city.
- **Exact local storage package/approach.**
- **Whether curated Featured/Hidden Gems is included** in the initial MVP.
- **Whether native sharing is in MVP.**
- **AI provider/model choice and structured-output support** (Gemini is the current candidate;
  model ID, pricing, and data-use terms unverified for this project).
- Natural-language search is post-MVP unless explicitly promoted.
