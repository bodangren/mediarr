# Plan — TV owner console (#1–#6 + #7 audit)

Spec: [spec.md](./spec.md). Review: [device-20261107/backend-api-review-20261219.md](../../../device-20261107/backend-api-review-20261219.md).
Version train continues from 1.4.17 / 175.

## Phase 1 — #1 Releases & Wanted/Missing [checkpoint: e8b89dda]

- [x] Task: Release picker + Grab from Movie/Series detail and a Wanted/Missing TV screen — 88dee9f2
      Client: `WantedItem`/`WantedList` model + `getWanted`/`autoSearchMedia`/`searchAllWanted`;
      `ReleasePickerScreen` (search results with seeders/size/quality/indexer/age; Select = grab;
      loading/empty/error+Retry; Back); Movie detail Manage → "Search upgrades" and Series detail
      "Search all missing episodes" + per-episode search open the picker; `WantedMissingScreen`
      (missing movies/episodes with Find releases + Auto + Search all) reached from Settings →
      Manage. No backend change except the season-0 schema fix below.
- [x] Task: Tests for the picker, wanted screen, detail wiring and Settings entry — ed758b34
      Full suite + analyze. New release_picker_test / wanted_missing_test; movie-detail Search-upgrades test now expects
      the picker; settings review expects the Manage section. Follow-ups: ed758b34 (settings test),
      ca402e4b (regular-first ordering + clock spacing). Full suite green (710 at 1.4.18, 736 at
      1.4.20, 737 at 1.4.21); analyze clean.
- [x] Task: Build/publish/install APK 1.4.18/176, TV verify picker + Wanted/Missing — e8b89dda
      (no real grabs on the TV; HOME re-asserted.) 1.4.18/176 built+published 16:42 (superseded before an idle window by 1.4.19/177, installed
      17:20; 1.4.20/178 and 1.4.21/179 follow). TV-verified: Settings → Manage; Wanted & missing
      list; picker opens from a wanted row; specials now return "No releases found" (the 422 was
      fixed: releaseRoutes season minimum 0, commit 241aad07); wanted list lists regular missing
      titles first, S00 specials last. Evidence: tv-verify-owner-console-1-3.md. Finding: the engine
      has 0 release indexers, so release searches return no candidates (indexer config is SPA-only)
      — follow-up; the grab path is covered by tests only on the TV.

## Phase 2 — #2 Downloads & Activity [checkpoint: e8b89dda]

