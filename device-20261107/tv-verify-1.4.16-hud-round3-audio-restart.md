# TV 1.4.16 / 174 and 1.4.17 / 175 — HUD round 3 phase 2 (2026-12-19 11:47–12:04)

Track `fix_tv_playback_hud_round3_20261219`, Phase 3: Audio track picker, Restart, YouTube resume
on tap. Owner plan: Audio picker, Restart from beginning (1.4.16), then the YouTube "Resume" defect
found on 1.4.15.

## Builds

- **1.4.16 / 174** — code `816df8d8` (new tests: `hud_tools_test`, `youtube_resume_test`; top-bar
  stops in `overlay_navigation_test`); playback 223, full suite **700**, analyze clean. Built
  11:47 (`89b70e00fa980cae2af0a4f647419f4222a71ae6880f83abe7774e738d8993d7`), published, installed
  11:47 on the idle TV with HOME re-asserted; `versionName=1.4.16`, `versionCode=174`.
- **1.4.17 / 175** — code `b1354f6d`: the 1.4.16 TV check found the **dimmed HUD stayed rendered
  (with its focusable controls/semantics) behind the Audio dialog** — the build-local
  `modalOwnsRemote`/`completedVisible` omitted `_audioPickerVisible` (the subtitle picker unmounts
  the HUD). Both now include it; `hud_tools_test` asserts the HUD is gone while the picker is open.
  Full suite **700** again, analyze clean. Built 11:58
  (`6d63b16d90d722486c36101277db299bd622c405915abd63b92cf2bbff44b91c`), published, installed 12:00 on
  the idle TV; `versionName=1.4.17`, `versionCode=175`; HOME re-asserted.

## TV checks (captures in `device-20261107/screenshots/after-1.4.16/`)

| Check | Result | Evidence |
|---|---|---|
| **YouTube Resume**: tapped *Energy Future Now: Can America Avoid Europe's Energy Mistakes?* (id 1160, card `Resume · 2:34 / 7:41`) | Confirmed: DB row 154 s → 158 s at +7 s; the HUD then showed **03:23 / 07:41, -04:18** (playback began at the card's 2:34, never 0:00). The screenshot 1.2 s after the tap still read 00:00 while the player opened — the resume lands when the open completes. | `01_youtube_resume.png`; DB 1160 = 158 |
| **Audio picker**: top-bar **Audio** pill → dialog lists Track 1 / Track 2 / eng (active, focused + check) / Close | Confirmed on device (the 2-track + eng video). The actual track switch (Down + Select → `player.setAudioTrack`) is covered by `hud_tools_test`; not clicked on the TV. | `02_audio_picker.png` (1.4.17: HUD unmounted behind) |
| **Back closes the picker, HUD returns** (1.4.17) | Confirmed: while open the dump lists only `Audio, Track 1, Track 2, eng, Close` (no Restart/Sync subtitles/HUD); after Back the HUD is back (screenshot) and Back then hides/exits. (`uiautomator` returned empty right after Back in two runs while the screenshot showed the HUD; the dump raced the remount.) | `04_audio_picker_closed_hud.png` |
| **Restart**: top-bar Restart pill → seek to 0:00 | Confirmed: DB 1160 position → **0**; HUD showed **00:00 / 07:41**; video was paused at that moment (from the earlier Select). | `03_restart.png` |
| HUD top bar cluster Restart · Audio · Sync subtitles; row Back 10s / Play-Pause / Forward 10s / Subtitles / Stop | Confirmed in every capture | above |

Side effects of the checks: Energy Future (1160) was restarted to 0 (its old 2:34 resume is gone);
Lutnick (1161, a single video at 0:00) and a "swarm is amazing (kinda)" (1164) video were played
for ~10–15 s then exited; the rest of the YouTube rows and Supernatural S02E06 (13%) are untouched.
TV is at Home, idle.

## Not reached on device

- Up Next → **Cancel** focused (autoplay on + a next item): covered by the updated
  `playback_focus_traps_test` / `overlay_navigation_test`; the Up Next card is hard to trigger
  without letting a queued video play to its end.
- The audio switch itself, the seek-toast on visible controls, and the queue/Home tests.

## Triage

No non-smoke client records during the checks (only `playback-frames` smoke from 1.4.16/1.4.17);
mark advanced to `2026-12-19T03:29:32.177Z` before the build and the new smoke is pure playback
telemetry.
