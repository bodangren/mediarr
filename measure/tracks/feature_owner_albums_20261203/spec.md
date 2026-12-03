# Spec — Owner-requested album acquisition (Metallica, Megadeth, Iron Maiden, Brad Sucks)

## Owner request (2026-12-03)

> *"I want the first four albums from metallica, megadeth, iron maiden. I want the first two from
> Brad Sucks."*

## Interpretation (release order, canonical studio albums)

| Artist | Albums (year, tracks) |
| --- | --- |
| Metallica | *Kill 'Em All* (1983, 10), *Ride the Lightning* (1984, 8), *Master of Puppets* (1986, 8), *...And Justice for All* (1988, 9) |
| Megadeth | *Killing Is My Business... and Business Is Good!* (1985, 8), *Peace Sells... but Who's Buying?* (1986, 8), *So Far, So Good... So What!* (1988, 8), *Rust in Peace* (1990, 9) |
| Iron Maiden | *Iron Maiden* (1980, 8), *Killers* (1981, 10), *The Number of the Beast* (1982, 9), *Piece of Mind* (1983, 9) |
| Brad Sucks | *I Don't Know What I'm Doing* (2003, 12), *Out of It* (2008, 10) — his first two releases, confirmed from the official site's release list |

## State at start (2026-12-03, read-only checks)

- `MusicArtist`/`MusicAlbum`/`MusicTrack` contain **no** Metallica, Megadeth, Iron Maiden or Brad Sucks
  rows; `/data/Music` only has two VA metal compilations that mention some of these songs.
- `/data` (4 TB USB) is at **99 %** (≈53 GB free). The whole request is ≈1.5 GB of MP3, so it fits,
  but acquisitions must stay MP3-sized (no FLAC packs).
- The music domain has no "wanted" mechanism: music is filed by `beets` under `/data/Music` and the
  engine's own `music-scan` job (every :20/:50, heavy-job gated) registers files into the DB. The
  operator never writes the database.

## Source decision

1. **Brad Sucks** — the official `bradsucks.net` release pages expose the full album MP3s (Squarespace
   CDN, per-track 320 kbps files). Direct download; the artist publishes them for streaming/download.
2. **The twelve metal albums** — **archive.org** audio items that contain the complete studio album
   as per-track MP3s with track titles/numbers in item metadata. Chosen after an empirical probe of
   the usual torrent surface: a 320 kbps *Kill 'Em All* magnet (1 seeder on The Pirate Bay) was added
   to Transmission, started, and sat at `Availability: None`, 0 peers, no metadata after >60 s — the
   TPB music swarms are dead here. Archive.org is a maintained HTTP surface (metadata API + direct
   file download), fast, complete, and needs no peers.
3. Every downloaded album is **verified against the canonical track list** before filing; no live
   bootlegs, no covers, no MIDI/“tribute” items.

## Delivery

- One folder per album: `/data/Music/<Artist>/<Album>/<NN> - <Title>.mp3`, tagged
  `artist`/`album`/`albumartist`/`title`/`track`/`date`.
- `beet import` (move, quiet fallback `asis`) files and tags the albums; the engine's `music-scan`
  registers them within 30 minutes; the TV music library then shows the artists/albums.
- Receipts: `/config/music-ingest-receipts.jsonl` (one `FILED` line per album + a run summary).
- The reusable album-acquisition path is recorded in `automation/skills/music-operator/SKILL.md` so a
  future album request does not repeat the dead-torrent probe.

## Acceptance

- 14 album folders on disk (112 tracks total: 10+8+8+9 + 8+8+8+9 + 8+10+9+9 + 12+10), every file with
  correct artist/album/title/track tags (ffprobe).
- DB after the next `music-scan`: 4 artists, 14 albums, 112 tracks; the TV music library lists them.
- Receipts written; owner report with the pick table and anything not delivered (honest).
