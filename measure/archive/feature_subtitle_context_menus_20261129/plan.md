# "Search subtitles" context menus — Plan

Spec: `spec.md`.

## Phase 1 — Server: episode and collection subtitle search

- [x] Task: Write the failing route tests for `POST /api/subtitles/episode/:episodeId/search` and
  `POST /api/subtitles/collection/:collectionId/search` (happy paths, bad id, collection only
  searches movies with files). — ebf025a0
- [x] Task: Implement both routes (shared `onEpisodeImported`/`onMovieImported` automation) and
  typecheck the server. — ebf025a0
- [x] Task: Measure — User Manual Verification 'Phase 1': run the new subtitle route suite. Evidence: `subtitleRoutes.searchTargets` 4/4, server tsc
  clean. — ebf025a0

## Phase 2 — SPA: API methods and context menus

- [x] Task: Add `searchEpisodeSubtitles` / `searchCollectionSubtitles` (+ routeMap entries). — ebf025a0
- [x] Task: Wire the context menus: movie overview cards, collection cards + collection detail menu,
  series header/season row `⋯` and right-click, episode row right-click, with toasts and badge
  refreshes. — ebf025a0
- [x] Task: Measure — User Manual Verification 'Phase 2': extend the collection-card test, run the
  touched SPA suites, typecheck and build. Evidence: collection card test extended, 69/69 across
  the 7 affected suites, tsc clean, SPA built. — ebf025a0

## Phase 3 — Ship live, verify, close

- [x] Task: Reload the engine at an idle slot, verify both new routes live (404/422 probes), rebuild
  the SPA, record results and archive. Evidence: engine reloaded (health 200), then
  `POST /api/subtitles/episode/abc/search` → 422 and `POST /api/subtitles/collection/0/search` → 422
  prove both routes are registered (they 404 when absent); SPA rebuilt and committed. — ebf025a0
