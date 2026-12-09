# A previous playback screen must not steal episode progress — Plan

Spec: `spec.md`.

## Phase 1 — Always define the reporter for the current playback [checkpoint: TBD]

- [x] Task: Write the failing reporter-reset test — cf21dc12
      A `PlaybackScreen` without a reporter must clear a reporter left on the shared
      `PlaybackService` by a previous screen
      (`test/features/playback/playback_reporter_reset_test.dart`). Red against HEAD: the stale
      reporter stayed installed.
- [x] Task: Assign the progress reporter unconditionally in `PlaybackScreen` — cf21dc12
      `_playbackService.progressReporter = widget.progressReporter` (including null), plus a
      `@visibleForTesting` getter on `PlaybackService` so the regression test can see the override.
- [x] Task: Measure — Phase 1 verification — cf21dc12
      New test, playback suite and `flutter analyze --no-pub`. Evidence: regression test green,
      `flutter test --no-pub test/features/playback` **199 passed**, analyze clean.
- [~] Task: Ship APK 1.4.7 / 165: build, publish, install on the TV, re-assert HOME, and verify the
      next episode playback writes a `PlaybackProgress` row with no YouTube-progress 404s.
      Built and published (`sha256 fcdd57e9…`), installed with `adb install -r` Success,
      `dumpsys` reports `versionCode=165 / versionName=1.4.7`, HOME re-asserted to
      `com.mediarr.mediarr_client/.MainActivity`. Live check pending the next episode the owner
      plays (server should get a fresh `PlaybackProgress` row and no `/api/youtube/videos/<episode>`
      404s).
- [ ] Task: Record the incident and fix in the triage ledger, update `measure/tracks.md` and archive
      this track.
