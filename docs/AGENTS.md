# Documentation Agent Instructions

When editing project docs:
- The submission scope is frozen by `DECISIONS.md` D-021 and `MVP.md`, amended by D-027 for
  map/list discovery and D-029 for opt-in foreground location/distance. Keep every document aligned:
  AI Identify, Search/Category/List, Place Details, local Favorites, local Compare, and distance.
- Geoapify is the place provider; Gemini is the intended AI provider. Tagaytay City is the only
  supported area, enforced by the backend.
- Nearby Discovery is **implemented but deferred**; do not describe it as a submission feature or
  schedule it. Geocoding, location-based search ordering, routing, interests, curated content, auth,
  and databases are deferred.
- Use status labels accurately: **Verified offline**, **Implemented but deferred**, **Not implemented**,
  **Pending**, **Unverified**. Do not turn a plan or an offline test into a live/completed claim.
- Search, Details, and Identify are implemented and offline-tested. Live Search, Details, and a
  synthetic-image Identify smoke passed on 2026-12-01; real-photo Identify accuracy and Flutter
  integration remain outstanding.
- Do not claim live provider/AI calls, Android builds, or device tests unless actually run.
- Keep root, backend, and Flutter `AGENTS.md` consistent with PRD/MVP/architecture; link rather than
  restating long passages.
- Preserve historical decisions; mark superseded entries instead of deleting them.
- Record architectural/product consequences in `DECISIONS.md`.
- Mark undecided provider/model facts `Pending`; never invent endpoints, model IDs, quotas, prices,
  or coordinates.
- Describe location as opt-in, foreground-only, memory-only, and never sent to the backend. Distance
  is a straight-line estimate, never a walking/driving distance or invented zero.
- Keep MVP exclusions explicit and acceptance criteria testable.
- Update relative links when files move.
- Avoid duplicating large sections; identify one canonical document for each topic.
