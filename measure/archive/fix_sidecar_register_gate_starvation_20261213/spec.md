# Spec — Sidecar registration must not be starved by the heavy-job gate

## Incident

Friction ledger, 2026-12-06 **and** again 2026-12-12 (open, 3720 s wasted — the largest open entry):
a `.zho.srt` sidecar placed beside a filed video is invisible to the client until the next full
library scan (18:00), because the dedicated `subtitle-sidecar-register` job never gets to run.
The TV shows 无字幕 for content that already carries a verified bilingual sidecar.

Measured live 2026-12-13 02:03–03:03 (nightly ASR batch running):
`VariantSubtitleTrack` rows for American Dad S04E09/E10 = **0** while the sidecars existed on disk
since 02:35 / 02:44. Last real register sweep (`durationMs > 2000`) = **01:53**. Every tick since was
deferred in 1–14 ms:

```
subtitle-sidecar-register 02:03 14ms  02:23 0ms  02:33 10ms  02:43 2ms  02:53 1ms  03:03 3ms
journalctl: "subtitle-sidecar-register: deferred while subtitle-sync is running a heavy maintenance pass."
journalctl: "subtitle-sidecar-register: deferred while folder-import is running a heavy maintenance pass."
```

## Root cause

`runExclusiveHeavyJob` (HeavyJobGate) is single-flight and *skips* a deferred job permanently for that
tick. The register job runs at `3,13,23,33,43,53`; `subtitle-sync` runs at `12,27,42,57` and takes
11–14 min of every 15 (and `folder-import` takes 4 s at `:23/:53`). The offsets collide structurally,
so during the 02:00–05:00 ASR window the register sweep is starved for hours — exactly
when the nightly pass is producing new sidecars. The gate itself is correct (it protects playback);
the defect is that a cheap, correctness-critical pass has no way to run once the gate frees.

## Requirement

A sidecar that content-verifies on disk must be registered within ~10 minutes even while a heavy
subtitle-sync/ASR pass holds the gate. The fix must not re-introduce overlapping heavy jobs (that is
what the gate exists to prevent) and must not spin.

## Design

- `HeavyJobGate.onIdle(job, callback)` — queue one callback per job name to run when the current
  heavy job releases the gate (deduped so repeated deferrals cannot pile up sweeps).
- `runExclusiveHeavyJob(..., { retryOnIdle: true })` — when deferred, queue a single retry for the
  next gate release instead of losing the cycle; the retry re-attempts and, if it loses the race,
  re-queues on the next release. Log the retry so it is traceable in `journalctl`.
- `scheduleHeavy(..., { retryOnIdle: true })` for `subtitle-sidecar-register` only. No other job
  changes behaviour (their skipped cycles are genuinely free).
- TDD: red-first `HeavyJobGate.test.ts` cases for retry-after-release and per-job dedupe.

## Acceptance

- Red-first tests pass; `npx vitest run server/src/services/HeavyJobGate.test.ts` and
  `LibraryScanService.sidecar.test.ts` green; server `tsc --noEmit` clean.
- Live: engine restarted on the fixed build; the next subtitle-sync/ASR-heavy window registers the
  pending S04E09/E10 sidecars (DB rows > 0) with a `subtitle-sidecar-register: retrying after the
  gate freed` log line, i.e. registration no longer waits for the 18:00 scan.
