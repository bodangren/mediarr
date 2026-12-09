# Spec — A previous YouTube playback screen must not steal episode progress

## Incident

Triage 2026-12-09 20:13: `POST /api/youtube/videos/1555/progress` and `.../1560/progress` returned
`404 NOT_FOUND Video not found` while the owner was watching television. Both ids are **Episode**
rows (`Dead in the Water`, `Phantom Traveler` — Supernatural S1E3/E4); no `YoutubeVideo` row has ever
had them (`sqlite_sequence.seq = 1128`). `PlaybackProgress` has **no rows updated at all** during the
watching window, so episode watch progress was silently lost (Continue Watching does not advance).

## Root cause

`PlaybackService` is a **single app-wide provider** (`playbackServiceProvider`,
`playback_service.dart:1077`) and playback screens install a reporter override on it:

```dart
// playback_screen.dart:255-258
_playbackService = ref.read(playbackServiceProvider.notifier);
if (widget.progressReporter != null) {
  _playbackService.progressReporter = widget.progressReporter;
}
```

Only non-null reporters are written, so the YouTube reporter installed by a previous
`openYoutubePlayback` screen **survives** into the next playback. When a normal episode/movie screen
opens (no override), the shared service still holds the stale YouTube closure; its 10-second
progress timer then posts the episode's `mediaId` to `/api/youtube/videos/<id>/progress` — a 404, and
the episode's real progress is never written. The stack in every record proves the YouTube closure
(`playback_navigation.dart:93`) was the reporter.

## Requirement

A playback screen must always define the progress reporter for its own playback: when it has no
override the service must hold **no** override, so the default type-aware reporting path runs.

## Design

- `playback_screen.dart`: assign unconditionally — `_playbackService.progressReporter =
  widget.progressReporter;`.
- Expose the current override for tests (`@visibleForTesting` getter on `PlaybackService`).
- Regression test: pre-load a fake reporter on the shared service, pump a `PlaybackScreen` without a
  reporter, and assert the override is cleared (red first: it stays installed).

## Acceptance

- Red-first test in `test/features/playback/playback_reporter_reset_test.dart`.
- `flutter test --no-pub` for the playback suites and `flutter analyze --no-pub` clean.
- Shipped as APK **1.4.7 / 165**, installed on the TV with HOME re-asserted; after the next episode
  playback the server has a fresh `PlaybackProgress` row for that episode and no more
  `/api/youtube/videos/<episode>/progress` 404s.
