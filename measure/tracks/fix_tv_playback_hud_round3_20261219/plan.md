# Plan — Playback HUD round 3

Spec: [spec.md](./spec.md). Prior round: [fix_tv_playback_ux_20261219](../../archive/fix_tv_playback_ux_20261219/plan.md).

## Phase 1 — Labels, preview, safe defaults [checkpoint: TBD]

- [~] Task: Row labels, Sync subtitles rename, next-up preview, safe end-screen defaults, seek
      toast on the visible seek controls — TBD
      `playback_screen.dart`: `_IconActionButton` label/Column (Back 10s / Play-Pause / Forward 10s
      / Next / Subtitles); row `crossAxisAlignment.end` and 18-20 px gaps (fits 800 px); title
      Column + `Next: S..E.. · title`; `_SyncToggle` → "Sync subtitles"; Up Next Cancel and
      Completed Back `autofocus`; row ±10 s and seek-bar arrows call `seekWithFeedback`.
- [ ] Task: Tests — update the Up Next/Completed focus tests to Cancel/Back, add labels/next
      preview/seek-toast coverage; playback suite green; full suite + analyze — TBD
      Playback suite: 217 passed after the test updates (focus_traps, overlay_navigation,
      fr_widgets). Full suite + analyze pending.

## Phase 2 — Audio picker and Restart [checkpoint: TBD]

- [ ] Task: Audio picker (HUD control + dialog over `state.audioTracks`, `selectAudio`, Back
      closes, focus returns) and Restart from beginning (`seekTo(Duration.zero)`) — TBD
- [ ] Task: Tests for the audio picker and Restart; targeted + full tests — TBD

## Phase 3 — Ship and verify [checkpoint: TBD]

- [ ] Task: Build/publish/install APK 1.4.15/173 in an idle window, HOME re-assert, TV verify —
      TBD
- [ ] Task: Archive this track and update `measure/tracks.md` — TBD
