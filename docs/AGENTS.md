# Documentation Agent Instructions

When editing project docs:
- The submission scope is frozen by `DECISIONS.md` D-021 and `MVP.md`, amended by D-027 for
  map/list discovery, D-029 for opt-in foreground location/distance, D-031 for one optional place
  image, and D-032 for one explicit walking/driving route. Keep every document aligned: AI Identify,
  Search/Category/List, Place Details, local Favorites, local Compare, distance, and routes.
- Geoapify is the place provider; Gemini is the intended AI provider. Tagaytay City is the only
  supported area, enforced by the backend.
- Nearby Discovery is **implemented but deferred**; do not describe it as a submission feature or
  schedule it. Geocoding, turn-by-turn/voice navigation, route history, multiple destinations,
  offline routing, location-based search ordering, interests, curated content, auth, and databases
  are deferred.
- Use status labels accurately: **Verified offline**, **Implemented but deferred**, **Not implemented**,
  **Pending**, **Unverified**. Do not turn a plan or an offline test into a live/completed claim.
- Search, Details, Routes, and Identify are implemented and offline-tested. Live Search, Details,
  a synthetic-image Identify smoke, and one routing provider check have been observed on the dates
  recorded in `PROJECT_SETUP.md`; real-photo accuracy and physical-device routing remain outstanding.
- Do not claim live provider/AI calls, Android builds, or device tests unless actually run.
- Keep root, backend, and Flutter `AGENTS.md` consistent with PRD/MVP/architecture; link rather than
  restating long passages.
- Preserve historical decisions; mark superseded entries instead of deleting them.
- Record architectural/product consequences in `DECISIONS.md`.
- Mark undecided provider/model facts `Pending`; never invent endpoints, model IDs, quotas, prices,
  or coordinates.
- Describe location as opt-in, foreground-only, and memory-only. Except for the origin of an
  explicit route request, it is never sent to the backend; that request is not logged or stored.
  Straight-line distance is never presented as a walking/driving route distance or invented zero.
- Keep MVP exclusions explicit and acceptance criteria testable.
- Update relative links when files move.
- Avoid duplicating large sections; identify one canonical document for each topic.
