# Plan — Playback HUD round 3

Spec: [spec.md](./spec.md). Prior round: [fix_tv_playback_ux_20261219](../../archive/fix_tv_playback_ux_20261219/plan.md).

## Phase 1 — Labels, preview, safe defaults [checkpoint: a7063e2d]

- [x] Task: Row labels, Sync subtitles rename, next-up preview, safe end-screen defaults, seek toast on the visible seek controls — a7063e2d
      `playback_screen.dart`: `_IconActionButton` label/Column (Back 10s / Play-Pause / Forward 10s
      / Next / Subtitles); row `crossAxisAlignment.end` and 18–20 px gaps; title Column +
      `Next: S..E.. · title`; `_SyncToggle` → "Sync subtitles"; Up Next Cancel and Completed Back
      `autofocus`; row ±10 s and seek-bar arrows call `seekWithFeedback`. Fixed a 2 px row overflow
      at the 800 px test viewport (gaps 22 → 18).
- [x] Task: Tests — update the Up Next/Completed focus tests to Cancel/Back, add labels/next preview/seek-toast coverage; playback suite green; full suite + analyze — a7063e2d
      Playback suite 217 passed after the test updates (focus_traps, overlay_navigation,
      fr_widgets); full suite **694 passed**; `flutter analyze --no-pub` clean.

## Phase 2 — Ship phase 1 (1.4.15) [checkpoint: 4d744528]

- [x] Task: Build/publish/install APK 1.4.15/173 in an idle window, HOME re-assert, version verify — 4d744528
      Built 11:20 (`5e41e4e83697f9ca3f8c9e341ed38c96eb018cdf0ec1c00f48bbf12017faccdd`, 59,986,041
      bytes), published 11:21 (manifest 173 / 1.4.15), installed 11:22 with the TV idle
      (`playing:false`, sessions `[]`), HOME re-asserted (`com.mediarr.mediarr_client/.MainActivity`),
      `versionName=1.4.15`, `versionCode=173`.
- [x] Task: TV check — labels + `Next:` preview in the HUD (Play all), Completed overlay with Back focused, Back hide/exit still work — 4d744528
      Confirmed on 1.4.15: `after-1.4.15/01_hud_labels_next.png` (Back 10s / Pause / Forward 10s /
      Next / Subtitles / Stop, `Sync subtitles`, `Next: Reading Unhinged Hater Comments On My Tesla
      Move`), `02_completed_back_focus.png` (Back ring, Replay to its left); Back exits; TV at Home
      11:30, owner's Supernatural S02E06 still 13%. Not reached on device: Up Next Cancel focus
      (tests); seek toast on visible controls (tests). Evidence
      `device-20261107/tv-verify-1.4.15-hud-round3.md`.
      **Defect found:** YouTube `Resume 8:35` (SpaceX Insider 1146) started at 0:00 —
      `openYoutubePlayback` passed no `resumeFrom`; fixed in Phase 3.

## Phase 3 — Audio picker, Restart, YouTube resume (1.4.16 / 1.4.17) [checkpoint: 05181cfe]

- [x] Task: Audio picker (HUD control + dialog over `state.audioTracks`, `selectAudio`, Back closes, focus returns), Restart from beginning (`seekTo(Duration.zero)`), and the YouTube resume fix (`openYoutubePlayback` passes the clicked video's `position` as `resumeFrom`; queued items keep 0 after the 1.4.14 fix) — 816df8d8
      `playback_screen.dart`: top-bar `_HudPill`s for **Restart** (`seekTo(0)`) and **Audio** (opens
      `_AudioPickerDialog`, same in-Stack ownership as the subtitle picker; Back closes;
      `_audioPickerVisible` in `_modalOwnsRemote`/`_handleKeyEvent`/`_handleBackPress`/
      `_maybeShowAdultDecision`). `playback_navigation.dart`: `openYoutubePlayback` passes
      `resumeFrom` from `video.position` (0 when watched or unset). `b1354f6d`: the 1.4.16 TV check
      found the dimmed HUD still rendered behind the audio picker — the build-local
      `modalOwnsRemote`/`completedVisible` omitted `_audioPickerVisible`; both now include it.
- [x] Task: Tests for the audio picker, Restart and YouTube resume; build/publish/install 1.4.16/174 + 1.4.17/175 and TV check — 05181cfe
      New `hud_tools_test.dart` (Audio → picker → Down+Select switches track; Back closes and
      restores the HUD without toggling playback; HUD unmounted behind the picker; Restart seeks to
      0) and `youtube_resume_test.dart` (Resume 8:35 → opens at 515 s; watched → 0; unset → 0).
      `overlay_navigation_test` top-bar stops assert Restart/Audio/Sync subtitles are reachable.
      Full suite **700 passed**, analyze clean (both builds).
      **1.4.16 / 174**: built 11:47 (`89b70e00fa980cae2af0a4f647419f4222a71ae6880f83abe7774e738d8993d7`),
      published, installed 11:47, HOME re-asserted, `versionName=1.4.16`. **1.4.17 / 175**: built
      11:58 (`6d63b16d90d722486c36101277db299bd622c405915abd63b92cf2bbff44b91c`), published,
      installed 12:00, HOME re-asserted, `versionName=1.4.17`. Device checks: YouTube Resume 2:34
      opened at 2:34 (DB 154→158, HUD 03:23/07:41); Audio picker lists Track 1/Track 2/eng (active
      focused); Back closes the picker and the HUD returns (1.4.17: picker open → only
      Audio/Track 1/Track 2/eng/Close); Restart → position 0, HUD 00:00/07:41; Back hide/exit; TV at
      Home, owner's S02E06 untouched. Evidence
      `device-20261107/tv-verify-1.4.16-hud-round3-audio-restart.md`, captures in
      `device-20261107/screenshots/after-1.4.16/` (commit 05181cfe). Not on device: Up Next Cancel
      focus and the audio track switch itself (tests).

## Phase 4 — Archive [checkpoint: 05181cfe]

- [x] Task: Archive this track and update `measure/tracks.md` — 05181cfe
      Archived to `measure/archive/fix_tv_playback_hud_round3_20261219/`; `metadata.json` written;
      registry ARCHIVED 2026-12-19.
