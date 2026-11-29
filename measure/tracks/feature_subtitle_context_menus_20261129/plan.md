# "Search subtitles" context menus — Plan

Spec: `spec.md`.

## Phase 1 — Server: episode and collection subtitle search

- [ ] Task: Write the failing route tests for `POST /api/subtitles/episode/:episodeId/search` and
  `POST /api/subtitles/collection/:collectionId/search` (happy paths, bad id, collection only
  searches movies with files).
- [ ] Task: Implement both routes (shared `onEpisodeImported`/`onMovieImported` automation) and
  typecheck the server.
- [ ] Task: Measure — User Manual Verification 'Phase 1': run the new subtitle route suite.

## Phase 2 — SPA: API methods and context menus

- [ ] Task: Add `searchEpisodeSubtitles` / `searchCollectionSubtitles` (+ routeMap entries).
- [ ] Task: Wire the context menus: movie overview cards, collection cards + collection detail menu,
  series header/season row `⋯` and right-click, episode row right-click, with toasts and badge
  refreshes.
- [ ] Task: Measure — User Manual Verification 'Phase 2': extend the collection-card test, run the
  touched SPA suites, typecheck and build.

## Phase 3 — Ship live, verify, close

- [ ] Task: Reload the engine at an idle slot, verify both new routes live (404/422 probes), rebuild
  the SPA, record results and archive.
