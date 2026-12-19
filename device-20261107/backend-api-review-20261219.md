# Mediarr backend API review — TV-first (2026-12-19)

Read-only review. I inspected `server/src/api/routes/*.ts`, `server/src/api/createApiServer.ts`,
`server/src/api/routeMap.ts`, `clients/mediarr-client/lib/**` (the owner's only interface), `app/src/**`
(secondary SPA), and read `/config/mediarr.db` read-only for counts. I did not start servers, run
builds/tests, or modify backend code.

## 0. Scope, method, headline numbers

- **Framework:** Fastify. Every route module self-registers in
  `server/src/api/createApiServer.ts` (main registration block at `createApiServer.ts:176-244`). There
  is no central route table in production; `server/src/api/routeMap.ts` is a hand-maintained canonical
  list used only by a parity test.
- **Endpoint count: 323 production `/api/*` endpoints** (324 `/api` registrations = 323 production + one
  `NODE_ENV=test`-only route, plus `/reports/features.html`). An optional **Jellyfin compatibility
  server adds 51 routes on a separate port** (`createJellyfinServer.ts`), not part of the `/api`
  contract and not used by the Flutter client.
- **TV reach:** the Flutter client statically calls **74 distinct backend method+path pairs** (out of
  323; ~23%). Another 54 paths are shared with the SPA; 20 are TV-only. **41 registered endpoints
  (including the report page and the test-only route) are referenced by neither client** — 39 of the
  323 production `/api` routes.
- **SPA reach:** the React app references ~264 route paths (path-level, includes declarations that may
  not be called by a live page).
- **Route map is stale:** `server/src/api/routeMap.ts` has 233 entries / 190 unique paths, missing
  adult, YouTube, music, client-errors, and others. `tests/api-route-map.test.ts:132` asserts exact
  runtime parity, so that test cannot be passing against current route registration.
- **Auth: none on the main API.** The settings model has `security.authenticationRequired`,
  `authenticationMethod`, and `apiKey` (`AppSettingsRepository.ts:48-50`, defaults `false`/`null` at
  `:158-160`), but nothing in `server/src/api` or `main.ts` reads them. The server binds `API_HOST`
  (default `0.0.0.0`) at `main.ts:73-74`. Every route below is reachable by anything on the LAN.
- **TV usage notation used in the tables:** **TV** = called from the TV client (method+path verified);
  **TV\*** = a method exists in `api_client.dart` but no screen calls it (listed in §3); **SPA** =
  path referenced by `app/src` (path-level; a different method on the same path may not be used);
  **—** = neither.

---

## 1. Endpoint inventory

Source modules are named under each table. "State" = Real (wired to SQLite/services and does what it
says), Partial, Stub, or Unsafe (real but leaks secrets/unauthenticated).

### 1.1 Library — movies, series, episodes, search, imports, images (56)

Source: `movieRoutes.ts`, `seriesRoutes.ts`, `mediaRoutes.ts`, `libraryRoutes.ts`,
`librarySearchRoutes.ts`, `calendarRoutes.ts`, `dashboardRoutes.ts`, `importRoutes.ts`,
`metadataRoutes.ts`, `episodeThumbnailRoutes.ts`, `imageRoutes.ts`.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/movies` | List movies (filters/pagination) | Real | TV, SPA |
| `GET /api/movies/missing` | Monitored movies with no file (`path: null`) | Real | SPA |
| `GET /api/movies/:id/similar` | TMDB similar titles with in-library flags | Real (needs metadata provider) | TV, SPA |
| `GET /api/movies/:id` | Movie detail: variants, playback state, subtitle availability, collection | Real | TV, SPA |
| `PUT /api/movies/:id` | Edit metadata/settings; `path` is writable without root check | Real (unsafe validation) | TV, SPA |
| `GET /api/movies/:id/tmdb-collection` | Detect TMDB collection for this movie | Real | SPA |
| `POST /api/movies/:id/search` | Release search for this movie | Real | SPA |
| `PATCH /api/movies/:id/monitored` | Monitor/unmonitor one movie | Real | SPA |
| `DELETE /api/movies/:id` | Delete movie record; optional `?deleteFiles=true` (`movieRoutes.ts:568,577,582`) | Real | TV, SPA |
| `POST /api/movies/:id/rescan` | Relink files in the movie folder as variants | Real | SPA |
| `PUT /api/movies/bulk` | Bulk monitor/profile/path/tag changes | Real | SPA |
| `GET /api/movies/root-folders` | Distinct root folders already used by movies | Real | SPA |
| `POST /api/movies/organize/preview` | Preview rename/organize changes | Real | SPA |
| `PUT /api/movies/organize/apply` | Apply rename/organize | Real | SPA |
| `POST /api/movies/import/scan` | Scan a folder for importable movies | Real | SPA |
| `POST /api/movies/import/apply` | Apply movie import | Real | SPA |
| `GET /api/series` | List series with counts | Real | TV, SPA |
| `GET /api/episodes/missing` | Monitored episodes with no file (`path: null`) | Real | SPA |
| `GET /api/series/:id/similar` | TMDB similar series with availability | Real | TV, SPA |
| `POST /api/series/:id/seasons/:seasonNumber/request` | Monitor a season and queue auto-search | Real | TV, SPA |
| `POST /api/series/:id/request-missing-seasons` | Monitor missing seasons and queue search | Real | TV, SPA |
| `GET /api/series/:id` | Series detail with seasons/episodes and file state | Real | TV, SPA |
| `POST /api/series/:id/search` | Release search for series/season/episode | Real | SPA |
| `PATCH /api/series/:id/monitored` | Monitor/unmonitor a series | Real | SPA |
| `PATCH /api/episodes/:id` | Monitor/unmonitor one episode | Real | SPA |
| `POST /api/series/:id/episodes/reindex-by-filename` | Reindex episode numbering from filenames | Real | — |
| `DELETE /api/series/:id` | Delete series; optional `?deleteFiles=true` (`seriesRoutes.ts:961,970,975`) | Real | TV, SPA |
| `POST /api/series/:id/rescan` | Refetch metadata, upsert seasons/episodes, relink files | Real | SPA |
| `PUT /api/series/bulk` | Bulk series edits | Real | SPA |
| `PUT /api/series/:id/monitoring` | Set monitoring flags for a series | Real | SPA |
| `PUT /api/series/bulk/monitoring` | Bulk monitoring flags | Real | SPA |
| `PATCH /api/series/:seriesId/seasons/:seasonNumber/monitoring` | Monitor/unmonitor one season | Real | SPA |
| `POST /api/series/organize/preview` | Preview series organize | Real | SPA |
| `PUT /api/series/organize/apply` | Apply series organize | Real | SPA |
| `POST /api/series/import/scan` | Scan a folder for importable series | Real | SPA |
| `POST /api/series/import/apply` | Apply series import | Real | SPA |
| `GET /api/media/library` | Unified movie/series/episode library feed (TV home rows) | Real | TV |
| `GET /api/media/wanted` | Combined missing movies/episodes, priority-ranked | Real (returns empty if services absent) | SPA |
| `POST /api/media/search` | Metadata (TMDB/TVDB) search | Real | SPA |
| `GET /api/search` | Unified metadata search; TV client method exists but no screen calls it | Real | TV\*, SPA |
| `POST /api/wanted/search-all` | Background auto-search of all wanted | Real (fire-and-forget) | SPA |
| `POST /api/media/:id/auto-search` | Auto-search+best-release for movie/episode/series | Real | SPA |
| `POST /api/media` | Create movie/series record (TV uses this for "request movie") | Real | TV, SPA |
| `POST /api/wanted` | Create a wanted record without a library path | Real | SPA |
| `GET /api/library/search` | Server-side library search over movie/series/episode | Real | TV |
| `POST /api/library/scan` | Full library scan using configured roots | Real | — |
| `GET /api/calendar` | Calendar items for a date range | Real | SPA |
| `GET /api/dashboard/disk-space` | Free/used for movie + TV roots only | Real (limited roots) | SPA |
| `GET /api/dashboard/upcoming` | Upcoming episodes/movies (week or month) | Real | TV, SPA |
| `POST /api/import/scan` | Scan folder and match metadata candidates | Real | SPA |
| `POST /api/import/search` | Title search for import matching | Real | SPA |
| `POST /api/import/backfill-posters` | Fill missing movie posters | Real | — |
| `POST /api/metadata/refresh` | Refresh all metadata | Real | — |
| `GET /api/episodes/:id/thumbnail` | Cached episode still (404 = placeholder) | Real | TV |
| `GET /api/episodes/thumbnails/status` | Directory + count of cached episode stills | Real (shallow) | — |
| `GET /api/images/proxy` | Image proxy, domain-allowlisted to TMDB/TVDB | Real (TV uses it for artwork) | TV |

### 1.2 Playback, progress, sessions, events (19)

Source: `playbackRoutes.ts` (18), `eventsRoutes.ts` (1); `/api/stream` is under playback.
`GET /api/events/stream` is the SSE stream used by the SPA; TV's `streamEvents()` method is unused.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/stream/:id?type=movie\|episode` | Byte-range video stream from disk | Real | TV |
| `GET /api/playback/:id?type=...` | Playback manifest: stream URL, metadata, subtitles, resume | Real | TV |
| `GET /api/playback/continue-watching` | Continue-watching row | Real | TV, SPA |
| `GET /api/playback/next-up` | Partially watched series + next episode | Real | TV, SPA |
| `GET /api/subtitles/priority-coverage` | Subtitle coverage by viewing-priority bucket | Real | TV, SPA |
| `POST /api/subtitles/normalize-script` | Normalize subtitle script (zh variant conversion) | Real | — |
| `GET /api/subtitles/wanted/status` | Wanted-subtitle queue status | Real | — |
| `POST /api/subtitles/priority-wanted` | Queue wanted subtitles by priority | Real | — |
| `POST /api/subtitles/coverage-snapshot` | Snapshot coverage (automation receipt) | Real | — |
| `GET /api/subtitles/coverage-receipts` | Read coverage receipts | Real | — |
| `GET /api/subtitles/audit` | Subtitle audit report | Real | — |
| `POST /api/playback/series/:id/watched` | Mark all downloaded episodes of a series watched/unwatched | Real | TV |
| `POST /api/playback/season/:id/watched` | Mark a season watched/unwatched | Real | TV |
| `POST /api/playback/:id/watched?type=` | Mark a movie/episode watched/unwatched | Real | TV |
| `GET /api/playback/session` | Read in-memory session registry | Real (ephemeral by design) | — |
| `POST /api/playback/session` | Send playing/paused/stop session state | Real (in-memory) | TV |
| `POST /api/playback/progress` | Persist resume position/duration, mark watched | Real | TV |
| `GET /api/playback/subtitles/:trackId` | Fetch subtitle track content by track id | Real | TV (via manifest URL) |
| `GET /api/events/stream` | SSE: torrent stats, activity, health, commands | Real | TV\*, SPA |

### 1.3 Subtitles (43)

Source: `subtitleRoutes.ts`.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/subtitles/movie/:id/variants` | Per-file subtitle inventory for a movie | Real | TV, SPA |
| `GET /api/subtitles/episode/:id/variants` | Per-file subtitle inventory for an episode | Real | TV\*, SPA |
| `POST /api/subtitles/search` | Manual provider search for a movie/episode/variant | Real | TV, SPA |
| `POST /api/subtitles/download` | Download a chosen candidate | Real | TV, SPA |
| `POST /api/subtitles/upload` | Multipart subtitle upload | Real | SPA |
| `PUT /api/subtitles/movies/bulk` | Set `languageProfileId` on many movies | Real (target profile API missing) | SPA |
| `GET /api/subtitles/providers` | Provider list + credentials + availability | Real / **Unsafe** (returns API keys) | SPA |
| `GET /api/subtitles/providers/:id` | One provider config | Real / Unsafe | SPA |
| `PUT /api/subtitles/providers/:id` | Set/clear provider API key | Real | SPA |
| `POST /api/subtitles/providers/:id/test` | Live provider search test | Real | SPA |
| `POST /api/subtitles/providers/:id/reset` | Clear provider key | Real | SPA |
| `GET /api/subtitles/wanted/series` | Missing-subtitle series/episodes, paged | Real | SPA |
| `GET /api/subtitles/wanted/movies` | Missing-subtitle movies, paged | Real | SPA |
| `GET /api/subtitles/wanted/count` | Wanted subtitle count | Real | SPA |
| `POST /api/subtitles/wanted/series/search` | Search wanted series | Real | SPA |
| `POST /api/subtitles/wanted/movies/search` | Search wanted movies | Real | SPA |
| `POST /api/subtitles/wanted/series/:id/search` | Search one wanted series | Real | SPA |
| `POST /api/subtitles/wanted/movies/:id/search` | Search one wanted movie | Real | SPA |
| `GET /api/subtitles/sync/status` | Embedded-subtitle sync state | Real | — |
| `GET /api/subtitles/extraction/status` | Embedded-subtitle extraction state | Real | — |
| `GET /api/subtitles/coverage` | Coverage summary | Real | TV, SPA |
| `GET /api/subtitles/history` | Subtitle download history | Real | SPA |
| `DELETE /api/subtitles/history` | Clear subtitle history | Real | SPA |
| `GET /api/subtitles/history/stats` | Subtitle history aggregate stats | Real | SPA |
| `GET /api/subtitles/blacklist/series` | Subtitle blacklist (series) | **Stub** (in-memory, never populated) | SPA |
| `GET /api/subtitles/blacklist/movies` | Subtitle blacklist (movies) | **Stub** | SPA |
| `DELETE /api/subtitles/blacklist/:id` | Remove one blacklist entry | **Stub** (returns 0) | SPA |
| `DELETE /api/subtitles/blacklist/series` | Clear series blacklist | **Stub** | SPA |
| `DELETE /api/subtitles/blacklist/movies` | Clear movie blacklist | **Stub** | SPA |
| `GET /api/subtitles/series/:id/variants` | Variant inventory for a whole series | Real | SPA |
| `GET /api/subtitles/episodes/:id` | Subtitle detail for an episode | Real | SPA |
| `DELETE /api/subtitles/:id` | Delete a subtitle record/file | Real | SPA |
| `POST /api/subtitles/movie/:id/sync` | Sync embedded subtitles for a movie | Real | SPA |
| `POST /api/subtitles/movie/:id/scan` | Scan sidecars/embedded subtitles | Real | SPA |
| `POST /api/subtitles/movie/:id/match-sidecars` | Match sidecar subtitle files | Real | SPA |
| `POST /api/subtitles/movie/:id/search` | Subtitle automation for a movie | Real | TV, SPA |
| `POST /api/subtitles/episode/:episodeId/search` | Subtitle automation for an episode | Real | TV, SPA |
| `POST /api/subtitles/collection/:collectionId/search` | Subtitle automation for a collection | Real | TV, SPA |
| `POST /api/subtitles/series/:id/sync` | Sync embedded subtitles for series | Real | SPA |
| `POST /api/subtitles/series/:id/scan` | Scan series subtitles | Real | SPA |
| `POST /api/subtitles/series/:id/match-sidecars` | Match series sidecars | Real | SPA |
| `POST /api/subtitles/series/:id/search` | Subtitle automation for series | Real | TV, SPA |
| `POST /api/subtitles/series/:id/season/:season/search` | Subtitle automation for a season | Real | TV, SPA |

### 1.4 Downloads, torrents, releases, download client (15)

Source: `torrentRoutes.ts` (10), `releaseRoutes.ts` (3), `downloadClientRoutes.ts` (2).

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/torrents` | Paginated torrent status | Real | TV\*, SPA |
| `GET /api/torrents/:infoHash` | One torrent's status | Real | SPA |
| `POST /api/torrents` | Add magnet/torrent file | Real | SPA |
| `PATCH /api/torrents/:infoHash/pause` | Pause | Real | TV\*, SPA |
| `PATCH /api/torrents/:infoHash/resume` | Resume | Real | TV\*, SPA |
| `DELETE /api/torrents/:infoHash` | Remove torrent; `deleteData` defaults to **true** (`torrentRoutes.ts:191`) | Real (dangerous default) | TV\*, SPA |
| `PATCH /api/torrents/:infoHash/priority` | Set queue priority | Real | SPA |
| `POST /api/torrents/bulk` | Pause/resume/remove/priority in bulk | Real | — |
| `POST /api/torrents/:infoHash/retry-import` | Retry a failed import | Real | SPA |
| `PATCH /api/torrents/speed-limits` | Set download/upload speed limits | Real | SPA |
| `POST /api/releases/search` | Search indexers for releases | Real | TV\*, SPA |
| `POST /api/releases/grab` | Grab a release by GUID + indexer id | Real | TV\*, SPA |
| `POST /api/releases/grab-candidate` | Grab from a full candidate object | Real | SPA |
| `GET /api/download-client` | Read built-in torrent limits (singleton) | Real (limits only; CRUD deferred) | SPA |
| `PUT /api/download-client` | Save limits and apply to engine | Real | SPA |

### 1.5 Indexers (14)

Source: `indexerRoutes.ts`.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/indexers` | All indexers **including full settings (API keys)** | Real / **Unsafe** | SPA |
| `GET /api/indexers/schema/:configContract` | Dynamic settings schema | Real | SPA |
| `POST /api/indexers` | Create indexer | Real | SPA |
| `POST /api/indexers/test` | Test unsaved indexer config | Real | SPA |
| `PUT /api/indexers/:id` | Update indexer | Real | SPA |
| `DELETE /api/indexers/:id` | Delete indexer | Real | SPA |
| `POST /api/indexers/:id/test` | Test saved indexer | Real | SPA |
| `POST /api/indexers/:id/clone` | Clone indexer | Real | SPA |
| `GET /api/indexers/:id/health` | Health snapshot for one indexer | Real | SPA |
| `GET /api/indexers/catalog` | Bundled indexer catalog | Real | SPA |
| `POST /api/indexers/catalog/:id/add` | Add catalog indexer (apiKey) | Real | SPA |
| `POST /api/indexers/catalog/reload` | Reload catalog cache | Real | — |
| `GET /api/indexers/detect` | Discover Prowlarr/Jackett-style services on LAN | Real (network probe) | SPA |
| `POST /api/indexers/import-from/:type` | Import indexers from Prowlarr/Jackett | Real | SPA |

### 1.6 Collections, import lists, custom formats, filters, quality profiles, blocklist (43)

Source: `collectionRoutes.ts` (8), `importListRoutes.ts` (10), `customFormatRoutes.ts` (7),
`filterRoutes.ts` (8, registered dynamically for `/api/filters` and `/api/filters/custom`),
`qualityProfileRoutes.ts` (6), `blocklistRoutes.ts` (4).

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/collections` | List collections | Real | TV, SPA |
| `POST /api/collections` | Create collection | Real | SPA |
| `GET /api/collections/:id` | Collection detail with movies | Real | TV, SPA |
| `PUT /api/collections/:id` | Update collection | Real | SPA |
| `DELETE /api/collections/:id` | Delete collection | Real | SPA |
| `POST /api/collections/:id/search` | Request missing movies from a collection (monitor + search) | Real | TV, SPA |
| `POST /api/collections/:id/sync` | Sync collection movies from TMDB | Real | SPA |
| `POST /api/collections/backfill` | Batch-detect/link collections for existing library | Real | — |
| `GET /api/import-lists` | List import lists | Real | SPA |
| `GET /api/import-lists/:id` | One import list | Real | SPA |
| `POST /api/import-lists` | Create import list | Real | SPA |
| `PUT /api/import-lists/:id` | Update import list | Real | SPA |
| `DELETE /api/import-lists/:id` | Delete import list | Real | SPA |
| `POST /api/import-lists/:id/sync` | Sync list now | Real | SPA |
| `GET /api/import-lists/providers` | Provider types | Real | SPA |
| `GET /api/import-lists/exclusions` | Exclusion list | Real | SPA |
| `POST /api/import-lists/exclusions` | Add exclusion | Real | SPA |
| `DELETE /api/import-lists/exclusions/:id` | Remove exclusion | Real | SPA |
| `GET /api/custom-formats` | List custom formats | Real | SPA |
| `GET /api/custom-formats/:id` | Detail | Real | SPA |
| `POST /api/custom-formats` | Create | Real | SPA |
| `PUT /api/custom-formats/:id` | Update | Real | SPA |
| `DELETE /api/custom-formats/:id` | Delete | Real | SPA |
| `POST /api/custom-formats/:id/test` | Test against a release title | Real | SPA |
| `GET /api/custom-formats/schema` | Format schema | Real | SPA |
| `GET /api/filters` | List series-indexer filters | Real | SPA |
| `POST /api/filters` | Create series-indexer filter | Real | SPA |
| `PUT /api/filters/:id` | Update filter | Real | SPA |
| `DELETE /api/filters/:id` | Delete filter | Real | SPA |
| `GET /api/filters/custom` | List custom filters | Real | SPA |
| `POST /api/filters/custom` | Create custom filter | Real | SPA |
| `PUT /api/filters/custom/:id` | Update custom filter | Real | SPA |
| `DELETE /api/filters/custom/:id` | Delete custom filter | Real | SPA |
| `GET /api/quality-profiles` | List profiles | Real | SPA |
| `GET /api/quality-profiles/:id` | Detail | Real | SPA |
| `GET /api/quality-definitions` | Static quality definitions (seed data) | Real (static by design) | — |
| `POST /api/quality-profiles` | Create | Real | SPA |
| `PUT /api/quality-profiles/:id` | Update | Real | SPA |
| `DELETE /api/quality-profiles/:id` | Delete | Real | SPA |
| `GET /api/blocklist` | Blocked releases, paged | Real | SPA |
| `DELETE /api/blocklist/remove` | Remove by id list | Real | SPA |
| `DELETE /api/blocklist/clear` | Clear all | Real | SPA |
| `DELETE /api/blocklist/:id` | Remove one | Real | — |

(Count: 8+10+7+8+6+4 = 43.)

### 1.7 YouTube (26)

Source: `youtubeRoutes.ts`.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/youtube/subscriptions` | List channel/playlist subscriptions | Real | SPA |
| `POST /api/youtube/subscriptions` | Add subscription (channel/playlist URL) | Real | SPA |
| `POST /api/youtube/subscriptions/:id/poll` | Poll one source now | Real | SPA |
| `POST /api/youtube/videos/:id/progress` | Persist video resume/watched state | Real | TV |
| `POST /api/youtube/automation/poll` | Poll all sources now | Real | SPA |
| `POST /api/youtube/automation/download` | Download a bounded batch | Real | — |
| `POST /api/youtube/retention/run` | Run retention now | Real | SPA |
| `POST /api/libraries/youtube/import` | Import existing archive | Real | — |
| `GET /api/youtube/retention/receipts` | Retention receipts | Real | — |
| `POST /api/youtube/retention/restore` | Restore quarantined video | Real | SPA |
| `POST /api/youtube/retention/purge` | Purge quarantined video | Real | SPA |
| `GET /api/youtube/retention/candidates` | Retention candidates | Real | SPA |
| `GET /api/youtube/retention/quarantined` | Quarantined rows | Real | SPA |
| `GET /api/youtube/latest` | Newest playable videos (podcast filter, NEW markers) | Real | TV |
| `GET /api/youtube/videos` | Library search/filter/sort/pagination | Real | TV, SPA |
| `GET /api/youtube/queue` | Queue summary + measured throughput | Real | TV, SPA |
| `GET /api/youtube/queue/videos` | Queue rows by status | Real | SPA |
| `GET /api/youtube/videos/:id/stream` | Byte-range stream | Real | TV |
| `GET /api/youtube/videos/:id/thumbnail` | Thumbnail | Real | TV |
| `POST /api/youtube/download` | Download pending batch | Real | SPA |
| `POST /api/youtube/videos/:id/retry` | Retry a FAILED video | Real | SPA |
| `POST /api/youtube/videos/:id/download` | Download one specific video | Real | SPA |
| `DELETE /api/youtube/videos/:id` | Retire a queue row/tombstone | Real | SPA |
| `DELETE /api/youtube/videos/:id/file` | Delete downloaded file + thumbnail | Real | SPA |
| `PATCH /api/youtube/subscriptions/:id` | Enable/title/podcast options | Real | SPA |
| `DELETE /api/youtube/subscriptions/:id` | Remove source and retire queue rows | Real | SPA |

### 1.8 Music (14)

Source: `musicRoutes.ts`.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `POST /api/music/tracks/:id/skip` | Record skip/early-skip (feeds discovery) | Real | TV, SPA |
| `POST /api/music/tracks/:id/progress` | Persist listen position/play count | Real | TV |
| `GET /api/music/tracks/:id/stream` | Byte-range audio stream | Real | TV, SPA |
| `GET /api/music/albums/:id/artwork` | Album art (folder/embedded cache) | Real | TV, SPA |
| `GET /api/music/artists` | Artists with album/track counts | Real | TV, SPA |
| `GET /api/music/albums` | Albums (artist/recent filters) | Real | TV, SPA |
| `GET /api/music/albums/:id` | Album detail with tracks | Real | TV, SPA |
| `GET /api/music/tracks` | Track search/filter/pagination | Real | TV, SPA |
| `DELETE /api/music/tracks/:id` | Delete a track record and file | Real | SPA |
| `GET /api/music/listening-profile` | Aggregated listening profile | Real | SPA |
| `GET /api/music/receipts` | Ingest receipts + summary | Real | SPA |
| `POST /api/music/tag` | Tag one staged file with beets | Real | — |
| `POST /api/music/ingest` | Ingest one YouTube video as audio | Real | SPA |
| `POST /api/music/scan` | Scan music library (dry-run default) | Real | SPA |

### 1.9 Adult (21)

Source: `adultLibraryRoutes.ts`.

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/libraries` | All library rows | Real | SPA |
| `GET /api/adult/items` | Adult library search/tag/review filter/paging | Real | TV, SPA |
| `GET /api/adult/tags` | Distinct tags with counts | Real | TV, SPA |
| `GET /api/adult/series` | Series shelves with counts | Real | TV, SPA |
| `GET /api/adult/items/:id/stream` | Byte-range stream | Real | TV, SPA |
| `POST /api/adult/items/:id/progress` | Progress/watched state | Real | TV, SPA |
| `GET /api/adult/items/:id/thumbnail` | Cached still | Real | TV |
| `POST /api/adult/thumbnails/generate` | Bounded thumbnail batch | Real | — |
| `GET /api/adult/automation/quarantine` | Quarantine entries | Real | — |
| `POST /api/adult/automation/quarantine` | Move watched+aged items to quarantine (dry-run default) | Real | — |
| `GET /api/adult/decisions` | Watched-but-undecided keep/delete prompts | Real | TV, SPA |
| `POST /api/adult/items/:id/decision` | Durable keep/delete decision | Real | TV, SPA |
| `POST /api/adult/automation/quarantine/restore` | Restore quarantine | Real | — |
| `POST /api/adult/automation/quarantine/purge` | Purge quarantine | Real | — |
| `GET /api/adult/automation/list` | Automation snapshot | Real | — |
| `GET /api/adult/automation/retention-candidates` | Retention proposals | Real | — |
| `POST /api/adult/automation/receipt` | Write discovery receipt | Real | — |
| `GET /api/adult/automation/receipts` | Read receipts | Real | — |
| `POST /api/adult/automation/queue` | Queue a discovery pick (dry-run by default) | Real | — |
| `POST /api/adult/automation/watched/:id` | Mark watched via automation | Real | — |
| `POST /api/libraries/adult/import` | Scan/import adult library | Real | — |

### 1.10 Settings, notifications, activity, health (25)

Source: `operationsRoutes.ts` (8), `mediaSettingsRoutes.ts` (2), `proxySettingsRoutes.ts` (4),
`categorySettingsRoutes.ts` (4), `notificationRoutes.ts` (7).

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/activity` | Activity/event log with filters | Real | TV\*, SPA |
| `DELETE /api/activity` | Clear activity (filters) | Real | SPA |
| `PATCH /api/activity/:id/fail` | Mark an event failed | Real | SPA |
| `POST /api/activity/:id/retry-import` | Retry an import by activity id | Real | SPA |
| `GET /api/activity/export` | Export activity | Real | SPA |
| `GET /api/health` | Indexer health + scheduler + event-loop health | Real | SPA |
| `GET /api/settings` | **Full settings object incl. API keys, security, host** | Real / **Unsafe** | SPA |
| `PATCH /api/settings` | Partial settings update (some fields validated only) | Real / Unsafe | SPA |
| `GET /api/settings/media` | Media-management roots/naming | Real | SPA |
| `PUT /api/settings/media` | Update roots/naming | Real | SPA |
| `GET /api/settings/proxies` | Proxy list **incl. passwords** | Real / **Unsafe** | SPA |
| `POST /api/settings/proxies` | Create proxy | Real | SPA |
| `PUT /api/settings/proxies/:id` | Update proxy | Real | SPA |
| `DELETE /api/settings/proxies/:id` | Delete proxy | Real | SPA |
| `GET /api/settings/categories` | Indexer categories (seeds defaults if empty) | Real | SPA |
| `POST /api/settings/categories` | Create category | Real | SPA |
| `PUT /api/settings/categories/:id` | Update category | Real | SPA |
| `DELETE /api/settings/categories/:id` | Delete category | Real | SPA |
| `GET /api/notifications` | Notification targets (secrets masked) | Real | SPA |
| `POST /api/notifications` | Create target | Real | SPA |
| `POST /api/notifications/test` | Test a draft target | Real | SPA |
| `PUT /api/notifications/:id` | Update target (secrets preserved) | Real | SPA |
| `DELETE /api/notifications/:id` | Delete target | Real | SPA |
| `POST /api/notifications/:id/test` | Test saved target | Real | SPA |
| `GET /api/notifications/push-status` | SSE push status; **`enabled: true` hardcoded** | Partial (hardcoded) | — |

### 1.11 System, jobs, backups, logs, updates, setup, client plumbing (49)

Source: `systemRoutes.ts` (10), `schedulerRoutes.ts` (5), `statsRoutes.ts` (3), `backupRoutes.ts` (8),
`logsRoutes.ts` (6), `updatesRoutes.ts` (8), `setupRoutes.ts` (2), `clientUpdateRoutes.ts` (2),
`clientErrorRoutes.ts` (2), `filesystemRoutes.ts` (1), `testRoutes.ts` (1), `reportRoutes.ts` (1).

| Endpoint | What it exposes | State | Used |
|---|---|---|---|
| `GET /api/system/status` | Health checks, DB, disk space, deps, scheduler | Real (version/branch/Mono hardcoded, `systemRoutes.ts:329-330,362`) | TV, SPA |
| `GET /api/tasks/scheduled` | Scheduler jobs + status | Real | SPA |
| `GET /api/tasks/queued` | **Only RUNNING task executions**; no real queue | **Partial** | SPA |
| `GET /api/tasks/history` | Persisted task history | Real | SPA |
| `GET /api/tasks/history/:id` | One execution | Real | SPA |
| `POST /api/tasks/scheduled/:taskId/run` | Trigger scheduler task, await it | Real | SPA |
| `DELETE /api/tasks/queued/:taskId` | Cancel queued/running task; **always 409** | **Partial** (`systemRoutes.ts:514-522`) | SPA |
| `GET /api/system/events` | Activity events as system events | Real | SPA |
| `DELETE /api/system/events/clear` | Clear events (level/before) | Real | SPA |
| `GET /api/system/events/export` | CSV/JSON export | Real | SPA |
| `PUT /api/scheduler/:taskId/toggle` | Enable/disable job | Real | SPA |
| `GET /api/scheduler/tasks` | Scheduler jobs | Real | SPA |
| `PUT /api/scheduler/:taskId/interval` | Persist a new cron interval (only 3 tasks) | Real (limited set) | SPA |
| `POST /api/scheduler/:taskId/trigger` | Trigger job; **returns `executionId: -1`** | **Partial** (`schedulerRoutes.ts:164`) | SPA |
| `GET /api/scheduler/history` | Task execution history | Real | SPA |
| `GET /api/system/stats` | Library counts, file sizes, quality breakdown, activity counts | Real | SPA |
| `GET /api/stats/downloads` | Torrent aggregate stats | Real | SPA |
| `GET /api/stats/system` | DB size, uptime, disk space | Real | SPA |
| `GET /api/backups` | List backups | Real | SPA |
| `POST /api/backups` | Create manual backup | Real | SPA |
| `GET /api/backups/schedule` | Backup schedule | Real | SPA |
| `PATCH /api/backups/schedule` | Update schedule | Real | SPA |
| `POST /api/backups/:id/restore` | Restore DB (live, needs restart; safety backup first) | Real (risky) | SPA |
| `POST /api/backups/:id/download` | Return download URL | Real | SPA |
| `GET /api/backups/:id/file` | Download backup file | Real | SPA |
| `DELETE /api/backups/:id` | Delete backup | Real | SPA |
| `GET /api/logs/files` | List log files | **Degraded** (one virtual in-memory file) | SPA |
| `GET /api/logs/files/:filename` | Read log contents | Degraded (in-memory ring buffer) | SPA |
| `DELETE /api/logs/files/:filename` | Delete log file | Degraded (hides buffer until next log) | SPA |
| `POST /api/logs/files/:filename/clear` | Clear log | Degraded | SPA |
| `GET /api/logs/files/:filename/download` | Return raw download URL | Degraded | SPA |
| `GET /api/logs/files/:filename/raw` | Raw contents | Degraded | — |
| `GET /api/updates/current` | Current server version | Real | SPA |
| `GET /api/updates/available` | Latest known release | Real (state is in-memory until checked) | SPA |
| `GET /api/updates/history` | Update history | Real | SPA |
| `GET /api/updates/check` | Check for update | Real | SPA |
| `POST /api/updates/check` | Check for update | Real | SPA |
| `POST /api/updates/download` | Download update | Real | SPA |
| `POST /api/updates/install` | Install update | Real (risky) | SPA |
| `GET /api/updates/progress/:updateId` | Download/install progress | Real | SPA |
| `GET /api/setup/status` | Setup wizard state | Real | SPA |
| `POST /api/setup/complete` | Mark setup complete | Real | SPA |
| `GET /api/client/update` | TV APK manifest (`data:null` if unpublished) | Real | TV |
| `GET /api/client/download` | Download TV APK | Real | TV |
| `POST /api/client-errors` | Ingest TV/SPA crash/error records | Real | TV |
| `GET /api/client-errors` | Read client error log | Real | — |
| `GET /api/filesystem` | Browse any directory (permissions/badges) | Real / **Unsafe** (unrestricted root browsing) | SPA |
| `GET /reports/features.html` | Serves the static feature report | Real | — |
| `POST /api/__test__/emit-event` | Test SSE emit; registered only when `NODE_ENV=test` | Test-only | — |

### 1.12 Optional Jellyfin compatibility server (51 routes, separate port)

`createJellyfinServer.ts` mounts a Jellyfin-shaped surface used by third-party/Jellyfin clients, not by
the Flutter TV client or SPA. Route families: `/System/*`, `/Users/*`, `/UserViews`,
`/Library/*`, `/Items*`, `/Shows/*`, `/Videos/:id/stream*`, `/Audio/:id/stream*`, `/Sessions/*`,
`/DisplayPreferences/:id`, `/UserPlayedItems/:id`, `/Branding/Configuration`, `/ClientLog/Document`,
`/web`. It is enabled only with Jellyfin config (`main.ts:135-147`). `POST /Users/AuthenticateByName`
returns a static token (`mediarr-<serverId>`); I found no token validation on the other routes. Treat
this as an unauthenticated second surface if enabled.

---

## 2. Mocked, empty, placeholder or half-implemented endpoints

### 2.1 True stubs / in-memory implementations

1. **Subtitle blacklist is a module-level in-memory array that is never written.**
   `subtitleRoutes.ts:47-53` declares `subtitleBlacklistStore = { series: [], movies: [] }`. The five
   blacklist routes only read/filter it or clear it (`:1204-1270`). There is **no POST route** that adds
   an entry, and no database table named for it (checked the live DB tables; only
   `SubtitleHistory`, `WantedSubtitle`, etc.). Result: `GET` always returns an empty page,
   `DELETE /api/subtitles/blacklist/:id` always returns `deletedCount: 0`, and a restart loses
   everything (nothing was ever added). To make it real: add a `SubtitleBlacklist` table + migration,
   write rows when a download is rejected/failed, read/delete from DB, and expose a create route.
2. **`GET /api/tasks/queued` is not a queue, and `DELETE /api/tasks/queued/:taskId` can never succeed.**
   `systemRoutes.ts:400-410` returns only executions whose persisted status is `RUNNING`; there is no
   queued/paused state. The cancel route (`:514-522`) finds the running row and always throws
   `ConflictError('Running scheduler tasks cannot be cancelled')`. The sibling
   `POST /api/tasks/scheduled/:taskId/run` and `POST /api/scheduler/:taskId/trigger` execute and wait
   synchronously, and the scheduler route returns a placeholder `executionId: -1`
   (`schedulerRoutes.ts:164`). To make it real: either implement a persisted queue with cancellation, or
   remove/rename these endpoints so the UI doesn't show a cancel affordance that cannot work.
3. **Logs are an in-memory ring buffer, not files.** `LogReaderService` captures the last 2000 console
   lines (`LogReaderService.ts:44-47,81`) and exposes exactly one virtual `mediarr.log`
   (`:45,102,119,186`). `globalLogBuffer` is wired into the API deps
   (`serviceContainer.ts:646`). All six `/api/logs/files*` routes therefore operate on volatile memory;
   logs vanish on restart, and "download/raw" is a snapshot of the buffer. To make it real: persist
   structured logs to disk with rotation (or explicitly label the endpoint as a volatile tail).
4. **Hardcoded "truth" fields.**
   - `GET /api/notifications/push-status` hardcodes `enabled: true`, `transport: 'sse'`
     (`notificationRoutes.ts:310-318`) regardless of what is configured.
   - `GET /api/system/status` hardcodes `version: '1.0.0'`, `branch: 'main'` and a `Mono` dependency
     marked "Not installed" (`systemRoutes.ts:329-330,362`).
   - `WantedService.getCutoffUnmetEpisodes()` is an alias for `getMissingEpisodes()` and says "For now"
     (`WantedService.ts:29-37`). It is not exposed by a route today, but the SPA already declares
     `/api/movies/cutoff-unmet` and `/api/episodes/cutoff-unmet`, so exposing them without implementing
     the comparison would ship a fake "cutoff unmet" feature.
5. **`GET /api/notifications/push-status` aside, `GET /api/client-errors` returns empty when the file is
   missing** (`clientErrorRoutes.ts:125`) — that is honest, not a stub.
6. **Download client is a singleton limits API, not client CRUD.** `downloadClientRoutes.ts:1-8,75-145`
   only reads/writes `torrentLimits`; the route comment says "full CRUD deferred". This matches the
   built-in downloader, but it is not a generic download-client manager.

### 2.2 Endpoints the SPA/its API layer already calls but that the backend does not register

These are not "stub handlers"; they are **missing routes** that produce 404s. The SPA route map and
callers reference the following. Counts are from static extraction; each item is a real call site unless
marked "declared only".

| Method + path | SPA call sites | Effect / what it would take |
|---|---|---|
| `POST /api/library/rescan/movies` | `app/src/pages/MoviesLibraryPage.tsx:43` | "Rescan" button 404s; needs a server handler that relinks files and reports duplicates/unknowns |
| `POST /api/library/rescan/tv` | `app/src/pages/SeriesLibraryPage.tsx:45` | Same for TV |
| `DELETE /api/library/file` | `MoviesLibraryPage.tsx:63`, `SeriesLibraryPage.tsx:65` | Duplicate-file delete 404s; would need an allowlisted path-deletion handler |
| `POST /api/library/link-movie` | `MoviesLibraryPage.tsx:97` | "Add & link unknown movie" 404s after creating the wanted record |
| `GET /api/discover/movies`, `GET /api/discover/movies/search` | `app/src/lib/api/discoverApi.ts:41-55`; `ManualMatchDialog.tsx:47`; `AddExclusionModal.tsx:35` | Manual match and import-list exclusion search have no backend; `/api/search` exists, so these can proxy metadata search |
| `POST /api/movies/:id/refresh` | `app/src/lib/api/movieApi.ts:157` | Declared only in the API client; no UI caller found |
| `DELETE /api/movies/:id/files/:fileId` | `movieApi.ts:188` | Declared only; per-file deletion not exposed by server |
| `GET /api/series/root-folders` | `app/src/lib/api/seriesApi.ts:175`; `SeriesBulkEditModal.tsx:58` | Series bulk-edit dialog root picker has no server route (`/api/movies/root-folders` exists) |
| `GET /api/movies/cutoff-unmet`, `GET /api/episodes/cutoff-unmet` | `routeMap.ts:24,29`; `wantedApi.ts:68` | Declared by Wanted API; no server implementation (and the service alias is fake) |
| `GET/POST/PUT/DELETE /api/tags*`, `/api/tags/:id/details`, `/api/tags/:id/assignments` | `routeMap.ts:146-150`; `tagsApi.ts` | No server routes; tags are also used by bulk edit (`addTags`/`removeTags`) |
| `GET/POST/PUT/DELETE /api/subtitles/language-profiles` | `routeMap.ts:155-156`; components `LanguageSettingRow.tsx`, `ProfileEditorModal.tsx` | No route and **no LanguageProfile table** (the DB only has `languageProfileId` columns) |
| `POST /api/import/series`, `POST /api/import/series/bulk` | `routeMap.ts:194-195` | Declared only; the generic `/api/import/execute` route exists |

Not found in the server or SPA production code (only in tests/mocks), so not counted: `/api/custom-items`,
`/api/stream/subtitles/:id.vtt`.

### 2.3 Domains with no mock/stub endpoints found

- **Movies/series/library core, playback, torrents/releases, indexers, collections/import lists/
  custom formats/filters/quality profiles/blocklist, YouTube, music, adult, notifications, backups,
  updates, setup, client update/error ingestion** are implemented against real DB rows, real files, or
  real services. The only caveats are the hardcoded fields noted above and the safety/validation notes in
  §5.
- **Adult automation and quarantine routes are real** (dry-run defaults) but are operator-facing; the TV
  never calls them.

---

## 3. Backend capability the TV client cannot reach (and the TV UX it would unlock)

The TV client is the owner's only interface, but it statically reaches only ~74 method+path pairs. The
following capabilities already exist server-side and are not reachable from a TV screen. "TV\*" means the
client method exists but has no live call site.

1. **Acquisition: choosing and grabbing a release.**
   - TV `POST /api/releases/search` is called from movie/series detail, but the results are thrown away:
     `movie_detail_screen.dart:174-186` calls `searchReleases(...)` without awaiting the result and
     shows "Searching for upgrades..."; `series_detail_screen.dart:417-433` and `:460-476` show only the
     count. There is **no release list, no selection, no grab**. `MediarrApiClient.grabRelease`
     (`api_client.dart:1351-1365`) exists but has zero call sites. The server's
     `POST /api/releases/grab` is real (`releaseRoutes.ts:157-200`).
   - **TV UX unlocked:** a "Releases" sheet with seeders/size/quality per result and a Grab action (and
     a retry/blocklist action). This is the single largest gap between "the engine can acquire" and
     "the owner can choose".
2. **Wanted/missing management.**
   - `GET /api/media/wanted`, `GET /api/movies/missing`, `GET /api/episodes/missing`,
     `POST /api/media/:id/auto-search`, `POST /api/wanted/search-all`, `POST /api/wanted` exist.
   - The TV's Wanted screen is only subtitle coverage (`features/subtitles/wanted_screen.dart:1-30`,
     `GET /api/subtitles/coverage` + `/priority-coverage`). There is no TV screen for missing movies/
     episodes or wanted auto-search. `getWanted`/missing list is not in `api_client.dart`.
   - **TV UX unlocked:** "Wanted / Missing" with per-item search/auto-search and series/season request.
3. **Downloads, failed imports, queue control.**
   - Server has full torrents (`GET/POST /api/torrents`, pause/resume/delete/priority/bulk/retry-import/
     speed-limits) and import retry via activity.
   - TV has `getTorrents`, `pauseTorrent`, `resumeTorrent`, `removeTorrent` (`api_client.dart:1570-1638`)
     but **no Downloads screen** (`features/` has no downloads directory; `features/activity/` is empty).
   - **TV UX unlocked:** progress bars, pause/resume, remove-with-or-without-data, retry failed import,
     speed limits.
4. **Activity and error history.**
   - `GET /api/activity`, `POST /api/activity/:id/retry-import`, `PATCH /api/activity/:id/fail`,
     `DELETE /api/activity`, `/api/activity/export`. The TV has `getActivity`
     (`api_client.dart:1589-...)` but no screen; `features/activity/` is empty.
   - **TV UX unlocked:** "What happened" / "Failed imports" with one-press retry and a link to the
     affected title.
5. **Library management.**
   - Monitor/unmonitor: `PATCH /api/movies/:id/monitored`, `/api/series/:id/monitored`,
     `/api/episodes/:id`, `/api/series/:id/monitoring`, bulk endpoints. TV models carry `monitored` but
     no UI controls (only `monitored` display in `poster_card.dart:151`).
   - Rescan/refresh: `POST /api/library/scan`, `/api/movies/:id/rescan`, `/api/series/:id/rescan`,
     `/api/metadata/refresh`, import scan/apply, organize preview/apply.
   - Delete with files: server supports `?deleteFiles=true` (`movieRoutes.ts:568-582`,
     `seriesRoutes.ts:961-975`); TV delete methods pass no parameter (`api_client.dart:1341-1349` used at
     `movie_detail_screen.dart:109`, `series_detail_screen.dart:489`), so the TV can only delete the DB
     record.
   - **TV UX unlocked:** a "Manage" menu with Monitor, Rescan, Fix match, Delete (keep/delete files).
6. **Adding movies/series.**
   - Server has `GET /api/search` (metadata), `POST /api/media`, `POST /api/wanted`.
   - TV Search screen searches **only the local library** (`features/search/search_screen.dart:19`,
     `GET /api/library/search`). `MediarrApiClient.search()` hits `/api/search`
     (`api_client.dart:1275-1290`) but has no call site. `addSeries` (`api_client.dart:1437-1462`) is
     unused; the only TV add path is "Request movie" from a Similar Titles row
     (`shared/widgets/similar_titles_row.dart:104-113`), and it never adds a series.
   - **TV UX unlocked:** search TMDB/TVDB and request a title (with quality profile/monitor/search-now)
     directly from the couch.
7. **YouTube management.**
   - Server has subscriptions CRUD/poll, queue rows, per-video download/retry, delete file, retention/
     quarantine, automation triggers, archive import, latest (all real). TV calls only
     `/api/youtube/latest`, `/api/youtube/videos`, `/api/youtube/queue`, stream/thumbnail, and progress.
     It cannot add/remove a subscription, poll, download a backlog item, retry a failed one, or delete a
     file.
   - **TV UX unlocked:** "YouTube → Subscriptions/Queue" with add-by-URL, poll-now, download/retry/delete.
8. **Music management.**
   - Server has scan/ingest/tag/delete, receipts, listening profile. TV calls browse/stream/progress/skip
     and reads album art; it cannot trigger scan/ingest, tag a staged file, or delete a wrong track.
   - **TV UX unlocked:** "Music → Scan now / Add by URL / Fix or delete track"; plus playlists/liked
     (not yet in backend, see §4).
9. **Subtitle management.**
   - Server has provider config/test/reset, history, wanted bulk search, upload, sync/scan/match-sidecars,
     delete a subtitle, blacklist (stub). TV can view variants, run the per-item subtitle
     search/automation, manually search/download candidates, and read coverage. TV has no provider
     status/credentials, no delete, no sync/scan.
   - **TV UX unlocked:** per-title subtitle list with delete/sync/scan and a "Subtitle providers" status
     page; also explains why coverage says "needs a key in Settings" when Settings is unreachable.
10. **Settings and system operations.**
    - TV Settings screen exposes only autoplay (client-only), server URL/status, "Change server",
      "Open Android home app", client build (`features/settings/settings_screen.dart:67-232`). It never
      calls `GET /api/settings`.
    - Server settings include subtitle `wantedLanguages`, provider keys, media roots/naming,
      torrent limits, scheduler intervals, notifications, security/auth, host, logging, update branch,
      streaming/discovery, backups, indexers, quality/custom formats, proxies, categories.
    - Server ops include `GET /api/system/status`, `/api/system/stats`, `/api/stats/system/system`,
      `/api/health`, scheduler tasks/trigger/history, `/api/system/events`, backups list/create/restore,
      logs, updates/check, filesystem.
    - **TV UX unlocked:** a real "Settings" screen (subtitle languages/providers, playback defaults,
      downloads, storage) and a "System" screen (disk, jobs, backups, logs, update version, restart).
11. **Collections management.**
    - TV can browse collections (`GET /api/collections`, `/collections/:id`), request missing
      (`POST /api/collections/:id/search`) and mark watched; it cannot create/edit/delete/sync collections.
    - **TV UX unlocked:** request/complete collection and (optional) edit.
12. **Adult automation.**
    - TV uses items/tags/series/decisions/stream/progress. It cannot trigger import/thumbnail generation
      or see retention/quarantine receipts. These are operator-owned; a read-only "Adult retention"
      status could be useful, not essential.
13. **Calendar/activity screens are not built.**
    - `features/activity/` and `features/calendar/` contain **no Dart files**; `api_client.dart` has
      `getCalendarData` (`:1543`), `getActivity` (`:1589`), `getTorrents` (`:1570`) but no screen.
    - Server `GET /api/calendar` and `/api/dashboard/upcoming` can power a TV calendar; only
      `/api/dashboard/upcoming` is used (for the home hero).
14. **Search scope.**
    - TV search is library-only; metadata/discovery search is SPA-only via `/api/search` and the missing
      `/api/discover/movies*` routes.
15. **Errors/notifications on the TV.**
    - TV posts to `/api/client-errors` but there is no owner-facing surface for the errors it reports.
      Activity/system events exist but are not shown.

---

## 4. Missing endpoints / API gaps for a TV-first experience

### 4.1 Distinguish what is blocked vs. what does not exist

- **Client wiring only (backend already exists):** release search+grab results, wanted/missing, torrents,
  activity retry, monitor/unmonitor, delete-with-files, rescan, YouTube subscriptions/queue actions,
  music scan/ingest/delete, subtitle provider/delete/sync, system health/storage/jobs/backups/logs,
  metadata search/add, collections browse/request, playback SSE.
- **Owner has no way to do X at all (backend gap):** subtitle language profiles (no table/routes), tags,
  cutoff-unmet, library rescan/file/link endpoints used by the SPA, discover/manual-match search,
  music liked/playlists, YouTube watched/unwatched, user-facing notification inbox/read state, auth.
- **Nice-to-have:** profiles/users, home-row configuration synced server-side, server-side playback
  preferences, tags, cross-domain unified search, collections create/edit, adult retention read-only.

### 4.2 Proposed endpoints (prioritized)

"Type" is: **new** (new backend route), **ext** (extend an existing route/payload), **wiring** (endpoint
already exists; add TV screen/client call), or **wiring+new** for a mix. Shapes are minimal; reuse the
existing response schemas where they exist.

| # | Method + path | Purpose | Minimal shape | Pri | Why it matters for the TV-only owner | Type |
|---|---|---|---|---|---|---|
| 1 | `POST /api/releases/search` + `POST /api/releases/grab` (existing) | Show release candidates and grab one | Req search `{query,type,season?,episode?,tmdbId?,tvdbId?,year?}`; resp candidate array (`guid,indexerId,title,seeders,size,quality,indexer`). Grab `{guid,indexerId}` | P0 | Today TV "Search" discards results and never calls grab; owner cannot choose a release. | wiring (routes exist) |
| 2 | `GET /api/media/wanted` + `GET /api/movies/missing` + `GET /api/episodes/missing` + `POST /api/media/:id/auto-search` + `POST /api/wanted/search-all` | Missing/wanted list with request actions | Existing paged items; auto-search body `{type:movie\|episode\|series}` | P0 | TV has no wanted/missing screen; owner cannot see or request missing content. | wiring |
| 3 | `GET /api/torrents`, `GET /api/torrents/:infoHash`, `PATCH .../pause`, `PATCH .../resume`, `DELETE ...?deleteData=`, `POST .../retry-import`, `PATCH /api/torrents/speed-limits` | Downloads screen + failure recovery | Existing torrent status; mutate with infoHash; speed `{download,upload}` | P0 | TV has no download view and cannot retry a stuck import; core "download it → file it" loop is invisible. | wiring |
| 4 | `GET/PATCH /api/settings/client` **(new, redacted)** | TV-safe settings read/write | Req `{wantedLanguages?, torrentLimits?, streaming?, mediaManagement?, schedulerIntervals?, logging?}`; resp same shape **without secrets**; no `apiKeys`/`security`/`host` | P0 | TV Settings is currently autoplay + server only. The owner cannot set subtitle priority, provider keys, download dirs, or playback defaults. A redacted endpoint avoids handing the TV the full secret settings blob. | new |
| 5 | `GET/PUT /api/settings/subtitles` **(new)** | Subtitle language priority + provider status/keys | Req `{wantedLanguages:[string], providers:{openSubtitlesApiKey?,assrtApiToken?,subdlApiKey?}}`; resp `{wantedLanguages, providers:[{id,name,available,configured,unavailableReason}]}` (never echo keys) | P0 | Subtitle coverage tells the owner "provider key needed in Settings", but the TV has no Settings for it; without this, subtitle fetching is SPA-only. | new |
| 6 | `PATCH /api/movies/:id/monitored`, `PATCH /api/series/:id/monitored`, `PUT /api/series/:id/monitoring`, `PATCH /api/episodes/:id`, `PUT /api/movies/bulk`, `PUT /api/series/bulk`, `PUT /api/series/bulk/monitoring` | Monitor/unmonitor from TV | `{monitored:boolean}` or existing bulk contract | P0 | TV shows `monitored` badges but cannot change them, so the owner cannot stop/keep future episodes. | wiring |
| 7 | `DELETE /api/movies/:id?deleteFiles=` + `DELETE /api/series/:id?deleteFiles=` (existing), and `POST /api/library/scan`, `POST /api/movies/:id/rescan`, `POST /api/series/:id/rescan` | Delete with file policy + rescan | `deleteFiles=true|false`; rescan body optional folder path | P0 | TV delete currently drops only the DB row (shows "deleted" while files stay); owner cannot rescan after a bad match. | wiring + confirmation UI |
| 8 | `POST /api/library/rescan/movies`, `POST /api/library/rescan/tv`, `DELETE /api/library/file`, `POST /api/library/link-movie` **(new)** | Match the SPA's "fix library" operations | Rescan resp `{filesLinked,staleCleared,skipped,duplicates,unknownMovies}`; delete req `{path}` (must be allowed root); link req `{movieId,path}` | P1 | The SPA's Rescan/Delete-duplicate/Add-link buttons 404 today; TV can get a real "Fix library" flow. | new |
| 9 | `GET /api/movies/:id/similar` + `GET /api/series/:id/similar` (existing) → "request title"; add `GET /api/search` UI | Add movie/series from couch | Existing search results (`tmdbId,tvdbId,title,year,overview,posterUrl`); then `POST /api/media` | P1 | TV can only add a movie via a Similar row and cannot add a series; the owner can't discover/request a new show. | wiring (metadata search already exists) + new UI |
| 10 | `GET /api/metadata/search?term=&type=` or `GET /api/discover/movies` + `/api/discover/movies/search` **(new)** | Manual match + discovery search for TV/SPA | Req `{term,type}`; resp metadata candidates; match req `{tmdbId\|tvdbId}` | P1 | Needed for "fix wrong match" and for the SPA's Manual Match/import-list search; without it wrong metadata can't be corrected from the couch. | new (proxy/use existing metadata provider) |
| 11 | `POST /api/movies/:id/rematch`, `POST /api/series/:id/rematch` **(new)** | Re-link a movie/series to a different TMDB/TVDB id | Req `{tmdbId?\|tvdbId?}`; resp `{id,title,tmdbId,tvdbId,episodesUpdated}` | P2 | Fixes wrong matches; currently only metadata edit fields exist, not identity replacement. | new |
| 12 | `GET /api/system/storage` **(new; or extend `/api/dashboard/disk-space`)** | Storage breakdown for every root + DB + backups | Resp `{roots:[{label,path,total,free,usedPercent}], db:{sizeBytes}, backups:{count,sizeBytes}}` | P1 | Owner asked disk/storage; current disk-space covers only movie+TV; music/YouTube/adult/downloads/config are invisible. | ext/new |
| 13 | `GET /api/system/status`, `/api/system/stats`, `/api/stats/system`, `/api/health`, `GET /api/scheduler/tasks`, `POST /api/scheduler/:taskId/trigger`, `GET /api/tasks/history`, `GET /api/system/events`, `GET/POST /api/backups`, `GET /api/backups/schedule`, `GET /api/logs/files` | "System" screen: health, storage, jobs, backups, logs | Existing payloads | P1 | From the couch the owner can't tell if the engine is healthy, when the last backup ran, or why a job failed. | wiring |
| 14 | `GET /api/youtube/subscriptions`, `POST ...`, `PATCH/DELETE ...`, `POST .../:id/poll`, `GET /api/youtube/queue/videos`, `POST /api/youtube/videos/:id/download\|retry`, `DELETE /api/youtube/videos/:id/file`, `POST /api/youtube/automation/poll\|download` | YouTube subscription + queue management from TV | Existing subscription/video schemas | P1 | TV can only watch; the owner cannot add a channel, recover a failed download, or prune the archive. | wiring |
| 15 | `GET /api/music/artists\|albums\|tracks`, `POST /api/music/scan\|ingest`, `DELETE /api/music/tracks/:id`, `GET /api/music/receipts` | Music library maintenance from TV | Existing payloads; ingest `{url\|videoId, tag?}` | P1 | Owner can't add music or delete a bad rip from the TV; music ingest failures are invisible. | wiring |
| 16 | `POST /api/youtube/videos/:id/watched` **(new)** | Explicit watched/unwatched toggle | `{watched:boolean}`; resp `{id,isWatched,watchedAt}` | P2 | Current progress endpoint can only mark watched at the 90% threshold; cannot mark watched/unwatched from the menu. | new |
| 17 | `GET/POST/DELETE /api/music/playlists`, `POST/DELETE /api/music/tracks/:id/like` **(new)** | Playlists + liked songs for TV music | Playlist `{id,name,trackIds}`, like `{trackId,liked}` | P2 | TV music has no queue persistence beyond the player snapshot and no favorite/playlist concept. | new + schema |
| 18 | `GET/POST/PUT/DELETE /api/subtitles/language-profiles` **(new)** + table | Per-title language profiles | `{id,name,languages:[{languageCode,isForced,isHi,audioExclude,score}],cutoff,upgradeAllowed}` | P2 | Today only a global `wantedLanguages` array exists; per-title preferences and the SPA's language-profile components have no backend. | new + migration |
| 19 | `GET /api/movies/cutoff-unmet`, `GET /api/episodes/cutoff-unmet` **(new)** | Quality-upgrade candidates | Paged items like missing lists plus current quality/cutoff | P2 | Once implemented, lets the owner see "download better copies" without the SPA; current service alias would lie. | new |
| 20 | `GET/POST/PUT/DELETE /api/tags`, `POST /api/tags/:id/assignments`, `GET /api/tags/:id/details` **(new)** | Tag management/filtering | `{id,name,color?}`, assignments `{targetType,targetId}` | P2 | The SPA's tag planner is dead; TV could tag/filter library items (nice-to-have). | new |
| 21 | `DELETE /api/subtitles/:id`, `POST /api/subtitles/movie/:id/sync\|scan\|match-sidecars`, series equivalents, `GET /api/subtitles/providers` (redacted), `PUT /api/subtitles/providers/:id` | Subtitle maintenance from TV | Existing payloads | P1/P2 | TV can search/download but cannot delete a wrong subtitle, rescan sidecars, or see whether providers are configured. | wiring (redaction is ext) |
| 22 | `GET/POST/PUT/DELETE /api/notifications` + new `GET /api/notifications/inbox`, `POST /api/notifications/inbox/:id/read` **(new)** | Notification targets + owner-facing inbox/read state | Existing target schema; inbox `{id,level,title,message,createdAt,readAt}` | P2 | TV has no notifications/error surface; the existing notifications table is outbound integrations, not a user inbox. | wiring + new |
| 23 | `GET /api/calendar` (existing) | TV calendar screen | Existing start/end/status filters | P2 | `features/calendar/` is empty; TV has no upcoming-season calendar. | wiring |
| 24 | `POST /api/system/restart` **(new)** + `GET /api/updates/current`, `POST /api/updates/check` | "Restart engine / version" from TV | Restart resp `{restarting:true}`; version existing | P2 | Owner-requested "engine restart" ability; must be confirmation-gated and may drop the TV connection. | new (risky) |
| 25 | `GET/PUT /api/preferences` **(new)** or server-backed playback prefs | Sync autoplay/home-row preferences | `{autoplayNextEpisode, homeRows:[...], subtitleLanguage}` | P2 | Autoplay, recent searches, music resume, server host, update snooze are all client-only today; preferences are lost on reinstall/other device. | new |
| 26 | `GET/POST/DELETE /api/profiles` / users (new) | Multi-user profiles/watch state | `{id,name}` | P2 | Single-user LAN today (`userId` defaults to `lan-default`); only needed if profiles become a requirement. | new |

### 4.3 Server-side vs client-only preferences (current state)

- **Server-side (AppSettings):** torrent limits, scheduler intervals, path visibility, API keys, wanted
  languages, host (bind/port/SSL), security (auth flags), logging, update branch, media roots/naming,
  streaming/discovery, backups schedule; plus indexers, quality profiles, custom formats, filters,
  import lists, notifications, proxies, categories. `GET /api/settings` returns all of it (see §5).
- **Client-only (SharedPreferences in the TV app):** autoplay next episode
  (`playback_queue.dart:139-150`), last server host/port (`connection_provider.dart:37-51`), client
  update snooze (`update_service.dart:70-84`), music resume snapshot
  (`music_resume_store.dart:103`), recent searches (`search_screen.dart:61-81`). The server has no
  playback-preferences or home-row config API.
- **TV Settings screen currently exposes only:** autoplay toggle, server URL/connection status, "Change
  server", "Open Android home app", client build (`settings_screen.dart:67-232`). It does not call
  `/api/settings`, `/api/system/status`, or `/api/updates/current` for display.

---

## 5. Caveats

1. **No auth/authorization on the main API.** `security` settings exist but are never enforced; server
   binds `0.0.0.0` by default (`main.ts:73-74`). LAN devices (or anything routed to it) can call every
   endpoint, including destructive ones and the Adult library. If this endpoint is exposed beyond a
   trusted LAN, treat it as a security incident, not a UX issue.
2. **Secrets are returned in plaintext.** `GET /api/settings` (`operationsRoutes.ts:306`) returns
   `apiKeys` (TMDB and subtitle-provider credentials), `host` and `security`; `GET /api/indexers`
   (`indexerRoutes.ts:139`) returns indexer `settings` with API keys; `GET /api/subtitles/providers`
   (`subtitleRoutes.ts:382`) returns provider `apiKey`; `GET /api/settings/proxies` returns proxy
   `password`. Notification targets mask secrets, but these four don't. A TV-first client should only
   ever receive a redacted settings projection.
3. **Destructive endpoints without server-side confirmation:**
   - `DELETE /api/torrents/:infoHash` defaults to `deleteData=true` (`torrentRoutes.ts:191`).
   - `DELETE /api/movies/:id` / `/api/series/:id` accept `deleteFiles=true` (`movieRoutes.ts:568`,
     `seriesRoutes.ts:961`).
   - `POST /api/backups/:id/restore` overwrites the live DB and returns `restartRequired: true`
     (`BackupService.restore`); `POST /api/updates/install` installs a server update.
   - Adult quarantine/purge/decision, YouTube retention purge, log deletion, activity/system-event
     clearing, blocklist clearing.
   Confirmation must live in the TV UI **and** be remembered server-side (or at least the routes should
   be safe by default) before these are exposed to a remote-controlled TV.
4. **Unrestricted filesystem browsing:** `GET /api/filesystem?path=/` walks directories outside the
   media roots (it follows symlinks via `realpath`); it only lists names/permissions, but combined with
   no auth and path visibility settings it leaks host layout. `PUT /api/movies/:id` also accepts an
   arbitrary `path` (unlike the series rescan path guard). Root-folder allowlisting should apply.
5. **Validation is uneven.** `PATCH /api/settings` validates only a handful of subfields
   (`operationsRoutes.ts:35-120`) and accepts arbitrary `host`/`security`/`logging`/`update` objects;
   `GET /api/settings` exposes all stored settings. `POST /api/media` requires ids/title/year but does
   not deduplicate beyond the client; bulk endpoints trust caller ids.
6. **Response-shape inconsistency.** Most routes use the `{ok,data}` envelope but some return bare
   paginated `{items,meta}` or raw arrays (e.g. `/api/subtitles/providers`, `/api/indexers`,
   `/api/notifications`). Clients need per-endpoint unwrapping (the TV client already has `_unwrap`).
   Error bodies are not uniform either (`ValidationError` vs `{ok:false,error:...}`).
7. **SSE event hub is real but thin.** `GET /api/events/stream` is used by the SPA; TV has a
   `streamEvents()` method with no consumer. Event types include torrent stats, activity, health, and
   command provenance; not a durable notification stream.
8. **Adult/YouTube/Music are separate domains** with their own tables and provider/process side effects
   (ffmpeg, yt-dlp, beets). They are not proxies for movies/TV, but any destructive route there is still
   unauthenticated.
9. **Not verified by running:** I did not start the server, run the test suite, or hit endpoints. The
   route map parity claim (233 vs 323) is derived from source; I did not confirm the current test result.
   Deployment env may override `API_HOST`/`API_PORT` (the code default is `0.0.0.0:3001`; the session
   context mentions `127.0.0.1:5174`, so the live unit may set these or sit behind a proxy).
10. **SPA method usage is path-level.** The SPA flag in §1 means the path is referenced somewhere in
    `app/src`; a particular method may be unused. The TV flag is method-level except TV\* methods.
11. **Jellyfin compatibility auth is a stub** (`createJellyfinServer.ts:188` returns a static token on
    login; no validation found), so enabling it adds a second unauthenticated surface.
12. **Unknowns:** whether a reverse proxy/auth layer fronts the server in production (not in this repo);
    whether the owner considers the LAN fully trusted; and whether the empty TV feature directories
    (`features/activity/`, `features/calendar/`) are intentionally dead or were removed.

---

## 6. Recommended roadmap (top 12, ordered by owner impact)

| # | Change | Why it moves the needle | Type |
|---|---|---|---|
| 1 | Release list + Grab on TV (wire existing `/api/releases/search` + `/api/releases/grab`) and a Wanted/Missing TV screen | Turns the TV's "Search" stub into real acquisition: owner can see candidates and pick/request content. | client wiring + new screen |
| 2 | Downloads + failed-import TV screen (torrents + activity retry) | Makes the "download → file" loop observable and recoverable from the only interface the owner uses. | client wiring |
| 3 | TV-safe settings: subtitle language priority, provider keys/status, playback/download defaults | Removes the SPA-only dependency for subtitle providers and lets the owner configure the app from TV. | new redacted endpoint + wiring |
| 4 | Library management: monitor/unmonitor, delete-with-files confirmation, rescan, fix match; add missing `rescan/file/link` routes | The owner can correct or remove library items without the SPA. | backend additions + wiring |
| 5 | System panel: storage breakdown (all roots), health, jobs, backups, logs, server version | From the couch, the owner can answer "is it healthy / full / backed up / why did it fail". | wiring + storage extension |
| 6 | YouTube management from TV: subscriptions, poll, queue actions, download/retry/delete | Currently view-only; owner can't curate the feed or recover failures. | client wiring |
| 7 | Music management from TV: scan/ingest/delete, receipts | Owner can add/remove music and see why an ingest failed. | client wiring |
| 8 | Subtitle maintenance: delete/sync/scan, provider status | Current TV can only search/download; wrong subtitles cannot be removed. | client wiring |
| 9 | Add-title flow: metadata search + request movie/series from TV | TV search only finds already-owned titles; owner can't request a new show. | client wiring (metadata search exists) + new UI |
| 10 | Activity/notification center on TV (activity + an owner-facing inbox/read state) | Surfaces failures and downloads without making the owner inspect logs/SPA. | wiring + new inbox endpoint |
| 11 | New backend parity: `discover` search, tags, language profiles, cutoff-unmet, import-series, library rescan/file/link | Fixes broken SPA features and unblocks TV "fix library", per-title subtitle prefs, quality upgrades. | new routes + migration |
| 12 | Security/safety pass: enforce auth (or explicitly document LAN trust), redact secrets from settings/indexers/providers/proxies, confirmation + safe defaults for destructive routes | Protects everything above as it becomes reachable from a TV remote; should be done before exposing more destructive actions. | backend hardening |

Cross-cutting note: #12 is not optional polish — once the TV can delete files, restore backups, install
updates or change download roots, the lack of auth/secret redaction becomes the dominant risk. Do it
alongside (or before) items 4 and 5.

---

### Appendix — how the counts were produced

- Route registrations parsed from `server/src/api/routes/*.ts` (Fastify `app.<method>` calls, including
  generic-typed and multi-line registrations) plus the dynamic `/api/filters` pairs; excluding
  `*.test.ts`. 325 total = 323 `/api` + `/reports/features.html` + one `NODE_ENV=test` route.
- TV reach parsed from `clients/mediarr-client/lib/shared/services/api_client.dart` (`_dio.<method>`
  calls and URL builder helpers), plus `library_request_paths.dart` and `subtitle_search_path.dart`.
- SPA reach parsed from string literals in `app/src/**/*.{ts,tsx}` excluding tests and MSW mocks
  (path-level).
- The live DB was read only with `sqlite3 -readonly` to confirm table presence/absence (e.g. no
  `LanguageProfile` or subtitle-blacklist table) and to see library scale; no writes were made.
