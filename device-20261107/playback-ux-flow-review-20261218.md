# Playback UX / HUD — usability review (2026-12-18)

Owner report (2026-12-18 22:53): *"The playback UX / HUD is not where it needs to be. Evaluate it not
from a visual standpoint, but from a usability standpoint — for instance, it has no stop button;
pressing 'back' on the remote doesn't hide the HUD; etc. List all normal user interactions (stories)
during video playback, and investigate the UX flow for those."*

## Method and limits

- Read the shipped playback code: `clients/mediarr-client/lib/features/playback/playback_screen.dart`
  (last touched by `f6bfed95`, 2026-12-17, in 1.4.10/1.4.11), `playback_service.dart`,
  `playback_queue.dart`, the Home/Series/YouTube/Adult entry points and `adult_decision_prompt.dart`.
- Focus-traversal probe on the widget surface at 1280x720 with a queue (next episode present),
  using the real `PlaybackScreen` + fakes: measured every D-pad move and the exit walks.
- Ran the 46 HUD / overlay / autoplay / focus-trap tests: all pass.
- Read the device-measured friction ledger (`device-20261107/friction-ledger.jsonl`) for the
  earlier playback walks.
- Checked live queue data: The Expanse `S05` (10 eps) and `S06` (6 eps) exist in the series metadata
  with **0 files**; `S04` is 10/10.
- **Limit:** the TV was switched off at ~22:33 (adb no devices; ping 100% loss; `playing:false`), so
  the two named symptoms could not be re-run on the device in this span. Everything below is
  code + widget-surface + prior device evidence. A live re-check is pending.

## The two named reports

### "It has no stop button"

There **is** a Stop pill in the HUD's **top bar** (`playback_screen.dart:1540-1563`, labelled
"Stop", on `_exitPlayback`) and the top-left arrow (`:1497-1500`, tooltip "Back") also exits. But:

- The **primary transport row** (rewind 10 / play-pause / forward 10 / next / CC, `:1628-1705`) has
  **no Stop**.
- The HUD is hidden in the normal watching state (auto-hides 5 s after the last key while playing,
  `playback_service.dart:1023-1042`); when hidden there is **no exit on screen at all**.
- Entry focus is Play/Pause (`autofocus`, `:1665`). Measured walks from entry:
  - `Up` -> top-left **Back arrow**, `Select` -> **exit** (2 presses; the arrow is icon-only, its
    "Back" tooltip is not visible on a TV, and it exits while the remote Back only toggles).
  - `Up` -> arrow, `Right` -> Sync, `Right` -> Stop, `Select` -> exit (4 presses).
  - `Right` x5 -> Stop (6 presses).
  - `Left` x2 -> arrow (3 presses).
  - From the hidden state: `Back` only **reveals** the HUD first, so Stop is 5 presses away
    (`Back, Up, Right, Right, Select`) and the arrow is 3 (`Back, Up, Select`).
  - `KEYCODE_MEDIA_STOP` exits in 1 press if the remote has a stop key (adb keyevent 86; the X96
    remote may not).
- The 2026-11-19 ledger measured the same hunt (5 presses, then-unlabelled Stop, and the
  skip-next/seek accidents while doing it). The 1.4.10/1.4.11 label helps discover it, but the
  control is still in the corner, absent while watching, and several presses away.

**Verdict:** "no stop button" accurately describes the *usable* surface; the pill is buried.

### "Pressing Back on the remote doesn't hide the HUD"

Current code: Android Back is a route pop intercepted by `PopScope` (`:945-982`), read live; hardware
`goBack`/`escape` goes through `_handleKeyEvent` (`:852-864`). In normal playback the rule is
**toggle**: `overlayVisible ? hideOverlay() : showOverlay()`. It never exits (it exits only on the
Completed/Error overlays). So:

- HUD **visible** -> Back **hides** it. Verified in the widget tests (escape and system Back) and in
  a paused-state probe (HUD gone, stays gone 10 s).
- HUD **hidden** -> Back **shows** it. This is the toggle, not a hide.
- **Buffering/loading**: the "Buffering… / If this takes long, press Stop to exit" block
  (`:1011-1035`) is **not gated by `overlayVisible`**. Probe: with the HUD visible, system Back
  removes the transport (title gone) but `Buffering…` and the "press Stop" hint **remain**; the
  screen still looks like a HUD, and the referenced Stop is not in the primary row. Mid-play
  buffering after the HUD has auto-hidden shows the hint with **no Stop button at all**.
