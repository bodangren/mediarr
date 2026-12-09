# The WebTorrent client must not starve the event loop — Plan

Spec: `spec.md`.

## Phase 1 — Bound the client and prove it live [checkpoint: TBD]

- [~] Task: Write the failing test — `TorrentManager.initialize()` must construct the WebTorrent
      client with `WEBTORRENT_OPTIONS` (`maxConns: 15`, `utp: false`, `lsd: false`,
      `natUpnp: false`, `natPmp: false`). Red against HEAD: the constructor is called with no
      arguments.
- [ ] Task: Add `WEBTORRENT_OPTIONS` in `TorrentManager.ts` and pass it to the client.
- [ ] Task: Measure — User Manual Verification 'Phase 1': `npx vitest run
      server/src/services/TorrentManager.test.ts` + server tsc.
- [ ] Task: Live verification: restart the engine, unpause the seeding torrents, measure the
      instantaneous CPU (jiffies/5 s) and health latency; confirm a normal acquisition still works.
- [ ] Task: Record the root cause, fix and measurements in the triage ledger and
      `measure/tech-debt.md`, update `measure/tracks.md`, archive this track.
