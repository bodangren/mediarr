# TV verification — owner console #4 (library management, 1.4.22 / 180)

Track: `feature_tv_owner_console_20261219`. Screenshots in
[`owner-console/1.4.22/`](./owner-console/1.4.22/).

## Build / deploy

| What | Details |
|---|---|
| APK | **1.4.22 / 180**, sha256 `0ace7f69c191d85ad96abc5d81395d12d9be51186fb4cdcb0831e44811c46c54` |
| Built / published / installed | 20:25 → **20:26** (TV idle: `playing:false` twice ~5 s apart; owner idle since 17:18) |
| Engine restart | 20:22 (idle) to load the #4 routes; before: `DELETE /api/library/file` 404, `POST /api/library/rescan/tv` 404; after: both 422 (schema) — registered; `/api/movies/1/rematch` 422 (schema) — registered. Health ok. |
| TV state after | Home screen, idle; 1.4.22/180 |

## Verified on the TV

- **Movie detail → Manage** (12 Angry Men): the scrollable sheet lists Close, Mark watched,
  **Unmonitor movie**, Search upgrades, **Rescan files**, **Fix match**, **Delete movie** — all six
  reachable with the D-pad (`owner-console/1.4.22/movie-manage-sheet-180.png`).
- **Delete movie → Keep files / Delete files / Cancel dialog** with **Cancel focused**; Back cancels,
  the dialog closes and `GET /api/movies/1` still returns the movie — no deletion happened
  (`owner-console/1.4.22/movie-delete-dialog-180.png`). (No real delete was performed on the TV;
  the three outcomes are covered by `movie_detail_screen_test` + `series_detail_screen_test`.)
- **Fix match**: opens with `Currently matched to: 12 Angry Men` and live candidates from the
  engine's TVDB/TMDB search (12 Angry Men 1957/1997/2026, the making-of, …) —
  `owner-console/1.4.22/fix-match-candidates-180.png`. Select on the 1957 entry shows the confirm
  dialog `Match to this title? · 12 Angry Men (1957) · TMDB 389 · was: 12 Angry Men` + the note
  that files are untouched (`owner-console/1.4.22/fix-match-confirm-180.png`); Cancel/Back returns
  to the list, Back returns to the detail. **No rematch was applied on the TV** (identity changes
  are covered by `rematchRoutes.test.ts` + `fix_match_test.dart`).
- **Rescan files** on 12 Angry Men ran without error and the detail reloaded. It registered the
  folder's second video file (`MediaFileVariant` id 82 beside id 76 — two names for the same
  4,918,388,457-byte file, i.e. exactly the duplicate the new `/api/library/rescan/movies` reports
  on the SPA side). No file was modified or deleted.
- **Series detail → Manage** (A Knight of the Seven Kingdoms, id 6): Search all missing episodes,
  Request missing seasons, **Unmonitor series**, **Rescan series**, **Fix match**, **Delete series**
  (sheet scrolls; focus reached Delete series).
- **Delete series → dialog** (`Delete series?` + the same Keep files / Delete files / Cancel choice),
  Back cancels; `GET /api/series/6` still returns the series — no deletion happened
  (`owner-console/1.4.22/series-delete-dialog-180.png`).
- TV returned to the app Home screen afterwards.

Not exercised on the TV (unit-tested only, to avoid changing real library state): applying
Monitor/Unmonitor, applying a rematch, applying Rescan series, and the new
`/api/library/rescan/movies|tv`, `DELETE /api/library/file`, `POST /api/library/link-movie` routes
(SPA/library-wide; route registration verified by curl).

## Tests / quality gates

- Server: `libraryRoutes.test.ts` (13) + `rematchRoutes.test.ts` (6) + existing rescan suites = 39
  pass; `tsc -p server/tsconfig.json --noEmit` clean. Metadata search `GET /api/search` live (200,
  TVDB/TMDB candidates).
- TV: `fix_match_test.dart` + updated `movie_detail_screen_test.dart` / `series_detail_screen_test.dart`
  = 46 pass; full suite **751 passed**; `flutter analyze --no-pub` clean.

## Findings / follow-ups

1. **"current title" tag over-matches remakes.** The Fix match candidate list tags every
   same-titled result (12 Angry Men 1957, 1997, 2026) as "current title" because it compares the
   title string only. Fix (in the next build): compare title *and* the title's year — pass the
   movie/series year into `FixMatchScreen`. Harmless but misleading.
2. The engine still has **0 release indexers**; "Rescan files" surfaced a real duplicate
   (`12 Angry Men` folder holds two names for the same file) which the new SPA rescan route reports.
3. Monitor/Rescan/Fix match/Delete are not applied on the TV during verification; their effects are
   covered by the server route tests and the TV widget tests.
