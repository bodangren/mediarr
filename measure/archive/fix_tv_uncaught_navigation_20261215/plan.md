# Home navigation must not throw uncaught exceptions on a network timeout — Plan

Spec: `spec.md`.

## Phase 1 — Guard the Home navigation fetches [checkpoint: 7b8eaa1d]

- [x] Task: Write the failing widget test (Red) — 7b8eaa1d
      `test/features/home/home_open_error_test.dart`: tap a `Next up` card whose `getSeriesById`
      throws a connection timeout → no uncaught exception, no navigation, fetch attempted once, a
      second tap retries.
- [x] Task: Implement the guarded open helpers (Green) — 7b8eaa1d
      `home_screen.dart`: `try/catch` in `_openContinueWatchingDetail`, `_openSeriesById`,
      `_openLibraryItem`; failure is swallowed (Home has no Material `Scaffold` for a SnackBar —
      the first attempt asserted in the test) and the next tap retries.
- [x] Task: Verify — Phase 1 — 7b8eaa1d
      `flutter test --no-pub test/features/home/`; `flutter analyze --no-pub`.
- [x] Task: Build, publish, install the APK and verify on the TV — 7b8eaa1d
      Built **1.4.8 / 166** (59.9 MB), published (manifest sha256 `d881acfc…`, 2026-12-15T11:18Z),
      installed with `adb install -r` → `Success`, package reports `versionName=1.4.8`, HOME re-asserted
      to `com.mediarr.mediarr_client/.MainActivity`.
- [x] Task: Record in `measure/tech-debt.md` / `measure/tracks.md`, archive this track — 7b8eaa1d
