# Owner music follow-up: album cover art + classic-rock best-of — Plan

Spec: `spec.md`.

## Phase 1 — Cover art for the fourteen requested albums

- [x] Task: Fetch the official cover for each of the 14 albums (iTunes Search API), save `cover.jpg` in
  the album folder, embed the cover as ID3 APIC into all 125 tracks, and verify the artwork route serves
  each album. — 2eb0eb8c

## Phase 2 — Large classic-rock best-of

- [x] Task: Queue and download *VA - 100 Greatest Classic Rock (2020) Mp3 320kbps* (946 MiB, 20 seeders,
  trackers on the magnet); verify the swarm; import as a Various Artists compilation; confirm the tracks
  and cover are in the library. — 2eb0eb8c (TPB swarm stalled at 78.6% → downloaded the same PMEDIA
  release from its archive.org mirror with exact-size verification; filed via `beet import -A`, 100 tracks.)

## Phase 3 — Verify and report

- [x] Task: Wait for the engine `music-scan`, verify the DB rows/artwork, write receipts, record the
  artwork + compilation rules in the `music-operator` skill, report to the owner and archive the track.
  — 2eb0eb8c (22:50 scan registered `Various Artists / 100 Greatest Classic Rock / 100 tracks`, id 134;
  artwork route 200 image/jpeg 500×500; receipts written.)
