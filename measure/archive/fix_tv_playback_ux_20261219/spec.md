# TV playback UX / HUD — Spec (2026-12-19)

Owner report 2026-12-18: *"The playback UX / HUD is not where it needs to be. Evaluate it not from a
visual standpoint, but from a usability standpoint — for instance, it has no stop button; pressing
'back' on the remote doesn't hide the HUD; etc."* Review:
`device-20261107/playback-ux-flow-review-20261218.md`. On 2026-12-19 the owner delegated the
decisions (*"You get to make decisions on all your reports"*) and asked for the work to start.

## Decisions (made by the operator)

1. **Back is a step-back key** (replaces the 2026-11-08 "Back toggles the HUD" contract):
   - a modal/prompt owns the remote: Back keeps its current meaning there (adult prompt = Later;
     subtitle picker = close; Up Next = dismiss on the Completed overlay);
   - the HUD is visible: **hide it**;
   - the HUD is hidden: **exit playback** (stop, save position, return to the previous screen).
   This is one press to leave normal viewing, one press to hide a visible HUD, and no hidden
   toggle. `MEDIA_STOP` still exits from anywhere; Completed/Error Back still exit.
2. **One obvious Stop**: a labelled **Stop** control moves into the primary transport row (after
   CC). The top-left Back arrow and the duplicate top-bar Stop pill are removed; the HUD top bar
   keeps the title, clock and Sync.
3. **The seek bar becomes remote-operable**: focusable with the D-pad; Left/Right scrub ±10 s
   while it is focused (Select toggles play/pause); the Slider stays pointer-draggable. Hidden-HUD
   Left/Right seeking stays (owner request 2026-11-19) and its toast now shows the resulting
   position (`+30s · 12:34`), not just the delta. Traversal becomes a readable grid: top bar
   (Sync) / seek bar / transport row; no dead Down from Play/Pause.
4. **Buffering/error states speak the same contract**: the loading hint names a control that is on
   screen (`press Stop to exit` when the HUD is visible, `press Back to exit` when it is hidden);
   open failures keep auto-retrying (up to 6) with the buffering overlay instead of flashing the
   error screen on every attempt — the `Couldn't play this video` screen (Retry/Back) appears only
   once the retry budget is exhausted.
5. **Queue correctness**: `buildEpisodeQueue` includes only playable episodes (`effectiveHasFile`),
   so a metadata-only next episode (The Expanse S05/S06 after S04E10) is never offered or
   auto-started. Home-started episodes (New in Episodes row; hero episode when it carries the
   series id) build the same queue. `LibraryItem` parses the `seriesId` the episode feed already
   sends.
6. **End screens unchanged** (decision: keep current defaults): Up Next autofocuses Play now,
   Completed autofocuses Replay; Back on Up Next dismisses to the Completed overlay, Back on
   Completed exits.
7. **Out of scope (deferred, recorded in the review)**: audio-track picker, restart-from-beginning
   inside playback, the end-screen focus defaults, auto-hide duration (5 s kept), the YouTube
   resume-refresh gap (separate item).

No server change is needed: the episode library feed already returns `seriesId`
(`server/src/api/routes/mediaRoutes.ts:140`).

## Acceptance

- Back: HUD hidden → exits to the caller; HUD visible → hides only; modal Back unchanged. Stop is
  in the transport row; no HUD Back arrow / duplicate Stop. Covered by widget tests.
- Seek bar: D-pad focus reaches the bar; Left/Right scrub ±10 s; Up/Down traverse to/from it; the
  hidden seek toast includes the resulting position. Covered by widget/unit tests.
- Buffering: hint matches the visible exit path; an open error retries in the background and the
  error overlay appears only when no retry remains; Retry/Back work.
- Queue: missing episodes are skipped; Home episode starts get a queue; `LibraryItem.seriesId` is
  parsed.
- `flutter test --no-pub` (full) and `flutter analyze --no-pub` clean.
- APK built, published and installed in an idle window with HOME re-asserted, and the HUD verified
  on the TV (Back hidden exit / Back visible hide / Stop / seek bar / focus traversal).
  **Supersession:** the first build **1.4.12 / 170** was installed and tested on the TV; the device
  test found that one remote Back press is delivered twice (goBack key + Android route pop), so a
  visible HUD was hidden and then exited. `579b3e37` collapses the pair with a 250 ms lock; the
  shipped build is **1.4.13 / 171**.
