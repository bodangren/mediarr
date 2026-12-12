# The nightly library scan must obey the heavy-job gate — Spec

Opened 2026-12-13 from the client-error triage of 2026-12-12 21:43–21:57.

## Problem

The daily `library-scan` (02:00) is registered through `Scheduler.scheduleLibraryScan`, which calls
plain `this.schedule(...)` — it never touches `HeavyJobGate`. Every other library-wide sweep
(`subtitle-sync`, `folder-import`, `youtube-download`, thumbnails, …) is single-flight.

Measured on the live engine (`journalctl --user -u mediarr.service`, 2026-12-13 02:00–02:11):

```
02:04:53 [event-loop] stalled 10102 ms (jobs 'subtitle-sync', 'library-scan')
02:07:12 [event-loop] stalled 11458 ms (jobs 'subtitle-sync', 'library-scan')
02:08:15 [event-loop] stalled 10155 ms (jobs 'subtitle-sync', 'library-scan')
02:11:06 [event-loop] stalled 11655 ms (jobs 'subtitle-sync', 'library-scan')
02:11:43 [event-loop] stalled 11688 ms (jobs 'subtitle-sync', 'library-scan')
```

The old process also carried a session max stall of **13 261 ms**. A 10–13 s loop stall makes
`GET /api/health`, stream opens and 5 s client requests fail exactly the way the TV reported earlier
in the day (2026-12-12 21:54–21:57: `videos/1139/stream` "Failed to open", two TCP connection
timeouts, `POST /api/playback/session` and `.../progress` aborted after 5 s) — that particular burst
also coincided with a 10-minute `youtube-download` pass, so the same class of contention is the
candidate root cause.

The heavy-job gate exists because the owner requires playback to stay openable while maintenance
runs (track `fix_engine_stall_playback_20261126`, `HeavyJobGate` docblock: overlapping sweeps stalled
the loop 31.1 s and the TV could not open a stream).

## Fix

Route `library-scan` through the same `runExclusiveHeavyJob` gate, with `retryOnIdle: true`: it is a
once-a-day correctness pass, so a deferral must not silently skip the day — it waits for the gate to
free (the per-job `onIdle` retry added in `3b4e651`) and runs then.

## Acceptance

- Red-first unit test: with the gate held by another job, `scheduleLibraryScan` does not call
  `scanAll`; after the holder releases, the retry runs it exactly once.
- A scan without a gate keeps working unchanged (existing test).
- `npx vitest run server/src/services/Scheduler.test.ts` and `server/src/services/HeavyJobGate.test.ts`
  pass; `npx tsc -p server/tsconfig.json --noEmit` clean.
- Deployed engine: the next 02:00 `library-scan` does not appear beside another heavy job in a
  `[event-loop] stalled` line, and a deferral logs `retrying after the gate freed`.

## Out of scope

- Chunking the scan itself (recorded in `measure/tech-debt.md`; the gate prevents overlap, not the
  scan's own inline cost).
- The 2026-12-12 21:54 burst is triaged as P2 transient network/engine load; no client change.
