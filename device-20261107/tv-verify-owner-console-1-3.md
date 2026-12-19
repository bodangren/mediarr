# TV verification — owner console #1–#3 (1.4.18–1.4.21)

Track: `feature_tv_owner_console_20261219`. Owner request 2026-12-19: **"Implement #1-6, and you
can audit #7 (security) but don't act on anything findings yet."**

This file records the TV verifications for items **#1 releases/wanted**, **#2 downloads/activity**
and **#3 TV-safe settings + subtitle settings**. Screenshots are in
[`owner-console/`](./owner-console/).

## Builds

| APK | sha256 | Built / published | Installed on TV |
|---|---|---|---|
| 1.4.18 / 176 | `0cbbf7070f669742735fcfb9d319228673fff516ccae7e194f6512b04e557b7e` | 16:42 | never (superseded by 177 before an idle window) |
| 1.4.19 / 177 | `1c112acc28540656d4eb009b3771a972b73c874400dd8908d80fbd16027ca2a0` | 16:58 | **17:20** (owner idle 17:18) |
| 1.4.20 / 178 | `f06fe725fa6a4c9e1732be03aeb093824ed4d3c93ebaddaedf69960c375e2d76` | 17:38 | **17:39** |
| 1.4.21 / 179 | `532a4c52ea72e41aee17100ea3869fc63c8d403921b04c2aa99b79f5a22515ba` | 17:56 | **17:56** (current) |

Engine restarted 17:30 (idle) to load the #3 endpoints and the season-0 release-search fix; health
ok. The owner watched Supernatural **S02E06 16:20–17:01:54 → auto-next to S02E07**; S02E06 ended at
2490/2493 s and S02E07 (1686) then ran from **0:00** (107 s at 17:03:43, 109 s after it started) —
the first natural confirmation in the wild of the 1.4.14 auto-next resume fix. Owner stopped S02E07
at 17:18 (35 %); no playback since. Every install/verify was done with `playing:false` confirmed
twice ~5 s apart; TV left on Home after each check.

## What was verified on the TV

### 1.4.19/177 — installed 17:20

- Settings screen shows the new **MANAGE** section with **Wanted & missing** and **Downloads &
  activity**, client build 1.4.19 (177) — `owner-console/1.4.19/settings-manage-177.png`.
- Settings → **Wanted & missing** loads `/api/media/wanted`: `500 shown of 1186 · 15 movies · 485
  episodes`, rows with Auto pills, Back/Refresh/Search all — `owner-console/1.4.19/wanted-missing-177.png`.
- Select on the first row (Supernatural S00E01 · Unaired Pilot) opens the new **release picker**:
  title + subject + Back/Retry — but the search fails with **422** — `owner-console/1.4.19/picker-422-specials-177.png`.
  Cause: the release-search schema required `season >= 1`; S00 (specials) are in the wanted list.
  **Fixed** in `241aad07` (season minimum 0) and proven on the restarted engine: `POST
  /api/releases/search {query:"Supernatural",type:"tvsearch",season:0,episode:1}` → 200, 0 results.

### 1.4.20/178 — installed 17:39

- Picker on S00E01 now shows **No releases found** (no error) —
  `owner-console/1.4.20/picker-special-no-releases-178.png`.
- Settings → **Downloads & activity**: `23 downloads · 11 failed imports`; DOWNLOADS rows with
  progress bar, status/percent/size/speed, Pause/Remove (Pause focused); RECENT ACTIVITY below with
  Retry import on failed IMPORT_FAILED rows — `owner-console/1.4.20/downloads-activity-178.png`.
  Real `/api/torrents` payload needed a client fix (see Findings): byte counts are strings, speeds
  are floats, `progress` is a 0..1 fraction, and the DB name is `Unknown` → rows show `Download
  <short hash>`; `size` 0 falls back to downloaded bytes.
- Settings → **Subtitles**: `English · 0 of 4 providers active`; WANTED LANGUAGES priority list
  (English (en), Remove) + Add a language; PROVIDERS: OpenSubtitles/ASSRT/SubDL "Disabled — no key
  configured" + Set key, Embedded "Unavailable — Embedded subtitle extraction is not available" —
  `owner-console/1.4.20/subtitles-settings-178.png`.
