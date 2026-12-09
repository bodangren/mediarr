# Spec — The internal WebTorrent client must not starve the engine's event loop

## Incident

Triage 2026-12-08 19:27: the TV logged two `POST /api/playback/session :: receiveTimeout after 4 s`
errors during a live viewing session. The engine held **~90 % of one core**, logged `[event-loop]
stalled` lines of 2–6 s (13 s max) and answered `GET /api/playback/session` after 2.4 s.

A V8 CPU profile of the running process (inspector, 6 s sample) put the burn entirely inside the
WebTorrent client: `garbage collector 41 %`, `createUnsafeBuffer 20 %`, `lib/decode`,
`lib/peer`, `lib/rarity-map`, `torrent.js:_drain`.

## Root cause

`TorrentManager.initialize()` constructs `new WebTorrent()` with **no options**
(`server/src/services/TorrentManager.ts:122`), so the client runs with webtorrent's defaults:
`maxConns 55`, uTP, **local service discovery**, and **UPnP/PMP NAT traversal**. While *seeding*
three completed torrents at 1–5 kB/s the client churns buffers and peer state continuously (the
trackers in those torrents are often dead, so announce retries never settle).

Measured twice: pausing every seeding torrent through the engine's own route dropped the process
from ~532 CPU-jiffies per 5 s (≈106 % of a core) to **24 (≈5 %)**. Reproduced again on 2026-12-09
with two fresh RSS torrents.

## Requirement

The internal torrent client must be constructed with bounded, quiet networking: a small connection
cap and no discovery/NAT-traversal machinery that does not contribute to acquisition through
trackers. Seeding must not consume a core. Acquisition (RSS/wanted magnet and torrent-file adds)
must keep working.

## Design

- Export `WEBTORRENT_OPTIONS` from `TorrentManager.ts` and pass it to the client:
  `maxConns: 15`, `utp: false`, `lsd: false`, `natUpnp: false`, `natPmp: false`.
- Unit test: `initialize()` must construct the client with those bounded options (red first — the
  current code passes none).
- Live: restart the engine, unpause the seeding torrents, and verify CPU stays low with the torrents
  seeding again; then confirm an acquisition still completes.

## Acceptance

- Red-first test in `TorrentManager.test.ts` passes.
- Server suite green, `npx tsc -p server/tsconfig.json --noEmit` clean.
- Live: seeding torrents resumed and the engine's instantaneous CPU is in the low single digits;
  health answers in milliseconds.
