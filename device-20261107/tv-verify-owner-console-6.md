# TV verification — owner console #6 (YouTube & Music management, 1.4.27 / 185)

Track: `feature_tv_owner_console_20261219`, Phase 6. Screenshots in
[`owner-console/1.4.27/`](./owner-console/1.4.27/).

## Build / deploy

| What | Details |
|---|---|
| Backend | `POST /api/youtube/videos/:id/watched {watched:boolean}` added (review #16; `youtubeRoutes.ts`); `d9939998`. Engine restarted **08:08** (TV on Home, `playing:false` ×2; owner's YouTube paused at 08:05) → watched route live (`POST /api/youtube/videos/1/watched {}` → 422 schema = registered) and the `e34783e5` subtitle-sync playback fix loaded. `youtubeRoutes.manage.test.ts` 15 pass (watched → unwatched persisted, 422, 404; plus the stale backoff-ladder test fixed to the current transient/ladder policy); `tsc` clean. |
| TV code | `df11333c` YouTube management; `0b6ee341` Manage pill in the header row; `b4635d2a` Music management + Delete track. **1.4.27 / 185** (`d4113b3f…`) published + installed **08:07** on the idle TV. |
| TV after | 1.4.27/185, Home screen. |

## YouTube management — verified on the TV

- **YouTube screen** → **Manage** pill in the header (next to the clock; the pills row stays
  `All videos · Play all · View`), plus **View → Download queue** now opens the same screen (it was a
  no-op before). `owner-console/1.4.27/youtube-manage-185.png`.
- **YouTube management** screen: `6 sources · 0 failed · 0 queued · 23 videos`.
  - **QUEUE**: `23 available · 714 quarantined` + `Nothing to fix — no failed or pending downloads.`
    (the live queue has no failed/pending rows; Retry / Download now are covered by
    `youtube_manage_test`).
  - **SOURCES**: the six real sources — RealClear Politics, SMR, Convex, Sabine, AI Coding, Theo —
    each with **Poll now** / **Remove**; **Add subscription** opens the
    `Add YouTube subscription` dialog (URL field; Cancel/Add; cancelled without adding anything)
    — `youtube-add-dialog-185.png`.
  - **Remove** → `Remove RealClear Politics?` dialog, **Cancel focused**; Back cancels, no source
    removed — `youtube-remove-confirm-185.png`.
  - **VIDEOS**: the 23 downloaded videos; selecting one opens the context menu (Mark watched /
    Delete file).
    - **Mark watched** → new `POST /api/youtube/videos/1162/watched {watched:true}` → DB
      `isWatched=1, watchedAt=1797725509`; the row reloads and the menu now reads **Mark unwatched**;
      selecting it → DB `isWatched=0, watchedAt=null` (net zero, owner state restored).
    - **Delete file** → `Delete the downloaded file?` dialog with **Cancel focused**
      (`youtube-delete-confirm-185.png`); Back cancels; the row stays `AVAILABLE` with its file path
      (no deletion). The actual delete is covered by the route tests/SPA; not performed on real data.
- Not verified on the real TV (unit-tested): Retry / Download now (no failed or pending rows exist),
  an actual Add (no source added), an actual Remove, an actual Delete file.

## Music management — partially verified on the TV

- **Music screen** → **Manage** pill in the header → **Music management**
  (`owner-console/1.4.27/music-manage-185.png`): `27 attempted · 27 filed · 0 review · 0 failed`;
  **LIBRARY** (`Scan library`), **ADD BY URL** (`Add by URL`), **RECEIPTS** with the real FILED rows
  (e.g. `album-request:iron-maiden-self-titled-original-master`, 12-03 19:26).
- **Scan library**: tapped at 08:16:30; the request did **not** complete. The engine was inside
  heavy passes (`subtitle-sidecar-register` + `bilingual-subs`, event-loop stalls **3.3–7.6 s**,
  load ~7.5) and the non-dry scan also runs `backfillTrackLoudness` (~1 s per track); the TV's 3-min
  receive timeout hit and the screen stayed on `Scan library` (no `Last scan`, no completed scan log).
  The scan runs server-side only when this endpoint is called; the engine log shows no `Music scan`
  completion at 08:20.
- Not verified on the TV (unit-tested): **Add by URL** dialog/ingest (the dialog pattern is the one
  verified with YouTube's Add dialog; no song was ingested), **Delete track** (track menu via the
  remote's Menu key → Cancel-focused confirm; no track was deleted).

## Tests / quality gates

- Server: `youtubeRoutes.manage.test.ts` 15 pass; `tsc --noEmit` clean.
- TV: `youtube_manage_test` 6, `music_manage_test` 4, existing YouTube tests (14) and music tests
  (34) pass; `flutter analyze --no-pub` clean. **Full Flutter suite not re-run this round** (the
  owner was watching on the TV; the full suite was last green at 756 on 1.4.25) — run it before the
  next archive.
- `getYoutubeQueueVideos` / `getYoutubeSubscriptions` / `getMusicReceipts` parse live payloads as
  seen in the TV dumps.

## Findings / follow-ups

1. **Music "Scan library" is heavy on the TV**: the scan includes `backfillTrackLoudness` and runs
   under the request; with the engine's heavy passes it exceeded the 3-minute receive timeout while
   the engine kept stalling (stalls 4.5–7.6 s). Next: give the TV scan a quick mode (skip the
   loudness backfill; leave that to the scheduled scan), or make the route return immediately and
   run the scan as a scheduler job; then re-verify on the TV.
2. **Heavy passes still collide with the owner's usage**: `subtitle-sidecar-register` and
   `bilingual-subs` ran together 08:16–08:21 and produced 3.3–7.6 s event-loop stalls (load 7.5).
   `bilingual-subs` is not on the heavy gate and only checks playback at start; the mid-pass pause
   exists only for `subtitle-sync`. Next: route `bilingual-subs` through `scheduleHeavy` and give
   `subtitle-sidecar-register` the same mid-pass `shouldPause` as `subtitle-sync`.
3. The owner's YouTube archive is small: 23 available, 714 quarantined (retention). The manage
   screen shows the live queue summary; retention remains SPA-only (out of this task's scope).
4. `subtitle-sync` stays disabled until the owner wants it back (the playback fix is now loaded and
   the task defers/pauses during playback; it can be re-enabled from the SPA).

## 1.4.28 / 186 — quick music scan (same day, 08:31) — Phase 6 closed

Installed 08:31 on the idle TV (`playing:false` ×2). Screenshots in `owner-console/1.4.28/`.

- **Scan library** now posts `{dryRun:false, skipLoudness:true}` (server option from `2e01193c`); the scan
  completed in ~15–20 s: `Last scan: 467 files · 21 artists · 45 albums · 467 tracks`
  (`music-scan-quick-186.png`). The engine stayed calm (lastLag 42 ms, stalls ≤ 0.4 s; the 08:33
  `subtitle-sidecar-register` pass with the new playback deferral ran light).
- **Add by URL** → `Add song from YouTube` dialog (URL field; Cancel/Ingest); cancelled, nothing
  ingested (`music-add-dialog-186.png`).
- Music → **Songs** (467) → first track `(Anesthesia) - Pulling Teeth` → remote **Menu** key → track
  menu `Play now · Play next · Go to album · Delete track` → `Delete (Anesthesia) - Pulling Teeth?`
  with **Cancel focused** (`music-delete-confirm-186.png`); Cancel → the track is still in the
  library (`MusicTrack` count 1); no deletion.
- Not done on the TV: an actual Add ingest and an actual track delete (unit-tested; no owner music
  changed). TV returned to the app Home screen; 1.4.28/186.
- Backend: `skipLoudness` option + test (`MusicLibraryScan.test.ts` 8 pass); engine fix `2e01193c`
  (bilingual-subs on the heavy gate, sidecar-register playback deferral, music scan quick mode).

## Phase 7 — subtitle maintenance (1.4.29 / 187) + language profiles

Screenshots in `owner-console/1.4.29/`. Engine restarted 08:53 (TV Home, idle) → applied migration
`0022_subtitle_language_profiles` (`Applying 1 pending migration(s)` → `Database schema at
0022_subtitle_language_profiles (0 pending)`); `GET /api/subtitles/language-profiles` returns
`{"ok":true,"data":[]}`. 1.4.29/187 installed 08:53.

- **Movie → Manage → Subtitles…** (12 Angry Men): `Subtitles · 12 Angry Men · 2 file(s)`;
  **PROVIDERS** `1 of 4 provider(s) configured` — OpenSubtitles / ASSRT / SubDL `no key`, Embedded
  `configured` (redacted from `/api/settings/subtitles`; never the keys); **ACTIONS** `Scan for
  subtitles`, `Match sidecars`, `Sync subtitles`; **FOUND SUBTITLES** `12 Angry Men (1957).mkv` and
  `www.UIndex.org…mkv` with `English · embedded`, `English · HI · embedded` (×2) and **Delete** on
  each (`subtitle-maint-movie-187.png`).
  - **Scan for subtitles** → `Scan finished: 1 subtitle(s), 0 new` (POST
    `/api/subtitles/movie/1/scan`; also shown as `Last scan`).
  - **Delete** → `Delete subtitle?` — `“English” (embedded) — the subtitle track is removed from
    the library; this cannot be undone.` with **Cancel focused** (`subtitle-maint-delete-confirm-187.png`);
    Back cancels; `VariantSubtitleTrack` count for variant 76 unchanged (3) — no deletion.
  - **Match sidecars** and **Sync subtitles** not run on real data (unit-tested); no sidecar copies
    or sync writes were made on the TV.
- **Series → Manage → Subtitles…** (A Knight of the Seven Kingdoms):
  `Subtitles · A Knight of the Seven Kingdoms · 15 episode(s)`, same PROVIDERS/ACTIONS
  (`subtitle-maint-series-187.png`); the per-episode summary/missing list is below the actions and
  was not scrolled into view during verification (unit-tested).
- TV returned to the app Home screen; 1.4.29/187; `playing:false`.
- **Backend**: table `SubtitleLanguageProfile` (id, name unique, languages JSON, cutoff,
  upgradeAllowed, added), migration `0022` (`af1d661d`), routes `GET/POST/PUT/DELETE
  /api/subtitles/language-profiles` (`002f4add`; 422 validation, 409 duplicate name, 404 unknown
  ids, 201 create, languages round-trip); `subtitleLanguageProfiles.test.ts` 2 pass; existing
  subtitle route tests 6 pass; `tsc` clean. The TV does not expose language profiles yet
  (backend-only per the plan task).
- **TV tests**: `subtitle_maintenance_test` 5 + `movie_detail_screen_test` +
  `series_detail_screen_test` = 45 pass; `analyze` clean.

## Full suite

`flutter test --no-pub` at 09:09 after 1.4.29/187: **771 passed** (was 756 on 1.4.25; +youtube_manage 6,
+music_manage 4, +subtitle_maintenance 5). `flutter analyze --no-pub` clean. Server: `tsc --noEmit`
clean; the watched, music-scan, language-profile and existing subtitle route tests pass.

## Phase 7 — add-title flow (1.4.30 / 188) + discover backend

Screenshots in `owner-console/1.4.30/`. 1.4.30/188 installed 09:26 (idle; `playing:false`).

- Search screen header now has an **Add a title** pill (`Search` title + pill + clock gap) →
  AddTitleScreen (`Add a title · Search movies & series, then add one to the library`; Back; Search
  pill; TextField autofocus).
- Typed `matrix` (adb `input text` + Enter) → unified metadata search (`GET /api/search`, movies +
  series): results included `Arde Madrid · 2018 · Series`, `Threat Matrix · 2003 · Series`,
  `Matrix · 1993 · Series`, `Hala Madrid · 2017 · Series`, `The Matrix · 1999 · Movie`, each with an
  **Add** pill (`add-title-search-188.png`).
- Tapped `Threat Matrix` → confirm **`Add “Threat Matrix” to the library?`** — `Adds the series as
  monitored and fetches its episode list in the background. Releases are searched when indexers are
  configured.` with **Cancel focused** (`add-title-confirm-188.png`); Cancel → Series count unchanged
  (49); nothing added.
- `The Matrix` is already in the owner's library (Movie tmdbId 603, 1 row) and is the last visible
  result; not added. An actual Add was not performed on the owner's library (covered by
  `add_title_test`: `addMovieCalls` / `addSeriesCalls`).
- Returned to the app Home screen; 1.4.30/188; `playing:false`.
- Backend (`680f92a7`): `GET /api/discover/movies/search?query=` (metadataProvider.searchMedia,
  mediaType MOVIE) and `GET /api/discover/movies?mode=popular|top-rated|new-releases|upcoming`
  (new `MetadataProvider.getMovieList` → TMDB `/movie/popular|top_rated|now_playing|upcoming`;
  missing key → 502 PROVIDER_UNAVAILABLE; bad mode → 422), both mapped to the SPA's DiscoverMovie
  shape with `inLibrary` from the Movie table; `discoverRoutes.test.ts` 3 pass;
  `MetadataProvider.test.ts` 58 pass; `tsc` clean; registered in `createApiServer`.
- TV: `add_title_test` 7 pass; `search_screen` / `search_recents` / `search_keyboard_toggle` 11
  pass; `analyze` clean. **Full suite (771) not re-run after this change — run before archive.**
- Open: an actual Add on the TV (not done on owner data); the discover routes are SPA-only and were
  not exercised on the TV (no TV surface calls them).

## Phase 7 — owner inbox on the TV (1.4.31 / 189) — activity/notification centre

Screenshots in `owner-console/1.4.31/`. Engine restarted 09:46 (TV Home, idle) → applied migration
`0023_owner_inbox_read` (`Applying 1 pending migration(s)` → `Database schema at 0023_owner_inbox_read
(0 pending)`); `GET /api/notifications/inbox?limit=3` → 29 items, unreadCount 29 (IMPORT_FAILED:
`No match found for ETRG.mp4`, The Expanse S03E13…). 1.4.31/189 installed 09:48.

- **Settings → Downloads & activity** now opens with a **NOTIFICATIONS** section: header summary
  `21 downloads · 9 failed imports · 29 unread`; `Mark all read (29)` pill; rows
  `Import failed · 3d ago · No match found for ETRG.mp4 · Mark read`
  (`inbox-189.png`).
- Tapped **Mark read** on the first row → `OwnerInboxRead` rows 0 → 1; header `28 unread`; the row's
  `Mark read` disappeared; `Mark all read (28)`.
- Tapped **Mark all read (28)** → `OwnerInboxRead` rows 29; header `21 downloads · 9 failed imports`
  (no unread); `Mark all read` pill gone; the 29 read rows remain with check icons
  (`inbox-read-all-189.png`).
- Returned to the app Home screen; 1.4.31/189; `playing:false`.
- Backend: derived inbox (last 30 days of failure ActivityEvents, SEARCH_EXECUTED noise excluded;
  `{items, unreadCount}`; `POST :id/read` 404/422; `POST read-all {marked,unreadCount}`;
  `inboxRoutes.test.ts` 3 pass). TV: `inbox_test` 5 + `downloads_activity_screen_test` 11 pass;
  `analyze` clean.
- Open for task 3: the parity routes (cutoff-unmet real implementation, tags, import-series, series
  root-folders, movie refresh, per-file delete); full suite re-run before archive.

## Phase 7 — parity routes (backend) + final suite

Backend-only; no TV change and no APK for this part. Engine restarted 10:08 (TV Home, idle) →
applied migration `0024_tags` → `Database schema at 0024_tags (0 pending)`.

- `GET /api/series/root-folders` (`caf65bfd`): live → `{"rootFolders":["/data"]}` (mirrors
  `/api/movies/root-folders`: top-level root of the stored Series.path).
- `POST /api/movies/:id/refresh` + `POST /api/series/:id/refresh` (`caf65bfd`): one title through
  `MetadataRefreshService.refreshMovie/refreshSeries` → `{success, id, changed}`; 404 not found,
  422 bad id.
- `DELETE /api/movies/:id/files/:fileId` (`caf65bfd`): per-file delete by MediaFileVariant id;
  refuses the only file; path must resolve inside a media root; unlinks the file + deletes the
  variant.
- `POST /api/import/series` + `/api/import/series/bulk` (`caf65bfd`): same item shape as
  `/api/import/execute`; mediaType must be 'series'; non-empty; delegates to
  `BulkImportService.executeImport`.
- **Cutoff-unmet** (`dee254d7`): real comparison (`services/CutoffUnmet.ts`): `profile.cutoff` is
  an index into `items`; a file is cutoff-unmet when its parsed resolution is strictly below the
  cutoff item's resolution; unknown quality is NOT flagged; the best (highest-resolution) variant
  counts. Live: `GET /api/movies/cutoff-unmet` → 0 rows, `GET /api/episodes/cutoff-unmet` → 0 rows
  (the owner's movies are all on the 'Any' profile — cutoff SDTV 480; 720p/1080p files are met and
  the empty-quality legacy rows are not flagged). `WantedService.getCutoffUnmetEpisodes` now does
  the same real comparison instead of aliasing the missing list.
- **Tags** (`7c5c0451`): `Tag` + `TagAssignment` tables, migration 0024; GET/POST/PUT/DELETE
  `/api/tags`, `GET /api/tags/:id/details`, `PUT /api/tags/:id/assignments`; live `GET /api/tags`
  → `[]`; assignments replace only the provided target type; `applicationIds` and
  `details.applications` stay empty (no Applications table exists in this codebase).
- Tests: parityRoutes 7, libraryRoutes +3 (per-file delete), cutoffUnmet 2, tagRoutes 3,
  metadataRoutes 3; `tsc` clean.
- **Full Flutter suite: 783 passed** (10:14; 771 on 1.4.29 + add_title 7 + inbox 5); `analyze`
  clean. TV on Home, 1.4.31/189, idle.
- Audit (#7) unchanged: `53227e9e`; findings NOT acted on (no auth/bind/redaction changes to old
  routes, server default `deleteData=true` untouched, `.env` untouched). The new routes follow the
  same LAN-trust model the audit describes; they add no auth.
