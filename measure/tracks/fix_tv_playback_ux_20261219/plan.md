# TV playback UX / HUD — Plan

Spec: [spec.md](./spec.md). Review: [device-20261107/playback-ux-flow-review-20261218.md](../../../device-20261107/playback-ux-flow-review-20261218.md).

## Phase 1 — Remote contract: Back, Stop, buffering/error [checkpoint: ffed6758]

- [x] Task: Back steps back (modal → dismiss; HUD visible → hide; HUD hidden → exit); Stop moves into the transport row; remove the HUD top-left Back arrow and duplicate top-bar Stop — ffed6758
      `_handleKeyEvent` goBack/escape and `PopScope.onPopInvokedWithResult` both read live
      `overlayVisible`: visible → `hideOverlay()`, hidden → `_exitPlayback()` (stop + final progress +
      invalidate + pop). Modals keep their Back (adult prompt = Later, picker closes, Up Next →
      Completed). The HUD top bar is now title + clock + Sync; the labelled Stop pill moved to the
      end of the transport row (after CC); the top-left arrow was removed. Focus probe: Up → seek
      bar, Up → Sync, Down → seek bar, Down → Play/Pause; Right from Play/Pause → forward → next →
      CC → Stop → Sync. Stop is now 3–4 Rights from entry (no longer 5–6) and Back is the 1-press
      exit from hidden.
- [x] Task: Buffering hint names the on-screen exit; open errors retry under the buffering overlay and show the error screen only when the retry budget is exhausted — ffed6758
      Buffering/loading hint is `press Stop to exit` when `overlayVisible`, `press Back to exit`
      when hidden. Player errors: while `_openRetries < maxOpenRetries` the status stays
      `buffering` (no error overlay) and the retry is scheduled; only the failure after the budget
      is spent sets `error` (Retry/Back). The `player error:` reports still ship to the log for
      every attempt. Error-screen test uses `maxOpenRetries: 0`; a service test pins
      buffering→error.

## Phase 2 — Seek and focus [checkpoint: ffed6758]

- [x] Task: Focusable seek bar scrubs ±10 s with the D-pad; hidden seek toast includes the resulting position; traversal order verified — ffed6758
      `_SeekBar` is wrapped in a `FocusableAction` (`debugLabel: PlaybackScreen.seekBar`,
      `onArrowLeft`/`onArrowRight` → `seekRelative(±10s)`, `onSelect` → togglePlayPause); the
      Slider stays `ExcludeFocus` and pointer-draggable. `seekWithFeedback` now emits
      `+30s · 00:40`; **found and fixed a pre-existing bug**: `PlaybackState.copyWith` never copied
      `seekToast`, so the hidden-seek toast had never rendered. `clearSeekToast` added; a new play
      clears it. `formatPlaybackClock` added.
- [x] Task: Update/extend HUD tests for the new contract, seek bar and traversal — ffed6758
      `playback_hud_lifecycle_test` now pins step-back (visible Back hides); `playback_focus_traps`
      adds a `FR-4 Back steps back` group (escape + system Back from hidden exit; visible
      hide → exit; Stop row exits; no Back arrow) and uses `maxOpenRetries` for the error test;
      `overlay_navigation_test` adds seek-bar scrub + top-row and Stop-reachability tests;
      `playback_hud_review_test` adds the hidden-buffering hint test; `playback_seek_acceleration_test`
      asserts the toast position; `autoplay_test`, `youtube_queue_test` and
      `playback_screen_queue_reinit_test` get the TV's 1280×720 viewport (the 6-control row needed
      the real TV width; the old 800 px default overflowed by 77 px).

## Phase 3 — Queue and Home episode entry [checkpoint: ffed6758]

- [x] Task: `buildEpisodeQueue` keeps only playable episodes; `LibraryItem` parses `seriesId`; Home episode starts build the queue — ffed6758
      `playback_queue.dart`: `.where((entry) => entry.episode.effectiveHasFile)` after the current
      episode. `LibraryItem.seriesId` parsed/serialized (the episode feed already sends it; no
      server change). Home `_episodeQueue` helper fetches the series detail (best-effort) and is used
      by `_openLibraryItem` (episode branch) and `_playHero` (episode hero; made async).
- [x] Task: Tests for the queue filter, library item seriesId and Home queue path — ffed6758
      `autoplay_test` adds skip-missing + The Expanse S04E10→S05/S06 empty queue tests;
      `library_item_test` asserts seriesId; new `home_episode_queue_test` starts S01E01 from the
      New in Episodes row and asserts the fetched series + queue `[102, 103]` (skipping missing
      S01E04). 215 tests green in the playback/home-queue/library run; `flutter analyze`: clean.

## Phase 4 — Verify and ship [checkpoint: TBD]

- [~] Task: Full `flutter test --no-pub` + `flutter analyze --no-pub`; build/publish/install APK 1.4.12/170; HOME re-assert; TV verification of Back/Stop/seek/focus
      The owner started watching episode 1663 on 1.4.11 at ~07:15 while the targeted tests ran;
      only `playback-frames` smoke records were logged (no errors). The full suite, release build
      and install wait for confirmed idle (`playing:false` twice, 5 s apart) so the owner's
      playback is not disturbed.
- [ ] Task: Archive this track and update `measure/tracks.md`
