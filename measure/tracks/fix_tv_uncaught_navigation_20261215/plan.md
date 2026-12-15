# Home navigation must not throw uncaught exceptions on a network timeout — Plan

Spec: `spec.md`.

## Phase 1 — Guard the Home navigation fetches [checkpoint: pending]

- [~] Task: Write the failing widget test (Red)
      `test/features/home/home_open_error_test.dart`: tap a `Next up` card whose `getSeriesById`
      throws a connection timeout → no uncaught exception, one message, fetch attempted once.
- [ ] Task: Implement the guarded open helpers (Green)
      `home_screen.dart`: `try/catch` in `_openContinueWatchingDetail`, `_openSeriesById`,
      `_openLibraryItem`; SnackBar when still mounted.
- [ ] Task: Verify — Phase 1
      `flutter test --no-pub test/features/home/`; `flutter analyze --no-pub`.
- [ ] Task: Build, publish, install the APK and verify on the TV
      Build with the next build number, publish, install when the TV is reachable, re-assert HOME.
- [ ] Task: Record in `measure/tech-debt.md` / `measure/tracks.md`, archive this track.
