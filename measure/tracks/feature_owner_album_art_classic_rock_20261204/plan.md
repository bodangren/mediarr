# Owner music follow-up: album cover art + classic-rock best-of — Plan

Spec: `spec.md`.

## Phase 1 — Cover art for the fourteen requested albums

- [~] Task: Fetch the official cover for each of the 14 albums (iTunes Search API), save `cover.jpg` in
  the album folder, embed the cover as ID3 APIC into all 125 tracks, and verify the artwork route serves
  each album.

## Phase 2 — Large classic-rock best-of

- [ ] Task: Queue and download *VA - 100 Greatest Classic Rock (2020) Mp3 320kbps* (946 MiB, 20 seeders,
  trackers on the magnet); verify the swarm; import as a Various Artists compilation (`beet import -l`
  to hardlink and keep seeding); confirm the tracks and cover are in the library.

## Phase 3 — Verify and report

- [ ] Task: Wait for the engine `music-scan`, verify the DB rows/artwork, write receipts, record the
  artwork + compilation rules in the `music-operator` skill, report to the owner and archive the track.
