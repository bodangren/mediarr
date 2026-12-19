# TV playback UX — verification (1.4.13 / 171, 2026-12-19 08:31–08:36)

Track `fix_tv_playback_ux_20261219`, Phase 4. The owner paused Supernatural S02E04 at 26:07
(progress 1567/2535 saved) at ~07:40; the TV stayed idle long enough for the full gate, the builds,
the installs and the HUD checks, which used the YouTube library only.

## What was shipped, in two builds

1. **1.4.12 / 170** — built 08:08, published 08:09, installed 08:10 on the idle TV with HOME
   re-asserted (`versionName=1.4.12`, `versionCode=170`). HUD checks on it showed the new layout
   works, **but** a device test found a defect: **one remote Back press with the HUD visible exited
   playback** instead of only hiding the HUD.
2. **1.4.13 / 171** — fixed that in `579b3e37`: the X96 remote delivers one Back press **twice**
   (a `goBack` key event and the Android route pop). With both handlers reading live state, the
   pair hid the HUD and then exited; the old toggle hid and then re-showed, which is the owner's
   original "pressing Back doesn't hide the HUD" report. All Back semantics now live in one
   `_handleBackPress()` called by both paths, with a 250 ms lock that collapses the pair into one
   press. Tests pin key+pop and pop+key as one step (hide only) and a later Back as the exit.
   Built 08:29, published 08:30, installed 08:31 on the idle TV (`playing:false` twice, 5 s
   apart), HOME re-asserted, `versionName=1.4.13` / `versionCode=171`; HOME resolves to
   `com.mediarr.mediarr_client/.MainActivity` (`isDefault=true`).
   Gate before the build: `flutter analyze --no-pub` clean, full `flutter test --no-pub` **691
   passed** (was 678; +13 for the playback work).

## Device checks on 1.4.13 (YouTube "Jim Cramer Shocks On Tesla & SpaceX", 10:46)

Captures: `device-20261107/screenshots/after-1.4.13/`. Note: the thin player bar at the very bottom
of the YouTube frames ("00:07 / 01:21", gear, fullscreen) is **inside the downloaded video**
(CNBC clip recording — verified by extracting frame 7 s with ffmpeg); it is not app UI.

| Check | Result | Evidence |
|---|---|---|
| New HUD: title top-left, **no Back arrow**, clock + Sync top-right, seek bar, transport row `rewind 10 / play-pause / forward 10 / CC / Stop` (Stop in the row) | Confirmed (buffering state; hint says "press Stop to exit" because the HUD is visible) | `12_playback_hud.png` |
| Up from Play/Pause focuses the **seek bar** (focus ring around the bar) | Confirmed | `12_playback_seekbar_focus.png` |
| Hidden-HUD seek feedback: a D-pad Right while the HUD is hidden shows **`+10s · 00:27`** (resulting position) and the buffering hint switches to **"press Back to exit"** | Confirmed (the seek triggered a short buffer, which also showed the hidden-state hint) | `12_playback_hidden_seek_toast.png` |
| Back with the HUD visible: **hides only** (session stays `playing:true`; HUD gone) | Confirmed on 1.4.13 after the dedupe fix (HUD forced visible with Up before the press) | `12_playback_back_hides_hud.png` |
| Next Back with the HUD hidden: **exits** to YouTube (session `playing:false`/paused) | Confirmed | `12_playback_back_exits.png` |
| Stop in the transport row exits | Row layout + focus reachability confirmed on device (3 Rights from Play/Pause for a single video; 4 with a next item) and covered by widget tests; a device Select-on-Stop attempt was not captured cleanly (the YouTube screen had scrolled; my tap hit another card and started a different video, which I stopped) | HUD photo + `playback_focus_traps_test` / `overlay_navigation_test` |
| Hidden-buffering hint / reconnect / error-after-retries | Covered by widget + service tests, not separately re-triggered on device | tests |
| HUD Back/Stop on a paused/playing video, seek bar scrub, queue filter, Home episode queue | Tests (215 targeted + full 691); `Home episode queue` and queue-skip exercised in `autoplay_test` / `home_episode_queue_test` | tests |

While checking the TV, the 1.4.12 install restarted the app (the paused Supernatural screen is
preserved by progress, not by the open route); the 1.4.13 verification used YouTube only and never
touched the Supernatural progress row.

## Device blocker note used earlier

The TV was off from 22:33 (2026-12-18) until ~05:55 (2026-12-19); the 1.4.11 captures and archive
were completed at 05:57–06:14. The 1.4.12/1.4.13 builds were made after the owner paused at 07:40
and returned "TV is on, and you should start work".

## Incident after the install (08:45, separate triage)

At 08:45:16 the 1.4.13 client logged 2 HTTP **connect** timeouts (5 s: `POST
/api/youtube/videos/1151/progress`, `POST /api/playback/session`) and `Health check failed: server
unreachable`, then flushed a burst of queued `playback-frames` telemetry while watching YouTube
video 1151. The engine stayed up (PID unchanged since 22:42) with sub-second event-loop stalls
during a `subtitle-sync` heavy pass (08:30–08:47); the TV's Wi-Fi/adb link is currently slow/flaky
(ping RTT ~100 ms; wireless adb dropped at ~09:02 and reconnected). Triaged in the triage ledger
(transient connectivity/engine-load connect timeouts; no code change here; subtitle-sync
playback-deferral noted as a follow-up).