- **Up Next card**: Back dismisses the card; the Completed overlay appears underneath (another
  overlay, not the HUD). **Subtitle picker / adult prompt**: Back dismisses those.
- A double/held Back toggles back to shown (even number of toggles).

So the code does hide a visible HUD, but "Back" has at least four meanings and the toggle means a
Back can *show* the HUD. The 1.4.11 device case is unverified (TV off); the structural defect is
real regardless. Note also the contradiction with the on-screen arrow: the arrow labelled "Back"
**exits**, while the remote Back **toggles**.

## Story inventory (normal interactions during video playback)

Legend: OK = works; ~ = works but friction/ambiguous; X = broken/missing.

### A. Start and resume

| # | Story | Flow today | Verdict |
|---|-------|-----------|---------|
| A1 | Resume what I was watching (Home hero / Continue Watching) | Resume at saved position (manifest + caller `resumeFrom`); HUD shown at start; progress written; exit refreshes Home | OK |
| A2 | Play a movie from its detail screen | Full-screen; manifest; HUD; Resume/Start over live on the detail | OK |
| A3 | Play an episode from Series detail (`Play`, `Play all`, episode list) | Queue = all later episodes (`buildEpisodeQueue`); Up Next / skip-next / autoplay | OK, but queue includes non-playable episodes (F6) |
| A4 | Play an episode from Home's **Recently Added** row or the hero Play | `PlaybackScreen` pushed with **no queue** (`home_screen.dart:505-516`, `:404`) -> no Up Next, no skip-next, no autoplay at the end | X |
| A5 | Play a YouTube video / `Play all` | Own progress endpoint; `Play all` queue -> Up Next/skip-next; single video has no next | OK |
| A6 | Play an Adult item | Own stream/progress; HUD; keep/delete prompt at 90% (F8) | OK (dead row 1924 retired in `42014cf5`) |
| A7 | Start a title whose file/stream is dead | Error overlay after player failure; auto-retries (up to 6, ~1 min budget); Retry/Back | ~ (F5) |

### B. Watching (HUD hidden)

| # | Story | Flow today | Verdict |
|---|-------|-----------|---------|
| B1 | Pause / resume | Remote Play/Pause key toggles immediately. OK only **shows the HUD** (a second OK on Play/Pause pauses). Paused HUD never auto-hides; Back hides it (paused); stays hidden | ~ |
| B2 | Seek back/forward | Left/Right: 10 s -> 30 -> 60 -> 120 -> 300 s while pressed within 1.5 s; toast shows only the delta (`+30s`) for 1.2 s, no position; focus stays on the root | ~ |
| B3 | Get the controls back | Any key except Left/Right (which seek) or Back (toggles); Up/Down/OK all show the HUD | ~ |
| B4 | Read the clock / subtitles | Clock top-right; subtitles lift while the HUD is visible and return to the bottom padding when hidden | OK |
| B5 | Volume | TV/AVR remote only; no app volume/OSD | n/a |
| B6 | Buffering stall mid-playback | "Buffering… / press Stop to exit" appears over the player; if the HUD was hidden there is no Stop on screen; Back shows the HUD; if the HUD was visible, Back hides only the transport, the buffering block stays | X |
| B7 | Pause and leave the room | HUD stays (paused never auto-hides); paused frame stays; box display never sleeps (device setting); no screensaver/auto-Home | ~ |
| B8 | Watch the video end | Up Next card (autoplay on + next) or Completed overlay | ~ (F7) |

### C. HUD (visible)

| # | Story | Flow today | Verdict |
|---|-------|-----------|---------|
| C1 | Move focus | Entry Play/Pause; Right walks forward/next/CC then jumps to Sync -> Stop; Up from Play/Pause -> top-left arrow; Down does nothing; Left from rewind -> arrow | ~ (F4) |
| C2 | Play / pause via the button | OK on focused Play/Pause | OK |
| C3 | Rewind / forward 10 s | Focused buttons; same row | OK |
| C4 | Scrub the seek bar | **Pointer-only** (`ExcludeFocus`, `:1932-1965`); no remote focus, no D-pad scrub; seeking is only the hidden-arrow path or the +/-10 buttons | X (F3) |
| C5 | Subtitles on/off | CC icon (on/off state) -> picker (`Off` + tracks, selected row focused) -> applies, closes, HUD shown; Back closes picker | OK (choice not remembered for the next episode) |
| C6 | Sync subtitles | `Sync` toggle -> panel `-5/-1/-0.5/+0.5/+1/+5 s`, Reset, Hide sync; resets per media | OK (not persisted; panel is a separate stop) |
| C7 | Skip to the next episode | `skip_next` appears when a queue exists; Select starts it immediately; same missing-next risk as F6 | ~ |
| C8 | Stop / exit | Top-bar Stop pill (4-6 presses from entry), top-left arrow (2 presses, unlabeled, exits), remote Back (does not exit), MEDIA_STOP (1, if present) | X (owner-named; F1) |
| C9 | Hide the HUD | Back while visible; any other key resets the 5 s timer | OK |
| C10 | Media keys | Play/Pause toggles + shows HUD; FF/RW +/-30 s; Stop exits | OK if the remote has them |

