# Feature Catalog

Provider: Geoapify (Places, Geocoding, Place Details) via the FastAPI backend.
Geographic scope: Tagaytay City only.

## MVP
| ID | Feature | Pillar | Priority |
|---|---|---|---|
| F-01 | App shell/navigation | Foundation | Must |
| F-02 | Backend health check | Foundation | Must |
| F-03 | Text/name search | Discover | Must |
| F-04 | Category search/browse | Discover | Must |
| F-05 | Nearby search | Discover | Must |
| F-06 | Foreground location | Discover | Must |
| F-07 | Manual location fallback | Discover | Must |
| F-08 | Map/list toggle | Discover | Must |
| F-09 | Basic filters/radius | Discover | Must |
| F-10 | Place details | Discover | Must |
| F-11 | Interest preferences local | Discover | Should |
| F-12 | Deterministic interest ranking | Discover | Should |
| F-13 | Favorites local | Discover/Personal | Should |
| F-14 | Photo input (camera/gallery) | Identify | Must |
| F-15 | AI clue extraction | Identify | Must |
| F-16 | Place candidate search | Identify | Must |
| F-17 | Candidate matching/confidence | Identify | Must |
| F-18 | Low confidence/no match state | Identify | Must |
| F-19 | Compare 2–3 places | Decide | Must |
| F-20 | Curated featured content JSON | Discover | Could |
| F-21 | Native share action | Discover | Could |
| F-22 | Tagaytay scope enforcement (backend) | Foundation | Must |
| F-23 | Provider attribution display | Foundation | Must |

## Explicitly excluded while provider lacks the data
- Ratings and rating counts.
- Price level.
- User reviews / review text.
- Provider-supplied place photos.

If a later provider or verified field makes these available, they return as new features with their
attribution requirements — they are not silently approximated.

## Post-MVP ideas (not commitments)
- Natural-language search.
- Additional cities (requires a new boundary, scope rules, and product decision).
- Discovery Trails.
- Local events.
- Community tips/photos/reviews.
- User submissions and moderation.
- Collections.
- Visited/recently viewed.
- Offline caching.
- Accessibility metadata beyond provider availability.
- Exploration challenges.
- Surprise Me.
- Mood/purpose discovery.
- Newly added places.
- Local Favorites.
- Expanded editorial content.
- Saved filters.
