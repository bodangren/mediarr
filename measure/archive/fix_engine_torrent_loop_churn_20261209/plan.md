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
- [x] Task: Live verification: restart the engine, unpause the seeding torrents, measure the
      instantaneous CPU and health latency; confirm a normal acquisition still works. — 7e2f7bb4
      Engine restarted on the fixed build; the paused rows stayed paused (`PATCH …/resume` 404s —
      a restarted engine does not re-add paused torrents), so the proof came from the next RSS
      acquisition: torrent 11 started **seeding at 1.5 MB/s** and the real worker process
      (`pgrep -P <main>`) used **57 CPU-jiffies per 10 s ≈ 5.7 % of one core** with health at
      **1–8 ms**, versus ~106 % of a core before the fix while seeding at 1–5 kB/s. Acquisition
      succeeded with the bounded client (the torrent downloaded then seeded).
- [x] Task: Record the root cause, fix and measurements in the triage ledger and
      `measure/tech-debt.md`, update `measure/tracks.md`, archive this track.
