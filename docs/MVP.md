# Tuklas Lokal — MVP Definition

## MVP objective
Deliver a coherent Android-first application demonstrating the three product pillars — Identify,
Discover, and Decide — for **Tagaytay City only**, using **Geoapify** as the place and geocoding
provider behind our FastAPI backend. The MVP should be achievable as a class project and should not
require public hosting, user accounts, or a backend database.

Geographic scope is a functional requirement, not a preference: every discovery/search/detail path
is bounded to the supported Tagaytay area and the backend enforces it (see [`ARCHITECTURE.md`](ARCHITECTURE.md)
and [`PRD.md`](PRD.md) §7).

## In-scope MVP features

### A. App shell and navigation
- App branding and basic onboarding/permission explanation.
- Main navigation for Discover, Identify/Scanner, and Compare (Compare may be a destination or accessible action).
- Responsive layouts for common Android phone sizes.
- Consistent loading, error, empty, and permission states.

### B. Location
- Request foreground location only when a feature needs it.
- Explain why location is requested.
- Current-location nearby search, intersected with the Tagaytay City area. Backend endpoint and
  local radius/distance rules are implemented; Flutter UI is pending.
- Manual area fallback when permission is denied, GPS is unavailable, or the user wants another part
  of the city. Fallback options must be in-scope (e.g. supported Tagaytay areas/landmarks), not an
  arbitrary nationwide address search.
- Radius presets (suggested: 1, 3, 5, 10 km; validate UI). The backend accepts 100–10,000 m. A
  radius is a search aid, never treated as the city boundary.
- Avoid background location.

### C. Discover
- Nearby places feed, limited to the Tagaytay area.
- Search by name/text, scoped to Tagaytay.
- Browse a modest category list (initial candidates: food, cafes, nature, scenic spots, shopping, attractions, study spots, hangout), mapped to Geoapify category keys.
- Map/list toggle.
- Basic category and radius filters; provider-supported attribute filters (Geoapify conditions) only where verified useful.
- Open place detail.
- Interest preferences stored locally and used in deterministic ranking.
- Featured/Hidden Gems section powered by independent curated JSON content if time permits.
- Clear indication of provider vs curated content.
- Out-of-scope results and queries handled explicitly (not reported as "no places exist").

### D. Place detail
- Name, category, address, coordinates/map placement where provided.
- Opening-hours text and website when the provider supplies them. No open/closed status is derived
  from the text.
- Contact details remain **Pending**: the provider documents a `contact` group but not its inner key
  names, so phone/email fields are not exposed until they are verified.
- Provider attribution ("© OpenStreetMap contributors" and Geoapify credit on the Free plan).
- Ratings, rating counts, price level, and user reviews are **out of MVP scope**: Geoapify's current
  Places/Place Details reference does not document them, and they must not be invented,
  approximated from other signals, or stubbed with fake values.
- Place photos are not part of the MVP unless a verified provider field or an app-owned curated
  image is available (curated images must be licensed and labelled).
- Save favorite locally.
- Add/remove from Compare.
- Missing fields handled gracefully.

### E. Identify — AI place scanner
- Capture photo or select from gallery.
- Show consent/notice that photo is sent to external AI for analysis.
- Optional location context; manual area fallback.
- Backend image clue extraction using vision AI.
- Search real Geoapify listings using clues, bounded to the Tagaytay area.
- Deterministic candidate scoring/ranking.
- Display likely candidate(s) with match explanation/uncertainty.
- No-match state and retry.
- Open result detail.
- Never fabricate address, coordinates, rating, hours, or listing.

### F. Decide — Compare
- Compare 2–3 places (default proposal; confirm in UI task).
- Comparison view for fields available across selected candidates: name, category, address, distance,
  opening hours/status, contact/website, provider conditions, and curated tags.
- Add/remove candidates.
- Handle missing data.
- Comparison is based on factual provider fields and local curated metadata; no AI-generated scores in initial MVP. Ratings/price fields are omitted while the provider does not supply them.

### G. Local personalization
- Interests/preferences.
- Favorites.
- Persistence on device.
- No account or cloud sync.
- Collections, visited history, and recently viewed are optional and may be deferred if schedule is tight; do not add database to support them.

### H. Backend
- FastAPI local backend.
- Health endpoint.
- Typed/validated, app-owned request and response contracts (no raw provider JSON to the client).
- Vision AI integration (provider/model `Pending`).
- Geoapify integration: Places search, Geocoding, Place Details.
- Tagaytay geographic enforcement: origin validation and per-result point-in-polygon filtering.
- Scanner orchestration and matching/ranking logic.
- Curated JSON content endpoint if curated discovery is in MVP.
- Configuration through environment variables; private keys backend-only.
- Friendly, structured errors with stable codes.
- No database.
- No public deployment.

## MVP exclusions
- Nationwide or multi-city place coverage; any location search outside Tagaytay City.
- Ratings, rating counts, price levels, user reviews, and provider photos (not supplied by the
  selected provider's documented place APIs).
- Authentication/accounts.
- Cloud synchronization.
- Social features and public community submissions.
- Public reviews authored by app users.
- Moderation system.
- User profiles.
- Business-owner/admin portals.
- PostgreSQL, backend SQLite, ORM, migrations.
- Offline maps or guaranteed offline search.
- Turn-by-turn navigation.
- Events feed.
- Discovery Trails unless required for curated demo and scoped separately.
- Exploration challenges/gamification.
- Natural-language search (post-MVP unless core scanner/discovery are stable).
- Complex recommendation ML.
- AI-generated place descriptions from provider content.
- iOS polish or release deployment.
- Docker unless later justified.

## MVP acceptance checklist
### Discover
- [ ] User can launch app and enter Discover.
- [ ] User can search nearby based on permitted location.
- [ ] User can browse by category.
- [ ] User can search by place name/text.
- [ ] User can toggle map/list.
- [ ] User can use filters and radius.
- [ ] User can open a place detail.
- [ ] Denied location has a usable manual-location fallback inside Tagaytay.
- [ ] Out-of-scope origins/queries return an explicit, user-readable scope message.
- [ ] Places outside the supported Tagaytay area never reach the client via nearby, search, or identify.

### Identify
- [ ] User can take or choose a photo.
- [ ] Photo-processing notice is presented.
- [ ] Backend receives image and optional location context.
- [ ] AI response is schema-validated.
- [ ] Provider candidates are searched.
- [ ] Candidates are ranked by tested deterministic logic.
- [ ] Low-confidence/no-match results are handled honestly.
- [ ] User can open a candidate detail.

### Decide
- [ ] User can add places to comparison.
- [ ] User can compare at least two; up to three if design supports it.
- [ ] User can remove comparison items.
- [ ] Missing data is clearly shown.
- [ ] Comparison claims are grounded in available data.

### Personalization
- [ ] User can select interests.
- [ ] Interests persist across app restart.
- [ ] User can favorite a place.
- [ ] Favorites persist across app restart.
- [ ] No account is required.

### Reliability/security
- [ ] API keys are not committed.
- [ ] Backend secret keys are not embedded in Flutter; the public tile key is separate and documented as extractable.
- [ ] API failure states are handled.
- [ ] Provider attribution (OpenStreetMap, Geoapify) is displayed where place/map data appears.
- [ ] No unverified claim that a feature works; tested flows documented.
- [ ] Project builds and test checks pass for implemented slices.

## Recommended MVP ordering
See `ROADMAP.md`. Do not attempt to build every section in parallel.