- [x] Task: Downloads & Activity TV screen (torrents, pause/resume/remove, activity retry) — 5da7a2e2
      Reached from Settings → Manage. (Speed limits moved to #3's Downloads & playback screen.)
      DownloadsActivityScreen:
      /api/torrents rows with progress bar, status/percent/size/speed/ETA, Pause/Resume + Remove
      (shared delete-choice dialog: Cancel focused, Keep files, Delete files; removeTorrent always
      sends deleteData explicitly — the server default is true, audit F-10, no server change);
      /api/activity with Retry import on failed IMPORT_FAILED rows; Refresh; error+Retry; empty
      states. Real /api/torrents payload handling fixed: strings for bytes, float speeds, 0..1
      progress, Unknown name → "Download <hash>", downloaded-bytes fallback (241aad07).
- [x] Task: Client API additions + tests + build/publish/install 1.4.19/177 + TV verify — e8b89dda
      removeTorrent(deleteData) + retryImport; fake API + downloads_activity_screen_test (11 tests).
      1.4.19/177 installed 17:20; screen TV-verified on 1.4.20/178: "23 downloads · 11 failed
      imports", DOWNLOADS rows + Pause/Remove, activity/retry below. Finding: the engine restart
      zeroed the WebTorrent DB progress/size/downloaded (magnet-only re-add + syncStats overwrite;
      DB names already Unknown) → rows show "Download <hash> · Seeding · 0% · size unknown";
      follow-up: persist torrent metadata / skip stats until ready, resolve names at grab/sync.

## Phase 3 — #3 TV-safe settings + subtitle settings [checkpoint: e8b89dda]

- [x] Task: Backend `GET/PATCH /api/settings/client` + `GET/PUT /api/settings/subtitles` — 241aad07
      (redacted projection; wanted-language priority + provider status; keys write-only; vitest + tsc.)
      GET/PATCH /api/settings/client: redacted projection (wantedLanguages, torrentLimits, streaming,
      mediaManagement, schedulerIntervals, logging; never apiKeys/security/host/pathVisibility/
      update), strict validator, download dirs not writable, speed-limit changes applied to the
      running torrent manager. GET/PUT /api/settings/subtitles: wanted-language priority + provider
      status; keys write-only and never echoed; shared normalizeWantedLanguages.
      clientSettings.test.ts + subtitleSettings.test.ts (35 tests); tsc clean. Engine restarted
      17:30; endpoints verified (secrets absent, subdl/opensubtitles/assrt disabled, embedded
      unavailable).
- [x] Task: TV Settings: subtitles, provider keys/status, playback/download defaults — 241aad07
      Client API + tests + build/install + TV verify. TvSettings/TvTorrentLimits/TvStreaming/SubtitleSettings/SubtitleProviderStatus models + API
      methods; SubtitleSettingsScreen (priority list Up/Down/Remove, Add-language picker from the
      SPA's COMMON_LANGUAGES, provider rows, Set/Change/Clear key write-only, never shown again);
      DownloadPlaybackSettingsScreen (D-pad cycles: max downloads/seeds, download/upload limits,
      seed ratio/time/action, mark-watched threshold); Settings → Manage lists both. Tests: 15
      widget tests; settings review updated. TV-verified on 1.4.20/178 (Subtitles: English · 0 of 4
      providers active, three Set key rows + Embedded unavailable; Downloads & playback values).
      Finding: no subtitle provider key configured (0/4) — owner action.

## Phase 4 — #4 Library management + missing library routes [checkpoint: 686aae6a]

- [x] Task: Backend parity routes: library rescan/file/link-movie + movie/series rematch — f999a0c8
      SPA Rescan/Delete-duplicate/Add-link shapes; safe path allowlists; vitest + tsc.
      libraryRoutes: rescan/movies + rescan/tv wrap `libraryScanService.scanAll` in the SPA shape
      (filesLinked/staleCleared/skipped/duplicates/unknownMovies; duplicates from multi-variant
      movies, unknown movies from unclaimed root files); DELETE /api/library/file (resolve-
      symlinks-then-allowlist media roots, registered variant only, refuses a title's only file,
      removes file + variant); POST /api/library/link-movie (movie root, video-only, folder path +
      variant). Rematch: POST /api/movies/:id/rematch (TMDB metadata; files untouched) and
      POST /api/series/:id/rematch (TVDB metadata; removes episodes the new show lacks, upserts
      new seasons/episodes, relinks folder files via the extracted
      `syncSeriesEpisodesFromMetadata`, shared with the series rescan). Tests: libraryRoutes.test
      + rematchRoutes.test (19) + existing rescan tests = 39 pass; tsc clean. Metadata search
      reuses the existing `GET /api/search` (TVDB/TMDB live: 200 with candidates).
- [x] Task: TV detail Manage: monitor/unmonitor, Rescan, Fix match, Delete-with-files — 5713b2ef
      (code f999a0c8; 'current title' year fix 5713b2ef; build/verify evidence 686aae6a.)
      In-TV confirmation defaults to Keep/Cancel; deleteMovie/deleteSeries pass `deleteFiles`;
      tests + build/install + TV verify.
      Code + tests done: api_client deleteFiles/monitored/rescan/rematch; ManageMenuAction
      .handlesConfirmation + scrollable Manage sheet (6 rows no longer overflow a 720-logical-px
      screen); FixMatchScreen (prefilled metadata search, candidates filtered to the media type,
      Cancel-focused confirm, editable query, error+Retry, returns the matched title);
      Movie/Series Manage: Monitor/Unmonitor, Rescan files/series, Fix match, Delete → Keep files
      / Delete files / Cancel dialog (Cancel focused; deleteFiles always explicit); movie detail
      `_movie` state refreshed after actions. fix_match_test + new movie/series detail cases =
      46 pass; analyze clean; code committed. **Full suite 751 passed** (19:47). Engine restarted
      20:22 (idle) with the #4 routes live; **1.4.22/180 built 20:25, published+installed 20:26**;
      TV-verified (movie/series Manage menus, Keep/Delete files/Cancel dialogs with Cancel-focused
      safe default, Fix match candidates + confirm + cancel, Rescan files, Home restored). Evidence:
      `device-20261107/tv-verify-owner-console-4.md` + `owner-console/1.4.22/`. Not applied on the
      TV (unit-tested): monitor toggle, rematch apply, rescan series, SPA library routes. Finding:
      'current title' tag over-matched same-titled remakes — fixed in 5713b2ef (ships 1.4.23).

## Phase 5 — #5 System panel [checkpoint: 4bbba5ee]

- [x] Task: Backend storage summary for all roots + DB + backups (new `/api/system/storage`) — 54991ade
      tests + tsc. GET /api/system/storage: every configured root (Movies, TV, Adult, Music,
      YouTube, Downloads, Incomplete downloads; MUSIC_DIR/YOUTUBE_DIR fallbacks; duplicates listed
      once) with df total/free/usedPercent + exists; DB size from DATABASE_URL; backups
      count/size/dir from BackupService.list. systemStorage.test.ts 3 pass; tsc clean. Live:
      7 roots, DB 89 MB, 42 backups 3.5 GB, 97% used / 80.5 GB free.
- [x] Task: TV System screen: storage, health, jobs, backups, logs, version — 01dea458
      (storage all roots, health, jobs with Run now, tasks history, backups list/create, log viewer,
      version; code fe550d3b; focus fix 31a0d244; section order 01dea458; evidence 4bbba5ee.)
      Reached from Settings → Manage → System. client API: getSystemPanelStatus/getSystemStorage/
      getSchedulerJobs/getTaskHistory/getBackups/createBackup/getLogFiles/getLogFileText/
      triggerSchedulerJob; SystemStatus.fromJson fixed to read the real {health, system} envelope.
      SystemScreen: STORAGE (per-root bar + free/total + path, DB, backups summary), SYSTEM (health
      checks, engine version/branch, uptime, app build), RECENT TASKS, BACKUPS (6 newest + Create
      backup confirm), LOGS (LogViewerScreen last 120 lines), SCHEDULED JOBS (Run now → confirm →
      POST trigger; disabled rows labelled). showTvConfirmDialog (Cancel focused, Back cancels).
      Tests: system_screen_test 5 + settings_review (7 chevrons) = 6; **full suite 756 passed**;
      analyze clean. APKs 1.4.23/181 → 1.4.24/182 → **1.4.25/183** installed and TV-verified
      (storage all roots, All systems OK, engine 1.0.0 · main, app build 183, Run now rss-sync
      triggered & ran, Create backup confirm/Back cancels, log viewer + Back, subtitle-sync shown
      disabled, Home restored). Evidence: `device-20261107/tv-verify-owner-console-5.md` +
      `owner-console/1.4.25/`. Findings: disk 97% used (80.5 GB free; 42 backups = 3.5 GB); roots
      share the USB volume so df is identical per root; subtitle-sync stays disabled until the
      e34783e5 subtitle-sync playback fix is loaded by the next engine restart.

## Phase 6 — #6 YouTube & Music management [checkpoint: 4401e3b5]

- [x] Task: YouTube management from TV: subscriptions, poll, add-by-URL, remove, queue, per-video download/retry/delete-file — df11333c
      Code df11333c (Manage pill + View→Download queue; YoutubeManageScreen: QUEUE Retry/Download now,
      SOURCES Poll now/Remove/Add-by-URL, VIDEOS Mark watched/unwatched + Delete file confirm);
      header fix 0b6ee341; backend POST /api/youtube/videos/:id/watched d9939998; build/verify evidence
      aa29034d. 1.4.27/185 installed 08:07; TV-verified: screen (6 sources, 23 videos, queue summary),
      Remove confirm (Cancel focused; Back cancels), Add dialog (cancelled), video menu Mark watched
      (DB isWatched 1) → Mark unwatched (0, net zero), Delete file confirm (Cancel focused; row
      AVAILABLE). Retry/Download now, real Add/Remove/Delete-file covered by tests only (no failed
      rows; no owner data changed). Tests: youtube_manage_test 6 + existing YouTube 14; server
      youtubeRoutes.manage 15; tsc/analyze clean.
- [x] Task: Music management from TV: scan now, add by URL (ingest), delete track, receipts — b4635d2a
      (code b4635d2a; quick scan TV 65b06618 + server option/test 82350f61; engine fix 2e01193c;
      evidence 4401e3b5.) TV-verified on 1.4.27/185 + 1.4.28/186: Music screen Manage pill; Music
      management (27 attempted/27 filed receipts; LIBRARY/ADD BY URL/RECEIPTS); quick Scan library →
      `Last scan: 467 files · 21 artists · 45 albums · 467 tracks` (~15-20 s; engine calm, stalls
      ≤ 0.4 s); Add by URL dialog (`Add song from YouTube`; cancelled, nothing ingested); Music →
      Songs (467) → remote Menu key → track menu `Play now · Play next · Go to album · Delete track`
      → `Delete (Anesthesia) - Pulling Teeth?` Cancel focused → Cancel (track intact, count 1).
      Not done on the TV: actual ingest / actual track delete (unit-tested). Tests: music_manage_test
      4 + existing music 34; server MusicLibraryScan 8; analyze clean. **Full Flutter suite 771
      passed** (09:09, after 1.4.29; includes youtube_manage 6, music_manage 4,
      subtitle_maintenance 5).

## Phase 7 — #6 Subtitle maintenance, add-title, activity/inbox, parity [checkpoint: 5ebc3042]

- [x] Task: Subtitle maintenance on TV (delete/scan/match-sidecars/sync, provider status) + language profiles backend — af1d661d
      (TV af1d661d; backend table + routes 002f4add; migration 0022 applied at the 08:53 engine
      restart; evidence 423e10ac.) 1.4.29/187 installed 08:53. Movie/Series detail Manage → Subtitles…:
      PROVIDERS 1 of 4 configured (OpenSubtitles/ASSRT/SubDL no key, Embedded configured; redacted),
      ACTIONS Scan for subtitles / Match sidecars / Sync subtitles, FOUND SUBTITLES; Scan →
      'Scan finished: 1 subtitle(s), 0 new'; Delete → 'Delete subtitle?' Cancel-focused confirm →
      Back cancels (3 tracks intact); series A Knight of the Seven Kingdoms · 15 episode(s).
      Match sidecars/Sync not run on real data; series missing list not scrolled into view.
      Backend: SubtitleLanguageProfile table + migration 0022; GET/POST/PUT/DELETE
      /api/subtitles/language-profiles (422/409/404); tests 2 + existing subtitle route tests 6;
      tsc clean. TV: subtitle_maintenance_test 5 + detail tests = 45; analyze clean; **full suite
      771 passed** (09:09). Language profiles are backend-only (no TV surface yet).
- [x] Task: Add-title flow: TV Search → Add a title (metadata search + add movie/series) + discover backend parity — f6e0a110
      (TV f6e0a110; discover backend 680f92a7; evidence b3e2a79c.) 1.4.30/188 installed 09:26.
      Search header 'Add a title' → AddTitleScreen (Back / Search pill / TextField autofocus;
      results show title, year · Movie/Series, overview, Add pill). Typed 'matrix' → unified
      metadata search (Arde Madrid, Threat Matrix, Matrix, Hala Madrid, The Matrix). Tapped Threat
      Matrix → confirm 'Add “Threat Matrix” to the library?' Cancel focused → Cancel (Series 49
      unchanged). The Matrix already in library (1 row). No actual Add on owner data (tests:
      add_title_test 7: movie addMovieCalls, series addSeriesCalls, cancel, empty, error+Retry,
      empty-term). Backend: GET /api/discover/movies/search (metadataProvider.searchMedia MOVIE) +
      GET /api/discover/movies?mode=popular|top-rated|new-releases|upcoming (MetadataProvider.
      getMovieList → TMDB lists; missing key 502; bad mode 422) mapped to DiscoverMovie with
      inLibrary; discoverRoutes.test 3 + MetadataProvider.test 58; tsc clean. TV tests:
      add_title 7 + search 11; analyze clean. **Full suite not re-run after add-title** (771 before;
      run before archive). Not verified: an actual Add on the TV (owner data); discover routes
      (SPA-only).
- [x] Task: Activity/notification centre: TV activity & notification surface + owner inbox/read
      state endpoint; cutoff-unmet (real implementation + routes), tags, import-series, series
      root-folders, movie refresh, per-file delete parity — 7c5c0451
      (inbox a97064e1; parity routes caf65bfd; cutoff-unmet dee254d7; tags 7c5c0451; evidence
      5ebc3042.)
      Owner inbox: OwnerInboxRead table + migration 0023; GET /api/notifications/inbox (last 30
      days of failure ActivityEvents, SEARCH_EXECUTED noise excluded), POST :id/read, POST
      read-all; TV NOTIFICATIONS section in Downloads & activity (1.4.31/189): 21 downloads · 9
      failed imports · 29 unread; Mark read → 1 read row, 28 unread; Mark all read (28) → 29 read,
      unread cleared; Home restored. Tests inboxRoutes 3, inbox_test 5, downloads 11.
      Parity routes (backend, no TV change; engine restarted 10:08, migration 0024_tags applied):
      GET /api/series/root-folders (live ['/data']); POST /api/movies|series/:id/refresh; DELETE
      /api/movies/:id/files/:fileId (by variant id; refuses the only file; allowlisted root);
      POST /api/import/series + /bulk (same shape as /api/import/execute, mediaType 'series');
      GET /api/movies/cutoff-unmet + /api/episodes/cutoff-unmet (real resolution-vs-cutoff-item
      comparison in services/CutoffUnmet.ts; unknown quality not flagged; WantedService alias
      replaced); GET/POST/PUT/DELETE /api/tags + /:id/details + PUT /:id/assignments (Tag +
      TagAssignment tables; migration 0024; applications stay empty — no Applications table).
      Live: /api/tags [], cutoff-unmet 0 rows (Any profile cutoff SDTV 480), inbox unread 0.
      Tests: parityRoutes 7, libraryRoutes +3, cutoffUnmet 2, tagRoutes 3, metadataRoutes 3; tsc
      clean. **Full Flutter suite 783 passed** (10:14; 771 + add_title 7 + inbox 5); analyze
      clean. Audit #7 unchanged (53227e9e); no findings acted on.

## Phase 8 — #7 Security audit (report only) + archive [checkpoint: 191c2a88]

- [x] Task: Commit the read-only security audit (`device-20261107/security-audit-20261219.md`);
      verify key findings; **no code/config/DB actions on findings** — 53227e9e
      (498-line report; 3 Critical delete/write/read chains, no auth/Host check, plaintext secrets,
      live-looking .env keys in git history, subtitle path traversal, unverified TV updater, SSRF /
      arg injection, unconfirmed destructive routes. Not acted on: no auth/bind/redaction changes,
      deleteData default untouched, .env untouched; the new owner-console routes add no auth.)
- [x] Task: Archive this track and update `measure/tracks.md` — 191c2a88
      (moved to measure/archive/feature_tv_owner_console_20261219/; tracks.md line marked
      [x] … ARCHIVED 2026-12-20; archive commit 191c2a88.)
