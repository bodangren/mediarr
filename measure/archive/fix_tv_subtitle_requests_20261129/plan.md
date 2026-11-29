# TV subtitle requests: queue + not-loading diagnosis — Plan

Spec: `spec.md`.

## Phase 1 — Queue and diagnosis [checkpoint: c17a9f5]

- [x] Task: Find why the client button produced no signal (provider automation on removed providers)
  and why existing American Dad S1 Chinese sidecars never loaded (languageCode `zh` vs the player's
  accepted Chinese codes). — c17a9f5
- [x] Task: Implement the durable request queue (`SubtitleRequestQueue`, `/config/subtitle-requests.jsonl`,
  latest-line-per-id resolution) and wire all five search surfaces to it. — c17a9f5
- [x] Task: Fix the player (`zh` accepted) and the server's sidecar language reconciliation; update the
  SOP docs to read the queue and diagnose before regenerating. — c17a9f5

## Phase 2 — Ship and verify

- [x] Task: Tests/typecheck/build (routes 16/16, sidecar 6/6, track selection 27/27, tsc + analyze
  clean); APK **1.4.1 / 159** published and installed; live queue verified (American Dad S1 SEASON
  request PENDING, repeat answers deduped) and the manifest now exposes the Chinese track that the
  player will auto-select. — c17a9f5
- [x] Task: Archive the track and record the lesson (subtitles are operator-acquired; diagnose before
  regenerating; the TV is the delivery surface). — c17a9f5
