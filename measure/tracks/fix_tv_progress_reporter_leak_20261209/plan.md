# A previous playback screen must not steal episode progress — Plan

Spec: `spec.md`.

## Phase 1 — Always define the reporter for the current playback [checkpoint: TBD]

- [~] Task: Write the failing test — a `PlaybackScreen` without a reporter must clear a reporter
      left on the shared `PlaybackService` by a previous screen
      (`test/features/playback/playback_reporter_reset_test.dart`). Red against HEAD: the stale
      reporter stays installed.
- [ ] Task: Fix `playback_screen.dart` (assign `_playbackService.progressReporter =
      widget.progressReporter` unconditionally) and expose the override for tests.
- [ ] Task: Measure — User Manual Verification 'Phase 1': the new test, the playback suite and
      `flutter analyze --no-pub`.
- [ ] Task: Ship APK 1.4.7 / 165: build, publish, install on the TV, re-assert HOME, and verify the
      next episode playback writes a `PlaybackProgress` row with no YouTube-progress 404s.
- [ ] Task: Record the incident and fix in the triage ledger, update `measure/tracks.md` and archive
      this track.
