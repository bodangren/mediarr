# Spec — Auto-advance must not inherit the first item's resume position

## Incident (owner report, 2026-12-19 09:48)

> "Automatic next episode play has been jumping to the middle of the next Supernatural episode."

## Measured

- S02E04 (episode 1663, 42:15) was resumed from Continue Watching at **26:07** (progress 1567 s
  saved when the owner paused at 07:40); it finished at 2530/2535 s (09:47:11).
- The Up Next auto-advance opened S02E05 (episode 1668, 40:05) — which has **no** saved progress —
  and the owner saw it start in the middle (S02E04's resume), then seeked back.
- Root cause: `PlaybackScreen._playCurrentItem` (`lib/features/playback/playback_screen.dart`)
  always seeds `resumeFrom` with `widget.resumeFrom` (the route's *initial* item resume) and then
  takes `max(manifest.resume, widget.resumeFrom)`. On auto-advance `mediaId` is the next episode,
  but `widget.resumeFrom` is still the **first** episode's 26:07; the next episode's manifest resume
  is 0, so 26:07 wins. The same carryover affects YouTube "Play all" (no manifest branch, so the
  next video starts at the first video's resume) and the error screen's Retry after an
  auto-advance failure (`onRetry: _playCurrentItem`).

## Requirement

- `widget.resumeFrom` belongs to the item the viewer opened, and only to it.
- After a queue advance, the new item starts at **its own** resume: the manifest resume for that
  mediaId, or 0 when it has none. Replay stays 0. The initial item is unchanged
  (`max(manifest resume, widget.resumeFrom)`).
- The error Retry of an auto-advanced item must keep that item's own resume, not fall back to the
  first item's.

## Acceptance

- Red before green: episode auto-advance with `resumeFrom = 26:07` and no next-episode resume
  opens the next episode at 0:00; with the next episode's own manifest resume it opens there;
  Retry after a failed auto-advance open stays on the next episode's own resume; YouTube Play all
  starts the next video at 0.
- Targeted playback tests + full `flutter test --no-pub` + `flutter analyze --no-pub` clean.
- Shipped as APK **1.4.14 / 172** (build, publish, install in an idle window, HOME re-assert) and
  verified on the TV where possible; then archived.
