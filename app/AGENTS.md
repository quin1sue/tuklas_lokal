# AGENTS.md — Flutter app

Read the root [`../AGENTS.md`](../AGENTS.md) first. This file adds client-specific rules.
If the two conflict, the root file's scope and security rules win.

## Stack and current state
- Flutter 3.47.x / Dart 3.13.x, Android-first. Package name `tuklas_lokal`, application id
  `ph.tuklaslokal.app`.
- No state-management, HTTP, location, map, or storage package has been chosen yet. Every one of
  those is a deliberate `Pending` decision — do not add a package because it is popular.
- The app is still the default counter scaffold (`lib/main.dart`, `test/widget_test.dart`). The real
  shell arrives in a vertical slice.

Current dependencies: `flutter`, `cupertino_icons`; dev: `flutter_test`, `flutter_lints`. Adding
`http`/`dio`, `flutter_riverpod`/`provider`, `go_router`, `geolocator`, `flutter_map`,
`shared_preferences`, `image_picker`, etc. requires a stated reason, an explanation of the
alternative, and the developer's approval in that slice.

## Responsibility boundary
Flutter owns **presentation and device integration**: UI, navigation, user input, permissions and
coordinates, map rendering and markers, result display, local preferences/favorites/comparison,
loading–empty–error–retry–permission states, and client-side validation for UX.

Flutter does **not** own: place data retrieval, provider queries, scope decisions, ranking, matching,
AI calls, or any secret. All place and AI data comes from our FastAPI backend.

### Hard prohibition
Never call Geoapify Places, Geoapify Geocoding, Geoapify Place Details, or any AI provider from the
Flutter app. Never embed a private Geoapify or AI credential in code, assets, `--dart-define`, the
manifest, or Gradle files. Ever.

The one allowed direct external call is **map tiles** (see below).

## Backend-first data integration
- Every feature talks to our backend through a single API client module; widgets never construct
  URLs or call HTTP directly.
- Consume the backend's app-owned contracts, not Geoapify's GeoJSON. If the UI needs a field the
  backend does not return, change the backend contract in that slice — do not reach past it.
- Base URL comes from configuration (`--dart-define`, e.g. `BACKEND_BASE_URL`), defaulting to the
  emulator host `http://10.0.2.2:8000` for local development. Never hardcode a production host.
- Map backend error `code` values to typed client errors; keep one error type per failure family, not
  a stringly-typed catch-all.

## Suggested structure (create folders only as slices need them)
```
lib/
  app/            # bootstrap, theme, router
  core/           # config, api client, error types, shared widgets
  features/
    discover/     # UI + state + models for nearby/search/category
    place_details/
    identify/     # scanner
    compare/
    favorites/
    preferences/
```
Inside a feature: `presentation/` (widgets), `data/` (repository + DTOs), and a state holder. Keep
models close to the feature that uses them; promote to `core/` only on real reuse.

## UI and presentation
- Widgets render state; they do not fetch. Give each screen an explicit state object or sealed state
  (initial / loading / data / empty / error / permission-denied) rather than booleans like
  `isLoading` + `hasError` that can contradict each other.
- Reusable widgets for loading, error-with-retry, and empty-with-explanation; no duplicated
  ad-hoc spinners per screen.
- Keep business rules (what "in scope" means, how candidates are ranked) out of widgets.
- Nullable provider data is normal: render "Not available", never a fabricated or zeroed value.
- All user-facing strings should be easy to find (a single strings file is enough; full i18n is
  post-MVP).

## State management
Start with the simplest thing the slice needs: `StatefulWidget` + a small controller for one screen,
or `ChangeNotifier`/`ValueNotifier` for shared state. Escalate to a package (e.g. Riverpod) only when
cross-feature shared state genuinely appears, and record the choice in `docs/DECISIONS.md`. Do not
introduce a framework in the same slice as a new feature; keep those changes separable.

## API client
- One thin wrapper over the chosen HTTP package: base URL, JSON encode/decode, timeouts, and error
  mapping. Provider-specific behaviour never lives here — only our backend's API.
