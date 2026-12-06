# Spec — Playback smoke probes must not exhaust the client-error budget

## Incident (found while triaging 2026-12-06 window, 2026-12-07)

`/config/client-errors.jsonl` holds exactly **60** records for 2026-12-06, the last one at
`2026-12-06T04:46:13.311Z` (12:46 local) — and **nothing after it**, although the owner watched
episodes on the TV through the evening (`PlaybackProgress` rows at 19:01, 21:17, 22:00, 22:04 and a
continuous "deferred while a playback session is active" engine log from 21:34 to 22:04). The 60
records are 59 `smoke` frame probes plus 1 real `http` failure; 60 is exactly
`ErrorReporter.maxReportsPerSession`.

## Root cause

`clients/mediarr-client/lib/shared/services/error_reporter.dart:19,41,77-80` — one budget
(`maxReportsPerSession = 60`) is shared by every severity, and the playback screen emits a `smoke`
frame probe **every 30 s** (`playback_screen.dart:283-302`). Thirty minutes of playback therefore
spends the entire budget on diagnostics, after which `canReport` is false and **real failures are
dropped silently for the rest of the app process** — the triage loop then looks healthy because the
server sees nothing.

Data: 2026-11-28 (110), 2026-12-05 (120) are two exhausted 60-report processes; 2026-12-06 is a
single exhausted process whose evening session is missing entirely.

## Requirement

A `smoke` (playback diagnostics) report must never consume the per-session budget that real failures
need. Real-failure flooding must still be capped, and smoke volume must still be bounded (it writes
to the server log every 30 s while playback is open).

## Design

- Two independent per-session budgets in `ErrorReporter`:
  - `maxReportsPerSession` (default **60**) — non-`smoke` severities only (unchanged semantics for
    every existing caller and test).
  - `maxSmokeReportsPerSession` (default **480** — four hours of 30 s probes) — `severity == 'smoke'`
    only.
- `report()` checks the matching budget, increments only the matching counter, and keeps the
  existing fingerprint dedupe for both.
- `canReport` keeps meaning "real failures may still be reported" (used by tests and callers); add
  `canReportSmoke` for symmetry.
- Unit test: a smoke flood (more than its budget) must leave the real-failure budget intact, and the
  smoke count must still be capped.

## Acceptance

- Red before green: the new test fails against HEAD (smoke reports consume the real budget, so the
  later real failure is dropped).
- `flutter test --no-pub test/shared/services/error_reporter_test.dart` green; full client suite
  green; `flutter analyze --no-pub` clean.
- Shipped as the next APK (164 / 1.4.6): built, published, installed on the TV, HOME re-asserted;
  the installed build's next playback session produces smoke records **after** 60 reports.
- Recorded in the triage ledger, `measure/tracks.md` updated, track archived.
