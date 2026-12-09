# The WebTorrent client must not starve the event loop — Plan

Spec: `spec.md`.

## Phase 1 — Bound the client and prove it live [checkpoint: TBD]

- [x] Task: Write the failing WebTorrent-bounds test — 7e2f7bb4
      `TorrentManager.initialize()` must construct the WebTorrent client with `WEBTORRENT_OPTIONS`
      (`maxConns: 15`, `utp: false`, `lsd: false`, `natUpnp: false`, `natPmp: false`). Red against
      HEAD: the constructor is called with no arguments.
- [x] Task: Bound the client with `WEBTORRENT_OPTIONS` — 7e2f7bb4
      Add `WEBTORRENT_OPTIONS` in `server/src/services/TorrentManager.ts` and pass it to the client.
- [x] Task: Measure — Phase 1 verification — 7e2f7bb4
      `npx vitest run server/src/services/TorrentManager.test.ts` + server tsc.
      Evidence: TorrentManager suite **59 passed** (TorrentManager+SeedingProtector 80 passed),
      `npx tsc -p server/tsconfig.json --noEmit` clean.
- [~] Task: Live verification: restart the engine, unpause the seeding torrents, measure the
      instantaneous CPU (jiffies/5 s) and health latency; confirm a normal acquisition still works.
      Engine restarted on the fixed build (health 200; instantaneous CPU **0 jiffies/5 s**) and the
      paused rows stay paused, but `PATCH /api/torrents/:hash/resume` returns 404 for them because a
      restarted engine does not re-add paused torrents to the client — so the seeding-cost proof has
      to come from the next RSS acquisition (or a manual add). Health 3.4 ms with everything quiet.
- [ ] Task: Record the root cause, fix and measurements in the triage ledger and
      `measure/tech-debt.md`, update `measure/tracks.md`, archive this track.