### D. End of video

| # | Story | Flow today | Verdict |
|---|-------|-----------|---------|
| D1 | Autoplay on, next exists | At completion: Up Next card, 15 s countdown, **Play now autofocused** / Cancel; arrows/Back cancel the countdown; Select on Play now starts immediately; expiry plays next | ~ (F7) |
| D2 | Autoplay off / no next / cancelled | Completed overlay: **Replay autofocused**, Next Episode (if next), Back; Back exits; OK replays | ~ (F7) |
| D3 | Decline the next episode | Back on Up Next dismisses the card -> Completed overlay; then Back exits (2 presses) | ~ |
| D4 | Adult item ends / crosses 90% | Keep/Delete/Later prompt; Keep focused; Delete asks one confirmation; Back = Later; item stays in the undecided list; Delete exits | OK |
| D5 | Finish the last playable episode of a series | Queue includes metadata-only episodes -> The Expanse `S04E10` would offer `S05E01` (S5/S6 have 0 files); Up Next/skip-next/Next Episode try to open it and fail | X (F6, imminent) |
| D6 | Movie ends / queue exhausted | Completed overlay (Replay/Back) | OK |

### E. Leaving playback

| # | Story | Flow today | Verdict |
|---|-------|-----------|---------|
| E1 | Exit with the remote | Back (toggle, never exits), Stop (5 presses from hidden), arrow (3 from hidden), MEDIA_STOP (1 if present) | X (F1) |
| E2 | Exit from a prompt | Back dismisses the picker / Up Next / adult prompt; Completed and Error: Back exits | ~ (F2) |
| E3 | Return where I came from, progress saved, Home fresh | `_exitPlayback`: stop -> final progress report -> invalidate Continue Watching -> pop; detail reloads | OK |
| E4 | Home/background/power during playback | No `AppLifecycleListener` in the playback path; the app is the HOME launcher; unverified on device | ? |

### F. Missing normal stories

| # | Story | Flow today | Verdict |
|---|-------|-----------|---------|
| F1 | Switch audio language | No audio control; auto English-first else first (`selectDefaultAudioTrackIndex`); `PlaybackService.selectAudio` exists but is unused | X |
| F2 | Restart from the beginning mid-video | No control. Only hidden Left acceleration (many presses); "Start over" exists only on Movie detail (`movie_detail_screen.dart:231`) | X |
| F3 | See what is next / go back one item | Only the Up Next card at the end; no queue list, no previous; skip-next in the HUD | ~ |
| F4 | Know the result of a seek | Hidden seek toast shows the delta only; the seek bar is hidden while seeking | ~ |

## Findings, ranked

**F1 (owner-named, P1 UX) — Exit is buried and contradictory.**
Remote Back never exits during normal playback; Stop is a top-bar pill outside the transport row and
absent while the HUD is hidden; the fastest exit is an unlabeled arrow that exits while "Back" hides
the HUD; MEDIA_STOP is the only 1-press exit and probably not on the remote. Exit costs measured:
3-5 presses from the hidden state, 2-4 from a visible HUD. Fix: one Back model (F2) + a labelled
Stop in the primary transport row; drop the top-left arrow (or make it the Stop); keep the explicit
Stop as the on-screen exit.

**F2 (owner-named, P1 UX) — Back is a state-dependent toggle with four meanings.**
visible -> hide; hidden -> show; modal -> dismiss; completed/error -> exit. The buffering block is
not gated by overlay visibility and survives Back (probe); the toggle plus a held/double Back can
end shown; the arrow labelled "Back" exits. Recommended contract: **Back steps back one level** —
modal -> dismiss; HUD visible -> hide; HUD hidden -> exit playback (save position). Stop/MEDIA_STOP
always exit. This makes Back hide a visible HUD *and* makes leaving one press from normal viewing,
and it removes the toggle surprise. (Owner decision: this changes the 2026-11-08 "Back toggles HUD"
decision; the old complaint was Back ending the video while the HUD was up, which this still fixes.)