- Settings → **Downloads & playback**: Max active downloads 3, Max active seeds 3, Download speed
  limit Unlimited, Upload speed limit Unlimited, Seed ratio limit Off, Seed time limit Off, When a
  seeding limit is reached Pause, Mark watched at 90 % — `owner-console/1.4.20/downloads-playback-settings-178.png`.
- Found here: the **Refresh** header pill overlapped the shell's top-right clock on the new screens.
  **Fixed** (120 px reserve) in `ca402e4b`, verified on 179.

### 1.4.21/179 — installed 17:56

- Settings MANAGE now lists **Wanted & missing, Downloads & activity, Subtitles, Downloads &
  playback** (uiautomator dump).
- **Wanted & missing** now shows `1186 missing · 21 movies · 348 episodes · 817 specials last`, with
  regular missing titles first (The Expanse S05E01 …), the S00 specials last under a
  `SPECIAL EPISODES (S00)` header, and Refresh/Search all clear of the clock —
  `owner-console/1.4.21/wanted-missing-regular-first-179.png`. (The server's order put S00 first;
  817 of 1186 rows are specials, so the first page of 500 was almost all specials. The screen now
  fetches the whole list in one request — server answers 1186 rows in ~1.3 s warm.)
- Picker on The Expanse S05E01 → **No releases found** —
  `owner-console/1.4.21/picker-expanse-s05e01-no-releases-179.png`.

## Findings and follow-ups

1. **The engine has zero release indexers.** `/api/indexers` count 0 and `/api/health` `indexers: []`,
   so `POST /api/releases/search` always returns 0 candidates. The picker/Grab wiring is done and the
   empty/error/retry/grab paths are covered by tests, but a real release list (and Auto / Search all
   doing anything) needs an indexer configured in the SPA. The TV empty-state text "check the
   indexers in Settings" is misleading (the TV has no indexer config); a TV-safe indexer section or
   a configured indexer is the follow-up. The owner's operator finds releases through the browser
   bridge, not the engine's indexer API.
2. **Engine restart zeroed the WebTorrent rows.** The 17:30 restart re-added the 23 torrents from
   magnet-only rows (`torrentFile` empty); `syncStats` overwrote DB `progress`/`size`/`downloaded`
   with 0 and the tracker/peer fetches timed out (`fetch failed`, tracker timeouts), so the rows now
   read progress 0 / size 0 / downloaded 0 with status seeding. The TV therefore shows `Download
   <hash> · Seeding · 0% · size unknown`. The DB names were already `Unknown` (the importer's
   activity details carry the real torrent name). Downloaded files are intact. Pre-existing engine
   behavior (magnet-only restore + unconditional stats overwrite); follow-up: persist metadata on
   add or skip stats until the torrent is ready, and resolve the name at grab/sync.
3. **No subtitle provider key is configured** (0 of 4 active). The TV now shows this explicitly;
   the Subtitle settings screen can store keys write-only. The owner needs to add a key (or the
   operator does) before automatic subtitle fetching works.
4. The wanted list took ~3–5 s right after the engine restart (loading state shown); warm ~1.3 s.
5. `/api/torrents` shape (strings for byte counts, float speeds, 0..1 progress) is now handled by
   `TorrentItem.fromJson`; verified by a unit test against the real payload shape.

## Tests / quality gates

- Server: `clientSettings.test.ts` + `subtitleSettings.test.ts` (35 tests) + `tsc --noEmit` clean;
  release-search season-0 fix exercised against the restarted engine (200, 0 results).
- TV: new `release_picker_test`, `wanted_missing_test`, `downloads_activity_screen_test`,
  `subtitle_settings_test`, `download_playback_settings_test`; `movie_detail_screen_test` /
  `settings_review_test` / fake API updated. `flutter analyze --no-pub` clean. Full suite:
  **736 passed** (1.4.20) and **737 passed** (1.4.21).

## Triage note

The 17:22 picker 422 produced 2 non-smoke client records (release search `error` + `http` 422,
APK 177) — P1, fixed as above and verified on 178/179. 15 smoke records around it. Mark advanced
past 2026-12-19T09:22:57.080Z. Earlier: 16:54 two P2 connect timeouts while the full test suite ran
on the engine host during owner playback — self-inflicted, recorded in the triage ledger; no code
change (run heavy host suites at `--concurrency=2` or while the TV is idle).
