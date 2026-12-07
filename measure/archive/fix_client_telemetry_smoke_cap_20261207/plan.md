# Playback smoke probes must not exhaust the client-error budget — Plan

Spec: `spec.md`.

## Phase 1 — Separate the smoke budget from the failure budget [checkpoint: TBD]

- [x] Task: Write the failing reporter test for the smoke budget — 8d281bb
      `clients/mediarr-client/test/shared/services/error_reporter_test.dart`: a smoke flood beyond
      its own budget must not spend the real-failure budget (a real failure reported afterwards is
      still delivered), and the smoke count itself stays capped. Red confirmed against HEAD: the
      real failure was dropped once the single 60-report budget was spent on smoke.
- [x] Task: Split the smoke and failure budgets in `error_reporter.dart` — 8d281bb
      `clients/mediarr-client/lib/shared/services/error_reporter.dart`
      (`maxSmokeReportsPerSession` = 480, `canReportSmoke`, severity-aware check/increment).
- [x] Task: Measure — User Manual Verification 'Phase 1' — 8d281bb
      `flutter test --no-pub` for the reporter suite and the full client suite, `flutter analyze
      --no-pub`. Evidence: `error_reporter_test.dart` 7/7, full client suite **637 passed**,
      `flutter analyze --no-pub` **No issues found**.
- [x] Task: Ship the fix — build APK 164 / 1.4.6, published + installed — 62ad3db8
      `automation/scripts/publish-client-update.sh`, install on the TV and re-assert HOME with
      `automation/scripts/tv-launcher-recover.sh`; verify the installed build logs smoke records past
      the 60th report of its process. Built + published 2026-12-07 07:45 (sha256 `714f3a22…`, manifest
      versionCode 164); **installed 2026-12-07 19:00** (`adb install -r` Success on
      `192.168.10.60:5555`, `dumpsys` reports `versionCode=164 / versionName=1.4.6`, HOME re-asserted
      to `com.mediarr.mediarr_client/.MainActivity`). **Live check passed** the same evening: the
      first 1.4.6 session logged **62 smoke probes in one process** (`versionCode:164`,
      19:01:56→19:32:26 local, one probe per 30 s), i.e. two past the 60-record ceiling that
      previously silenced telemetry — real failures now keep their budget for the whole session.

## Phase 2 — Record and close

- [x] Task: Record the incident/fix in the triage ledger
      (`measure/tracks/chore_client_error_triage_20261128/plan.md`), update `measure/tracks.md` and
      archive this track. Ledger row carries the install + 62-probe live verification; this folder
      moves to `measure/archive/fix_client_telemetry_smoke_cap_20261207/`.
