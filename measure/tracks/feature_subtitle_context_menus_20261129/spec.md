# Spec — "Search subtitles" context menus on movies, collections, series, seasons and episodes

## Owner request (2026-11-29)

> *"I also want a context menu for 'Search subtitles' for missing and/or incorrect subtitles -- on
> movies, collections, series, seasons, and episode."*

The subtitle automation already searched on movie/series/season level from detail pages
(`POST /api/subtitles/movie/:id/search`, `/series/:id/search`, `/series/:id/season/:n/search`), and
the SPA had flat buttons for movie and season. There was no right-click/context-menu surface, no
single-episode search endpoint, and no collection-wide search.

## Delivered

- **Server**: `POST /api/subtitles/episode/:episodeId/search` (404 unknown episode, 422 bad id) and
  `POST /api/subtitles/collection/:collectionId/search` (404 unknown collection; searches every
  movie in the collection that has a file, returns `moviesSearched`/`subtitlesDownloaded`).
- **SPA API**: `subtitleApi.searchEpisodeSubtitles`, `subtitleApi.searchCollectionSubtitles`.
- **Context menus**:
  - Movie cards in the library overview — right-click: *Search subtitles*, *Open movie*,
    *Search releases…*.
  - Collection cards — right-click: *Search subtitles* (collection-wide, via the collection grid
    handler with a toast) alongside Request missing parts / Open / Monitor / Edit / Delete.
  - Collection detail header `⋯`: *Search subtitles*.
  - Series detail header `⋯`: *Search subtitles (all episodes)*; season rows — `⋯` menu and
    right-click: *Search subtitles*; episode rows — right-click: *Search subtitles*.
- Every search uses the same server subtitle automation run (`onMovieImported`/`onEpisodeImported`),
  so "missing or incorrect" coverage is handled by that automation's existing language detection.
- Each action reports the server's message in a toast and refreshes the season/episode subtitle
  badges where the page already loads them.

## Acceptance

- Server route tests: episode search happy path + bad id; collection search searches only movies
  with files and reports the counts.
- SPA tests: collection card context menu offers *Search subtitles* and calls the handler; existing
  collection/movie/series suites stay green.
- `npx tsc` both projects, `vite build`, and the SPA touched suites clean.
- Live: engine reloaded with the two new routes; episode/collection endpoints answer; SPA rebuilt.
