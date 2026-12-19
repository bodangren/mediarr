# TV verification — owner console #5 (System panel, 1.4.25 / 183)

Track: `feature_tv_owner_console_20261219`. Screenshots in
[`owner-console/1.4.25/`](./owner-console/1.4.25/). Owner: "TV is on and can be accessed now"
(06:39) → used the idle window for the #5 deploy and verification; TV left on the app Home screen.

## Build / deploy

| What | Details |
|---|---|
| Backend | `GET /api/system/storage` added (`server/src/api/routes/systemRoutes.ts`); live since the 20:51 engine restart. `systemStorage.test.ts` (3) + `tsc` clean. `GET /api/system/status` health + system, `/api/scheduler/tasks`, `/api/tasks/history`, `/api/backups` (GET/POST), `/api/logs/files` + `/:filename?limit` reused unchanged. |
| TV code | `system_panel` models, 9 API methods, `SystemScreen`, `LogViewerScreen`, `showTvConfirmDialog`, Settings → Manage → **System** row; 5 new tests + settings review updated. Full Flutter suite **756 passed**, `analyze` clean. |
| APKs | **1.4.23/181** (`1acebb91…`) 06:59 → first TV pass; **1.4.24/182** (`23196a8b…`) 07:10 → focus fix; **1.4.25/183** (`63490bd6…`) 07:29 → section order. All published + installed on the idle TV (`playing:false` ×2) and launcher asserted. |
| TV after | **1.4.25 / 183**, Home screen, idle. |

## Verified on the TV

- **Settings → Manage → System** opens; the System screen opens at the top on the **STORAGE** card
  (1.4.23 opened scrolled to the job rows and the storage was hidden above the fold; fixed in 1.4.24
  by focusing the storage card and making the read-only cards focusable).
  `owner-console/1.4.25/system-storage-top-183.png`.
- **STORAGE** shows every root: **Movies** `/data/Movies`, **TV Shows** `/data/TV`, **Adult**
  `/data/Porn`, **Music** `/data/Music`, **YouTube** `/data/Youtube`, **Downloads**
  `/data/downloads/complete`, **Incomplete downloads** `/data/downloads/incomplete` — each with
  `80.5 GB free · 97% used of 3.94 TB` (all on the 4 TB USB volume, so the same df numbers), plus
  **Database** `89 MB · /config/mediarr.db` and **Backups** `42 files · 3.5 GB · /config/backups`.
  Summary line: `7 roots · 33 scheduled jobs · 42 backups`.
- **SYSTEM**: `All systems OK` with the three checks (`SQLite: Database is healthy`,
  `Movies: Movies is accessible`, `TV Shows: TV Shows is accessible`); `Engine 1.0.0 · main`;
  `Uptime 10h 20m`; `App build 182/183`.
- **RECENT TASKS**: the latest six scheduler runs with duration and status; after the Run-now test
  `rss-sync 12-20 07:11 · 4 ms` appeared at the top.
- **SCHEDULED JOBS**: `rss-sync next 07:30 · last 07:11 (5 ms) Run now`, `import-list-sync`,
  `wanted-search`, `subtitle-wanted-search`, `bilingual-subs`, `subtitle-normalize`,
  `collection-backfill`, `folder-import`, `auto-update-check`, `youtube-retention`, …;
  **`subtitle-sync` is shown as `disabled · 12,27,42,57 * * * *`** (temporarily disabled after the
  playback-starvation incident; see below).
- **Run now**: Select on `rss-sync` → `Run rss-sync now?` dialog with **Cancel focused**
  (`owner-console/1.4.25/run-now-confirm-182.png`); Back cancels (no trigger); Right → Run →
  `POST /api/scheduler/rss-sync/trigger` → journal `Starting scheduled RSS sync...` /
  `RSS sync completed`, RECENT TASKS and `last 07:11` updated. (A Select on `wanted-search`
  opened the same dialog and was cancelled — no run.)
- **BACKUPS**: six most recent backups (`12-20 04:30`, `scheduled · 89 MB`, …) and
  **Create backup** → `Create a backup now?` dialog with Cancel focused
  (`owner-console/1.4.25/create-backup-confirm-182.png`); Back cancels, no backup created on the TV
  (the create call is covered by `system_screen_test` and the existing `/api/backups` route).
  Section order fixed in 1.4.25: STORAGE, SYSTEM, RECENT TASKS, **BACKUPS, LOGS**, SCHEDULED JOBS —
  in 1.4.24 the 33-job list pushed backups/logs 6–7 swipes away.
- **LOGS**: `mediarr.log · 323 KB · 07:29` row → **LogViewerScreen** `mediarr.log / Last 120 lines`
  with Back + Refresh (`owner-console/1.4.25/log-viewer-183.png`); Back returns to System.
  (The file's current tail is the 23:21 WebTorrent tracker-warning batch; the viewer shows the raw
  last 120 lines, the same source the SPA Logs page reads.)
- TV returned to the app Home screen; `playing:false`.

Not exercised on the TV: applying **Create backup** (only the Cancel path; the POST is covered by
tests), the job-history detail, and the LogViewer error/Retry path (unit-tested).

## Tests / quality gates

- Server: `systemStorage.test.ts` 3 pass (all roots + dedupe + DB size + backups; missing root →
  not found, unconfigured roots omitted, no backups; 422 without settings); `tsc --noEmit` clean.
- TV: `system_screen_test.dart` 5 + `settings_review_test.dart` 1 pass; **full suite 756 passed**;
  `flutter analyze --no-pub` clean. `SystemStatus.fromJson` now reads the real `{health, system}`
  envelope (the connection state used to say "unknown").
- Engine: unchanged by #5 except the storage route; the earlier subtitle-sync playback fix
  (`e34783e5`) is committed but **not yet loaded** by the 20:51 engine process — it loads on the
  next engine restart.

## Findings / follow-ups

1. **Disk is 97% used**: 80.5 GB free of 3.94 TB; 42 backups take 3.5 GB (89 MB each) — the storage
   card now makes that visible. Worth pruning old backups / deciding retention.
2. All library roots share the USB volume, so the per-root usage is identical; the card shows the
   path per root (visible in the screenshot) so where each root lives is clear.
3. `subtitle-sync` remains **disabled** (persisted). With the fix loaded (next engine restart) it
   will defer while the owner plays and stop launching alignments when playback starts; it can be
   re-enabled from the SPA (or asked for). It is not urgent: no subtitle provider key is configured
   and the alignment backlog is cosmetic.
4. The goal is **paused** (the UI says the user must resume it) — #6 will not auto-continue until
   the owner resumes the goal or asks to continue.
