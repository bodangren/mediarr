# Spec — Playback HUD round 3: make the HUD readable without guessing

## Report (owner, 2026-12-19 10:48)

> "Playack HUD is still not very user friendly. What are the planned improvements?"

Round 2 (`fix_tv_playback_ux_20261219`, 1.4.13) fixed the mechanics (step-back Back, Stop in the
row, focusable seek bar, hidden-seek toast, safer buffering/error, queue, and 1.4.14 fixed the
auto-next resume carryover). The HUD **look** was unchanged; the remaining usability gaps:

1. The transport row is icon-only apart from Stop; a viewer has to guess what Select does on the
   rewind/forward/next/captions controls.
2. "Sync" does not say what it is (it opens the subtitle-delay nudge panel).
3. Nothing tells the viewer what is next while the video plays.
4. End-of-video defaults are unsafe: Up Next autofocuses **Play now** (a stray Select starts the
   next episode while the card says any key cancels) and Completed autofocuses **Replay** (a stray
   Select replays).
5. Seeking with the visible controls gives no result feedback (`seekRelative` never raises the
   toast; only the hidden-HUD seek did).
6. Missing normal player capabilities: **audio-track picker** (the service supports
   `selectAudio`, nothing exposes it) and **restart from the beginning** in the HUD.

## Requirements

- Visible captions under the transport controls: Back 10s · Play/Pause · Forward 10s · Next (when
  there is a next) · Subtitles · Stop. The row must still fit the 800-px test viewport and the
  1280-px TV.
- The subtitle-sync disclosure is labelled **Sync subtitles** (with the offset when non-zero).
- The HUD shows `Next: S02E07 · No Exit` (or the next YouTube title) under the title.
- Safe defaults: Up Next → **Cancel** autofocused (Play now one Left press away; countdown
  unchanged); Completed → **Back/leave** autofocused (Replay two Left presses away; Next Episode
  in between). Arrow walks both answers.
- The ±10 s row buttons and the seek-bar Left/Right scrub raise the position toast (`+10s · 00:27`).
- Phase 2: an **Audio** control that opens a track picker (list from `state.audioTracks`,
  `selectAudio(i)`, Back closes, focus returns to the HUD), a **Restart** control
  (`seekTo(Duration.zero)`), and the **YouTube resume fix** found during the 1.4.15 check: a
  tapped YouTube card that shows `Resume · 8:35` must open at its own saved position
  (`openYoutubePlayback` currently passes no `resumeFrom`; queued items keep 0).

## Deferred in this round

- Auto-hide 8 s (kept 5 s) and a thin progress line while hidden.
- CC as a one-press on/off toggle (the Subtitles picker already has an Off row in two presses; the
  icon shows the on/off state).
- Pause/dim/screensaver question and the YouTube "N new" stale count (separate items).

## Acceptance

- Red/green tests for the safe end-screen defaults (the old focus tests now assert Cancel and
  Back), the row labels and the next-up preview; all playback tests + full `flutter test --no-pub`
  + `flutter analyze --no-pub` clean.
- Phase 1 shipped as APK **1.4.15 / 173** (build, publish, install in an idle window, HOME
  re-assert) and verified on the TV: labels visible, next preview, Up Next/Cancel and
  Completed/Back focus. Phase 2 (Audio picker, Restart, YouTube resume) shipped as **1.4.16 / 174**
  and **1.4.17 / 175** (the TV check on 1.4.16 found the dimmed HUD still rendered behind the
  Audio dialog; 1.4.17 unmounts it) and verified on the TV; then archived.