**F3 (P1 UX) — The seek bar is decorative; seeking is blind.**
`_SeekBar` is `ExcludeFocus`; the visible bar cannot be focused or scrubbed with the remote. The
only D-pad seek is the hidden-HUD Left/Right path, which changes meaning depending on the 5 s
auto-hide; its toast shows only `+10s`, never the resulting time. Fix: focusable/scrubbable seek
bar (Left/Right adjust, show the resulting position); include the resulting position in the hidden
seek toast; consider 8 s auto-hide.

**F4 (P2 UX) — Focus traversal is accidental.**
Entry Play/Pause; Down does nothing; Up lands on the top-left arrow; Right from CC jumps to the top
bar; Stop needs a specific path. The top bar and transport row do not read as one 2-row grid. Fix
with F1/F3: a deterministic two-row focus grid (transport row: rewind/play/forward/[next]/CC/Stop;
top: Sync/title/clock as info), Up/Down reaching the top row, no dead ends.

**F5 (P2 UX) — Buffering/error states live outside the HUD state machine.**
Buffering hint references a Stop that may not be on screen and the block survives Back; the error
overlay appears on every failed open attempt while auto-retries run in the background (up to 6,
~1 min) so the screen can alternate error/buffering; Retry is autofocused and competes with the
in-flight retry. Fix: a "Reconnecting…" state while retries remain, final error screen only after
the budget; dynamic hint (`Back to exit` when the HUD is hidden; `Stop to exit` when visible) or just
keep the HUD shown during buffering.

**F6 (P1 functional, latent/imminent) — Queue includes non-playable episodes; Home episode starts
have no queue.**
`buildEpisodeQueue` (`playback_queue.dart:48-82`) takes every episode after the current one, with
no `effectiveHasFile` filter. The Expanse's S5 (10) and S6 (6) are metadata-only; finishing
`S04E10` offers/auto-starts `S05E01`, which has no file -> error overlay. Also, episodes started
from Home's Recently Added row/hero pass no queue, so they never get Up Next/skip-next. Fix: filter
the queue to playable episodes; pass the queue on every episode entry; tests for both.

**F7 (P2, owner decision) — End-of-video defaults.**
Up Next autofocuses **Play now** while claiming "any key cancels" (Select does not cancel; it
starts the next episode; arrows/Back cancel). Completed autofocuses **Replay** (a stray OK replays;
Back exits). Decide the safe defaults: e.g. Completed -> Back (leave) or Next Episode focused;
Up Next -> Cancel focused (2026-11-19 ledger recorded Cancel), or keep Play now.

**F8 (P2) — Missing normal player capabilities.**
Audio-track picker (service support exists); restart-from-beginning inside playback; queue
overview/previous; subtitles quick off/on and remembering the choice across episodes; subtitle
sync persistence; pause/leave behaviour (no dim/screensaver; box never sleeps). Also the
`AppLifecycleListener` question (Home/background during playback) is unverified.

## Proposed target contract (to confirm before implementing)

| Key | HUD hidden | HUD visible | Modal / end |
|-----|-----------|-------------|-------------|
| Back | **Exit playback** (save position) | **Hide HUD** | dismiss prompt / exit (Completed, Error) |
| OK | Show HUD | Activate focused control | activate |
| Left/Right | Seek -/+10 s (accelerating; toast shows resulting time) | Move focus; scrub if seek bar focused | modal's own |
| Up/Down | Show HUD | Move focus (two-row grid) | modal's own |
| Play/Pause, FF/RW, Stop (media keys) | as today | as today | Stop exits |
| Stop (primary row, labelled) | n/a | exit (Select) | n/a |

Also: auto-hide 8 s while playing (paused/buffering never), buffering "Reconnecting…" + accurate
hint, queue filter + Home queue, focus defaults (owner decision), optionally audio picker and
standard HUD "restart"/skip-back.

Owner decisions needed: (1) Back contract above (recommended) vs keep the toggle and just expose
Stop/exit; (2) end-screen default focus; (3) whether to add audio-track selection and
restart-from-beginning now.

## Re-verification on the device (pending)

1. Back with the HUD visible on 1.4.11: does it hide? (and with the video paused/buffering).
2. Exit walks from hidden and visible; the buffering overlay + Back case.
3. The Expanse S04E10 queue / The Expanse S05 metadata-only case once S4 is finished.
