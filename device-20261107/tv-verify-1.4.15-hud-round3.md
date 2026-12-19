# TV 1.4.15 / 173 — HUD round 3, phase 1 (2026-12-19 11:20–11:30)

Track `fix_tv_playback_hud_round3_20261219`, Phase 2 (phase-1 scope only: labels, next-up preview,
Sync subtitles, safe end-screen defaults, seek feedback). Owner report 10:48: *"Playack HUD is
still not very user friendly. What are the planned improvements?"*

## Build and install

- Phase 1 code `a7063e2d` (row labels, `Next:` preview, Sync subtitles, safe defaults, seek
  toast on the visible controls). Playback suite **217**, full suite **694** passed;
  `flutter analyze --no-pub` clean.
- Built 11:20 (`5e41e4e83697f9ca3f8c9e341ed38c96eb018cdf0ec1c00f48bbf12017faccdd`, 59,986,041
  bytes), published 11:21 (manifest versionCode **173** / versionName **1.4.15**), installed 11:22
  with the TV idle (`playing:false`, sessions `[]` since the owner stopped at 10:33); HOME
  re-asserted (`com.mediarr.mediarr_client/.MainActivity`); `versionName=1.4.15`,
  `versionCode=173`; app foreground at Home.

## TV checks (captures in `device-20261107/screenshots/after-1.4.15/`)

| Check | Result | Evidence |
|---|---|---|
| HUD labels: **Back 10s · Pause/Play · Forward 10s · Next · Subtitles · Stop**; **Sync subtitles** top-right; **`Next: Reading Unhinged Hater Comments On My Tesla Move`** under the title; buffering hint "press Stop to exit" | Confirmed via YouTube **Play all** (Jim Cramer, 10:46) | `01_hud_labels_next.png` |
| Completed overlay default focus | Confirmed: **Back** focused (ring), **Replay** to its left | `02_completed_back_focus.png` |
| Back on the completed overlay exits to YouTube; TV back at Home; owner's Supernatural S02E06 still 13% (FEATURED card) | Confirmed | 11:30:20 dump; session `playing:false` |
| Up Next → Cancel focused (autoplay on + a next item) | Not reached on device in this pass (the Play all's first video was left before its end); covered by the updated `playback_focus_traps_test` / `overlay_navigation_test` | tests |
| `+10s · 00:27` toast on the visible seek bar / row ±10 s | Covered by tests; the hidden seek toast was shown in the 1.4.13 capture | tests |

To reach the end of the 9:31 YouTube video I used the hidden-HUD Right acceleration, so no other
viewing position changed.

## Defect found during the check — YouTube "Resume" is not passed to playback

The YouTube card showed `Resume · 8:35 / 9:31` for **SpaceX Insider: Why Superintelligence Is Key
To Mars** (id 1146), but tapping it at 11:23 started at **0:00**: the DB row went 515 s →
~0 s (195 s at 11:26:31, i.e. ~3:15 into the video, not 8:35). Cause:
`openYoutubePlayback` (`lib/features/playback/playback_navigation.dart:72-101`) builds
`PlaybackScreen` without a `resumeFrom`, so the `YoutubeVideo.position` that drives the list's
"Resume" label never reaches the player. The 1.4.14 auto-next fix means queued YouTube items open
at 0:00; the clicked item should open at **its own** saved position, like episodes (manifest
resume). This is a separate P1 UX bug ("the Resume card lies") — queued for the next build with
the Audio picker and Restart. My check finished video 1146 (it is now position 571 / watched, and
its old 8:35 resume is consumed); Jim Cramer (1162) moved from 0:59 to ~1:05; all other YouTube
rows are untouched.

## Triage

No non-smoke client records since 2026-12-19T02:28:31Z; the only new records were
`playback-frames` smoke from 1.4.13 (10:34-10:36) — mark advanced to `2026-12-19T02:36:31.014Z`
(`080f1bb9`). No 1.4.15 records yet.