- Set explicit timeouts; cancel or ignore stale responses when a new search supersedes an old one.
- Debounce text search; do not fire a request per keystroke.
- Parse with explicit `fromJson` factories that tolerate missing fields; never `as` cast a nullable
  provider field into a non-null model field.

## Models and serialization
- Plain immutable Dart classes with `fromJson`/`toJson`, one per API shape. Hand-written is fine.
- Reject unknown shapes with a caught `FormatException` → user-facing "unexpected response" error,
  not a crash.
- Keep provider identifiers opaque (`providerPlaceId`) — never parse or construct them.
- No codegen unless the model count becomes genuinely unwieldy and the developer agrees.

## Local persistence
- Device-only: interests, favorites, comparison selections. Nothing syncs.
- Use the lightest adequate mechanism (`shared_preferences` for small key/value). Do not add a
  database for MVP.
- Store only app-owned data plus opaque provider ids; treat stored provider fields as possibly stale
  and refresh from the backend when shown.
- Handle a corrupt/missing store by falling back to defaults, never crashing.

## Device location and permissions
- Foreground location only. Never request background location.
- Request permission at the moment a feature needs it, with an in-context explanation first.
- Handle all permission outcomes: granted, denied, denied-forever, services disabled, timeout.
- **Every** location-dependent flow has a fallback: pick a supported Tagaytay area as the origin.
- Send coordinates to our backend; do not log them, and do not persist precise coordinates longer
  than the interaction needs.

## Map rendering and the public tile key
- Map tiles are fetched directly by the client. That is the single documented exception to
  backend-first data access.
- The tile key is **public**: it ships in the APK and can be extracted. Use a *separate* Geoapify
  key, supply it via `--dart-define` (never commit it), and assume it is not secret.
- Geoapify's documented restrictions are IP / HTTP referrer / allowed origin — there is no
  documented Android package restriction, so do not claim the key is bound to the app.
- Show required attribution on and near the map: "Powered by Geoapify" (Free plan),
  "© OpenStreetMap contributors", and "© OpenMapTiles" for non-`osm-carto` styles.
- Markers come from backend results; the map never searches the provider itself.

## Error, loading, empty states
Every data screen must handle: initial, loading, success, empty-in-scope, out-of-scope, network
failure, backend unavailable, provider failure, timeout, quota/rate limit, permission denied, and
unexpected response. Show a retry affordance wherever retrying can help, and never block the UI
thread with image work.

## Testing
- `flutter test` for widget/unit tests of models, comparison logic, ranking display, and each screen
  state (loading/error/empty/permission-denied).
- Mock the API client in tests; no live backend or network in the default suite.
- Keep the existing widget test meaningful or replace it in the slice that replaces the shell.
- Run `flutter analyze` after changes; report actual output.

## Accessibility and UX
- Legible type sizes, adequate contrast, semantic labels for icon-only buttons, ≥48dp tap targets.
- Do not convey status only through color.
- Announce long-running work with progress, and give an honest, plainly worded error.
- Explicitly state the supported area (Tagaytay City) where results or scope could confuse.

## Code style and dependencies
- `flutter_lints` as configured; no suppressed lints without a stated reason.
- `const` constructors where possible; small widgets; no 500-line build methods.
- Do not add a package that duplicates existing capability; prefer the Flutter SDK.
- Record each new dependency's purpose in `docs/TECH_STACK.md` when added.

## Change discipline
- Do not regenerate platform folders or run `flutter create` over the project.
- Do not touch backend code in a Flutter slice.
- Keep app identity (`tuklas_lokal`, `ph.tuklaslokal.app`) stable; changing it invalidates keys and
  manifests.

## Workflow and mentoring
Follow the root vertical-slice workflow. Before coding: state the screen, its states, the exact
backend contract it consumes, and how permission/scope fallbacks behave. After coding: report files
changed, commands run with real output, known limitations, and the next slice. Explain why a state
model, a package, or a widget split was chosen — the developer must be able to defend it.
